# hook-trace.nu — the hooks' debug boundary: ONE flat event per decision, so
# `fleet trace` can answer "what entered this prompt, and why".
#
# Denotation: a trace is «the ordered set of injections, denials, compiler
# verdicts, memory taps and latencies that surrounded one prompt». The prompt
# is the correlation anchor; every later hook reads the current prompt id by
# session, so a write-time denial lands under the prompt that caused it.
#
# LAWS:
#  · OPT-IN: ZCODE_TRACE=1 forces on, 0 forces off; otherwise the sentinel
#    file <root>/ENABLED decides. Off means every call is a no-op.
#  · NEVER BREAKS A HOOK: every failure is swallowed; no stdout, ever.
#  · ONE FILE PER EVENT: concurrent hooks append nothing to a shared file, so
#    two events can never interleave.
#  · FLAT RECORDS ONLY: no nested record, no one-field record in this module.
#  · LOCAL ONLY: prompts and compiler output stay under the trace root; no
#    network call lives here. `fleet trace off` stops all writes; `prune`
#    deletes history.
#
# aliases: strict

export type TimeStamp = string
export type Sid = string
export type SidText = string
export type PromptId = string
export type HookName = string
export type KindName = string
export type ToolName = string
export type TargetText = string
export type CharCount = int
export type HitCount = int
export type LatencyMs = int
export type OkFlag = bool
export type EventText = string
export type PromptText = string
export type EpochMs = int
export type AgeMs = int
export type Seconds = int
export type Digest = string
export type Cap = int
export type WindowMs = int
export type EnvText = string
export type RootText = string
export type RootPath = path
export type FilePath = path
export type DirPath = path
export type SessionKey = string
export type StampText = string
export type SuffixText = string
export type FileName = string
export type EnabledFlag = bool
export type PublishedFlag = bool

export type TraceEvent = record<at: TimeStamp, sid: Sid, promptId: PromptId, hook: HookName, kind: KindName, tool: ToolName, target: TargetText, chars: CharCount, hits: HitCount, latencyMs: LatencyMs, ok: OkFlag, text: EventText>

export type TracePromptState = record<atMs: EpochMs, promptId: PromptId, sid: Sid, prompt: PromptText>
export type MaybePromptState = oneof<TracePromptState, nothing>

export type LawAnswer = record<text: EventText, hits: HitCount, latencyMs: LatencyMs>

# boundary: the prompt-state file is untrusted JSON an earlier hook wrote; its fields are read once below.
export type StateJson = any

const ROOT_DEFAULT: RootText = '/Users/lattenero/.zcode/hooks/trace'
const TEXT_CAP: Cap = 4000
const PROMPT_CAP: Cap = 4000
const REUSE_MS: WindowMs = 120_000

export def trace-root []: nothing -> RootPath {
    let configured: EnvText = ($env | get -o ZCODE_TRACE_ROOT | default $ROOT_DEFAULT | into string)
    $configured | path expand
}

export def trace-enabled? []: nothing -> EnabledFlag {
    let forced: EnvText = ($env | get -o ZCODE_TRACE | default '' | into string)
    if $forced == '1' { return true }
    if $forced == '0' { return false }
    (((trace-root) | path join 'ENABLED') | path exists)
}

export def clip [text: EventText, cap: Cap]: nothing -> EventText {
    if (($text | str length) <= $cap) { $text } else { $text | str substring 0..<$cap }
}

export def session-key [sid: Sid]: nothing -> SessionKey {
    let basis: SidText = (if ($sid | is-empty) { 'no-session' } else { $sid })
    $basis | hash md5 | str substring 0..15
}

def state-file [sid: Sid]: nothing -> FilePath {
    (trace-root) | path join 'current' | path join $"((session-key $sid)).json"
}

def prompt-dir [sid: Sid, promptId: PromptId]: nothing -> DirPath {
    (trace-root) | path join 'sessions' | path join (session-key $sid) | path join $promptId
}

def ensure-dir [dir: DirPath]: nothing -> nothing {
    if not ($dir | path exists) { mkdir $dir }
}

# The typed prompt state, or null when there is none.
def read-state [sid: Sid]: nothing -> MaybePromptState {
    let file: FilePath = (state-file $sid)
    if not ($file | path exists) { return null }
    try {
        let raw: StateJson = (open --raw $file | from json)
        {
            atMs: ($raw | get -o atMs | default 0 | into int)
            promptId: ($raw | get -o promptId | default '' | into string)
            sid: ($raw | get -o sid | default '' | into string)
            prompt: ($raw | get -o prompt | default '' | into string)
        }
    } catch { null }
}

