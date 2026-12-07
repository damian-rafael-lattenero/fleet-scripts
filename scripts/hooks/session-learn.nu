#!/opt/homebrew/bin/nu
# Stop hook: publish the turn's final reply to agent-brain's bus so EVERY
# ZCode session learns — not only the bot-bound conversation (owner's order,
# 2026-11-08). Contract (fork bundle zcode.cjs, hook-input builder): the Stop
# event carries `last_assistant_message` (= responseText ?? responsePreview),
# `session_id` and `cwd`, so no transcript parsing is needed.
#
# Laws:
# - never break a turn: every failure is swallowed (hook exit is always 0);
# - one atomic O_APPEND line per turn into the brain's bus file;
# - source "hook" (whitelisted in BusEvents.SOURCES) + kind "turn.completed";
# - payload.reply carries the reply — mandatory for the memory worker (P3);
# - silence when the reply is empty (silence is data), one tiny log line either
#   way (no reply content in the log — it goes only to the bus).
#
# aliases: strict
# purity: strict

export type BusPath = string
export type LogPath = string
export type TapPath = string
export type ReplyCap = int
export type SelfPath = path
export type HookInput = string
export type ReplyText = string
export type SessionId = string
export type WorkspaceText = string
export type Description = string
export type Chars = int
export type EmptyFlag = bool
export type EpochMs = int
export type Timestamp = string
export type EventId = string
export type Kind = string
export type TurnId = string
export type Title = string
export type ModelName = string
export type WhyText = string
export type StartedAt = datetime
export type LatencyMs = int
export type BusPayload = record<reply: ReplyText, title: Title, model: ModelName>
export type BusEvent = record<id: EventId, ts: Timestamp, kind: Kind, sid: SessionId, turn: TurnId, source: string, payload: BusPayload>
export type StopTap = record<type: string, sid: SessionId, cwd: WorkspaceText, prompt: string, reply: ReplyText, at: Timestamp>
export type EmptyLog = record<at: EpochMs, sid: SessionId, chars: Chars, published: bool, why: WhyText>
export type PublishLog = record<at: EpochMs, sid: SessionId, chars: Chars, published: bool>

# boundary: the harness's Stop event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const BUS: BusPath = '/Users/lattenero/.zcode/agent-brain/bus-events.jsonl'
const LOG: LogPath = '/Users/lattenero/.zcode/hooks/logs/session-learn.jsonl'
const REPLY_CAP: ReplyCap = 8000
# The diff-ask turn inbox: folded in from turn-tap.nu (one Stop process, two
# destinations) — the panel's data shape is unchanged.
const TAP: TapPath = '/Users/lattenero/.zcode/diff-ask/turn-events.jsonl'

# The trace boundary: the Stop event closes the prompt it learned from.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# pure: a reply with nothing but whitespace teaches nothing
export def empty-reply? [reply: ReplyText]: nothing -> EmptyFlag {
  (($reply | str trim | str length) == 0)
}

# pure: the tap and trace cap — their journal copy stops before the cap
export def capped-reply [reply: ReplyText, cap: ReplyCap]: nothing -> ReplyText {
  $reply | str substring 0..<$cap
}

# effect: filesystem, random, date, trace — one turn, two journals
def learn [payload: HookPayload]: nothing -> nothing {
  let reply: ReplyText = ($payload | get -o last_assistant_message | default '')
  let sid: SessionId = ($payload | get -o session_id | default '')
  let ws: WorkspaceText = ($payload | get -o cwd | default '')
  let chars: Chars = ($reply | str trim | str length)
  let now: EpochMs = (date now | into int) // 1_000_000 # epoch ms — into int is ns
  if (empty-reply? $reply) {
    let emptyLog: EmptyLog = {at: $now, sid: $sid, chars: 0, published: false, why: 'empty reply'}
    (($emptyLog | to json -r) + (char newline)) | save --append $LOG
    trace-stop $sid false 0 'empty reply — nothing published'
    return
  }
  let started: StartedAt = (date now)
  let evt: BusEvent = {
    id: (random uuid | str replace -a '-' '')
    ts: (date now | date to-timezone UTC | format date '%Y-%m-%dT%H:%M:%S%.3fZ')
    kind: 'turn.completed'
    sid: $sid
    turn: ($now | into string)
    source: 'hook'
    payload: {
      reply: ($reply | str substring 0..$REPLY_CAP)
      title: ($ws | path basename)
      model: 'session'
    }
  }
  (($evt | to json -r) + (char newline)) | save --append $BUS
  # The diff-ask tap: the same stop line turn-tap wrote, now from the same
  # process that learns the reply.
  let stopTap: StopTap = {
    type: 'stop'
    sid: $sid
    cwd: $ws
    prompt: ''
    reply: (capped-reply $reply $REPLY_CAP)
    at: (date now | date to-timezone UTC | format date '%Y-%m-%dT%H:%M:%S%.3fZ')
  }
  (($stopTap | to json -r) + (char newline)) | save --append $TAP
  trace-event $sid 'session-learn' 'tap' 'diff-ask' --chars $chars --text 'turn forwarded to the diff-ask turn index'
  let published: PublishLog = {at: $now, sid: $sid, chars: $chars, published: true}
  (($published | to json -r) + (char newline)) | save --append $LOG
  let latencyMs: LatencyMs = ((((date now) - $started) / 1ms) | math floor)
  trace-stop $sid true $chars (capped-reply $reply $REPLY_CAP) --latency $latencyMs
}

# effect: stdin, filesystem, trace — never break a turn
def main []: HookInput -> nothing {
  let raw: HookPayload = (try { $in | from json } catch { null })
  let d: Description = ($raw | describe)
  if not ($d starts-with 'record') { return }
  learn $raw
}
