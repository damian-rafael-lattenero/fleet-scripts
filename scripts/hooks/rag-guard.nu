#!/opt/homebrew/bin/nu
# PreToolUse(Edit|Write): RAG GUARD — before every code write, query the brain
# and inject matched LAW hits (fp-kb, nushell-kb/notes, runbook, kap *.md) as
# additionalContext.
# Guard's own laws: NEVER blocks (never exit 2); brain down/wedged -> honest
# silence; global throttle (state file shared across sessions) to save context.
# Audit 17/11 fixes: the brain query carries a HARD DEADLINE (tagged mailbox +
# job recv --timeout + job kill — no more infinite stall on a wedged brain), and
# every parse/IO edge fails soft to silence instead of crashing the hook.
#
# aliases: strict
# purity: strict

export type StatePath = string
export type LedgerPath = string
export type FloorSeconds = int
export type QueryBudget = duration
export type SelfPath = path
export type HookInput = string
export type FilePath = string
export type ToolName = string
export type SessionId = string
export type BodyText = string
export type Description = string
export type Basename = string
export type EpochSeconds = int
export type LatencyMs = int
export type StartedAt = datetime
export type SampleText = string
export type ContextText = string
export type TextBlock = string
export type ExcludedFlag = bool

# boundary: the harness's PreToolUse event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const STATE: StatePath = '/Users/lattenero/.zcode/hooks/rag-guard-last'
const LEDGER: LedgerPath = '/Users/lattenero/.zcode/hooks/state/rag-guard.tsv'
const FLOOR_S: FloorSeconds = 60
const QUERY_BUDGET: QueryBudget = 8sec
# The helper resolves from this script's real hub, including through a symlink.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib/brain-query.nu')
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib/hook-trace.nu')

export type LawHits = list<LawHit>

# pure
export def excluded [p: FilePath]: nothing -> ExcludedFlag {
  [
    ($p =~ '/(\.zcode|memories|node_modules|\.gradle|/build/|/target/|/dist/|\.worktrees|/tmp/|/var/|/private/|Library/Logs)/')
    ($p =~ '\.(log|lock|json|ya?ml|toml|csv)$')
  ] | any {|x| $x }
}

# The shared query helper owns the HTTP deadline and the fail-silent boundary.

# effect: stdin, filesystem, http, trace, stdout — the PreToolUse hook contract
def main []: HookInput -> nothing {
  let raw: HookPayload = (try { $in | from json } catch { null })
  let d: Description = ($raw | describe)
  if not ($d starts-with 'record') { exit 0 }
  let file: FilePath = ($raw | get -o tool_input.file_path | default '')
  let tool: ToolName = ($raw | get -o tool_name | default '')
  let sid: SessionId = ($raw | get -o session_id | default '')
  let body: BodyText = ((if $tool == 'Write' { $raw | get -o tool_input.content } else { $raw | get -o tool_input.new_string }) | default '')
  if ($file | is-empty) or ($body | is-empty) { exit 0 }
  if (excluded $file) { exit 0 }

  let now: EpochSeconds = (date now | format date '%s' | into int)
  let last: EpochSeconds = (try { open --raw $STATE | str trim | into int | default 0 } catch { 0 })
  # global anti-hammer floor (rapid edits); the big throttle is stamped ONLY when we speak
  if (($now - $last) < $FLOOR_S) {
    trace-event $sid 'rag-guard' 'throttle' ($file | path basename) --tool $tool --latency 0 --text $"global ($FLOOR_S)s floor: a law block was injected recently"
    exit 0
  }

  let sample: SampleText = $"($file | path basename): ($body | str substring 0..600)"
  let started: StartedAt = (date now)
  let laws: LawHits = (law-hits $sample 16 2 $QUERY_BUDGET)
  let latencyMs: LatencyMs = ((((date now) - $started) / 1ms) | math floor)
  if ($laws | is-empty) {
    audit $LEDGER ($file | path basename) 0 $latencyMs false
    trace-event $sid 'rag-guard' 'silence' ($file | path basename) --tool $tool --hits 0 --latency $latencyMs --text 'no law hit'
    exit 0
  }
  # something worth saying: stamp the throttle (silences burn no context,
  # only ~2s of local query — retrying on the next edit is cheap)
  try { $now | save -f $STATE } catch { null }
  audit $LEDGER ($file | path basename) ($laws | length) $latencyMs true

  let text: TextBlock = (format-laws $laws)
  let ctx: ContextText = $"🧠 RAG guard — auto before editing ($file | path basename) — brain laws matching this pattern:\n($text)\nIf the design touches something non-trivial with no hit, run rag_query yourself BEFORE continuing."
  trace-event $sid 'rag-guard' 'inject' ($file | path basename) --tool $tool --chars ($ctx | str length) --hits ($laws | length) --latency $latencyMs --text $ctx
  { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: $ctx } } | to json -r | print
}