# The prompt id a (sid, prompt, 120 s) hit reuses, or '' when the turn is new.
# A guard return keeps the two conditions flat (the nested-if law).
export def reuse-of [prior: MaybePromptState, trimmed: PromptText]: nothing -> PromptId {
    if $prior == null { return '' }
    let ageMs: AgeMs = (((date now | into int) // 1_000_000) - $prior.atMs)
    if ($prior.prompt == $trimmed) and ($ageMs < $REUSE_MS) { return $prior.promptId }
    ''
}

def write-event [event: TraceEvent, dir: DirPath]: nothing -> nothing {
    ensure-dir $dir
    let stamp: StampText = (((date now | into int) // 1_000_000) | into string)
    let suffix: SuffixText = (random uuid | str substring 0..7)
    let name: FileName = $"($stamp)-($event.hook)-($event.kind)-($suffix).json"
    ($event | to json -r) | save -f ($dir | path join $name)
}

# Start (or reuse) the prompt this session is currently answering. Every
# UserPromptSubmit hook calls this at entry; the first call writes the prompt
# event, the rest reuse it by (sid, prompt, 120 s), so all hooks of one turn
# share one promptId without a lock.
export def trace-start [sid: Sid, prompt: PromptText]: nothing -> PromptId {
    if not (trace-enabled?) { return '' }
    try {
        let trimmed: PromptText = (clip ($prompt | str trim) $PROMPT_CAP)
        let prior: MaybePromptState = (read-state $sid)
        let reused: PromptId = (reuse-of $prior $trimmed)
        if ($reused | is-not-empty) { return $reused }
        let secs: Seconds = ((date now | into int) // 1_000_000_000)
        let digest: Digest = ($trimmed | hash md5 | str substring 0..7)
        let promptId: PromptId = $"($secs)-($digest)"
        let file: FilePath = (state-file $sid)
        ensure-dir ($file | path dirname)
        let state: TracePromptState = {
            atMs: ((date now | into int) // 1_000_000)
            promptId: $promptId
            sid: $sid
            prompt: $trimmed
        }
        ($state | to json -r) | save -f $file
        let event: TraceEvent = {
            at: (date now | format date '%FT%T%.3f%z')
            sid: $sid
            promptId: $promptId
            hook: 'trace-start'
            kind: 'prompt'
            tool: ''
            target: 'prompt'
            chars: ($trimmed | str length)
            hits: 0
            latencyMs: 0
            ok: true
            text: $trimmed
        }
        write-event $event (prompt-dir $sid $promptId)
        $promptId
    } catch { '' }
}

# One decision, one event. `--latency -1` means the hook does not measure one;
# `--failed` marks a denial, a timeout or a compiler that spoke.
export def trace-event [
    sid: Sid
    hook: HookName
    kind: KindName
    target: TargetText = ''
    --tool: ToolName = ''
    --chars: CharCount = 0
    --hits: HitCount = 0
    --latency: LatencyMs = -1
    --failed
    --text: EventText = ''
]: nothing -> nothing {
    if not (trace-enabled?) { return }
    try {
        let prior: MaybePromptState = (read-state $sid)
        let promptId: PromptId = (if $prior == null { 'orphan' } else { $prior.promptId })
        let event: TraceEvent = {
            at: (date now | format date '%FT%T%.3f%z')
            sid: $sid
            promptId: $promptId
            hook: $hook
            kind: $kind
            tool: $tool
            target: (clip $target 200)
            chars: $chars
            hits: $hits
            latencyMs: $latency
            ok: (not $failed)
            text: (clip $text $TEXT_CAP)
        }
        write-event $event (prompt-dir $sid $promptId)
    } catch { }
}

# Stop is not keyed to a tool: it closes the turn that published the reply to
# the brain's bus. `published` is the bus write, not the worker's later memory.
export def trace-stop [sid: Sid, published: PublishedFlag, chars: CharCount, text: EventText, --latency: LatencyMs = -1]: nothing -> nothing {
    trace-event $sid 'session-learn' 'stop' 'bus' --chars $chars --hits 0 --latency $latency --failed=(not $published) --text $text
}
