#!/opt/homebrew/bin/nu
# UserPromptSubmit hook: publish the user's prompt to agent-brain's bus so the
# brain learns the QUESTION side of every desktop session too (the bot path
# already publishes user.prompt; this closes the desktop gap — companion of
# session-learn.nu which publishes the reply on Stop).
# Contract (fork bundle zcode.cjs, hook-input builder nWo): UserPromptSubmit
# carries `prompt`, `session_id`, `cwd`.
#
# Laws: never break a prompt (every failure swallowed, exit 0 always);
# one atomic O_APPEND line per prompt; source "hook" + kind "user.prompt"
# (both whitelisted in BusEvents.SOURCES/KINDS); silence for trivial prompts
# (< 12 chars — taps and noise teach nothing); no prompt content in the log.
#
# aliases: strict
# purity: strict

export type BusPath = string
export type LogPath = string
export type TapPath = string
export type PromptCap = int
export type SelfPath = path
export type HookInput = string
export type PromptText = string
export type SessionId = string
export type WorkspaceText = string
export type Description = string
export type Chars = int
export type TapFlag = bool
export type TeachFlag = bool
export type EpochMs = int
export type Timestamp = string
export type EventId = string
export type Kind = string
export type Title = string
export type TurnId = string
export type WhyText = string
export type JsonLine = string
export type TapEvent = record<type: string, sid: SessionId, cwd: WorkspaceText, prompt: PromptText, reply: string, at: Timestamp>
export type BusPayload = record<title: Title, ws: WorkspaceText, prompt_chars: Chars, prompt: PromptText>
export type BusEvent = record<id: EventId, ts: Timestamp, kind: Kind, sid: SessionId, turn: TurnId, source: string, payload: BusPayload>
export type SkipLog = record<at: EpochMs, sid: SessionId, chars: Chars, published: bool, why: WhyText>
export type PublishLog = record<at: EpochMs, sid: SessionId, chars: Chars, published: bool>

# boundary: the harness's UserPromptSubmit event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const BUS: BusPath = '/Users/lattenero/.zcode/agent-brain/bus-events.jsonl'
const LOG: LogPath = '/Users/lattenero/.zcode/hooks/logs/prompt-learn.jsonl'
const PROMPT_CAP: PromptCap = 4000
# The diff-ask turn inbox: folded in from turn-tap.nu (one prompt process,
# two destinations) — the panel's data shape is unchanged.
const TAP: TapPath = '/Users/lattenero/.zcode/diff-ask/turn-events.jsonl'

# The trace boundary: prompt-learn records what it published to the brain bus,
# so `fleet trace` shows the learning half beside the injections.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# pure: the diff-ask tap's prompt cap — the tap slice is exclusive of the cap
export def capped-prompt [prompt: PromptText, cap: PromptCap]: nothing -> PromptText {
  $prompt | str substring 0..<$cap
}

# pure: every non-empty prompt reaches the diff-ask turn index
export def taps? [prompt: PromptText]: nothing -> TapFlag {
  ($prompt | str trim | str length) > 0
}

# pure: a prompt under 12 trimmed chars teaches the brain nothing
export def teaches? [prompt: PromptText]: nothing -> TeachFlag {
  ($prompt | str trim | str length) >= 12
}

# effect: filesystem, random, date, trace — one prompt, two journals
def learn [payload: HookPayload]: nothing -> nothing {
  let prompt: PromptText = ($payload | get -o prompt | default '')
  let sid: SessionId = ($payload | get -o session_id | default '')
  let ws: WorkspaceText = ($payload | get -o cwd | default '')
  trace-start $sid $prompt | ignore
  let chars: Chars = ($prompt | str trim | str length)
  let now: EpochMs = (date now | into int) // 1_000_000 # epoch ms — into int is ns
  # The diff-ask tap: every non-empty prompt, whatever its length (the old
  # turn-tap wrote this line for every prompt).
  if (taps? $prompt) {
    let tapEvt: TapEvent = {
      type: 'prompt'
      sid: $sid
      cwd: $ws
      prompt: (capped-prompt $prompt $PROMPT_CAP)
      reply: ''
      at: (date now | date to-timezone UTC | format date '%Y-%m-%dT%H:%M:%S%.3fZ')
    }
    (($tapEvt | to json -r) + (char newline)) | save --append $TAP
    trace-event $sid 'prompt-learn' 'tap' 'diff-ask' --chars ($prompt | str length) --text 'prompt forwarded to the diff-ask turn index'
  }
  if not (teaches? $prompt) {
    let skip: SkipLog = {at: $now, sid: $sid, chars: $chars, published: false, why: 'too short to teach'}
    (($skip | to json -r) + (char newline)) | save --append $LOG
    trace-event $sid 'prompt-learn' 'skip' 'bus' --chars $chars --text 'too short to teach'
    return
  }
  let evt: BusEvent = {
    id: (random uuid | str replace -a '-' '')
    ts: (date now | date to-timezone UTC | format date '%Y-%m-%dT%H:%M:%S%.3fZ')
    kind: 'user.prompt'
    sid: $sid
    turn: ($now | into string)
    source: 'hook'
    payload: {
      title: ($ws | path basename)
      ws: $ws
      prompt_chars: $chars
      prompt: ($prompt | str substring 0..$PROMPT_CAP)
    }
  }
  (($evt | to json -r) + (char newline)) | save --append $BUS
  trace-event $sid 'prompt-learn' 'learn' 'bus' --chars $chars --text 'user.prompt published to the brain bus'
  let published: PublishLog = {at: $now, sid: $sid, chars: $chars, published: true}
  (($published | to json -r) + (char newline)) | save --append $LOG
}

# effect: stdin, filesystem, trace — never break a prompt
def main []: HookInput -> nothing {
  let raw: HookPayload = (try { $in | from json } catch { null })
  let d: Description = ($raw | describe)
  if not ($d starts-with 'record') { return }
  learn $raw
}
