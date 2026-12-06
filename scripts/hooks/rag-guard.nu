#!/opt/homebrew/bin/nu
# PreToolUse(Edit|Write): RAG GUARD — before every code write, query the brain
# and inject matched LAW hits (fp-kb, nushell-kb/notes, runbook, kap *.md) as
# additionalContext.
# Guard's own laws: NEVER blocks (never exit 2); brain down/wedged -> honest
# silence; global throttle (state file shared across sessions) to save context.
# Audit 17/11 fixes: the brain query carries a HARD DEADLINE (tagged mailbox +
# job recv --timeout + job kill — no more infinite stall on a wedged brain), and
# every parse/IO edge fails soft to silence instead of crashing the hook.

const STATE: string = '/Users/lattenero/.zcode/hooks/rag-guard-last'
const LEDGER: string = '/Users/lattenero/.zcode/hooks/state/rag-guard.tsv'
const FLOOR_S: int = 60
const QUERY_BUDGET: duration = 12sec
# The helper resolves from this script's real hub, including through a symlink.
const SELF: path = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib/brain-query.nu')
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib/hook-trace.nu')

def excluded [p: string]: nothing -> bool {
  [
    ($p =~ '/(\.zcode|memories|node_modules|\.gradle|/build/|/target/|/dist/|\.worktrees|/tmp/|/var/|/private/|Library/Logs)/')
    ($p =~ '\.(log|lock|json|ya?ml|toml|csv)$')
  ] | any {|x| $x }
}

# The shared query helper owns the HTTP deadline and the fail-silent boundary.

def main []: string -> nothing {
  let raw: any = (try { $in | from json } catch { null })
  let payload: record = (if (($raw | describe) | str starts-with 'record') { $raw } else { {} })
  let ti: record = ($payload | get -o tool_input | default {})
  let file: string = ($ti | get -o file_path | default '')
  let tool: string = ($payload | get -o tool_name | default '')
  let sid: string = ($payload | get -o session_id | default '')
  let body: string = (if $tool == 'Write' { $ti | get -o content } else { $ti | get -o new_string } | default '')
  if ($file | is-empty) or ($body | is-empty) { exit 0 }
  if (excluded $file) { exit 0 }

  let now: int = (date now | format date '%s' | into int)
  let last: int = (try { open --raw $STATE | str trim | into int | default 0 } catch { 0 })
  # global anti-hammer floor (rapid edits); the big throttle is stamped ONLY when we speak
  if (($now - $last) < $FLOOR_S) {
    trace-event $sid 'rag-guard' 'throttle' ($file | path basename) --tool $tool --latency 0 --text $"global ($FLOOR_S)s floor: a law block was injected recently"
    exit 0
  }

  let sample: string = $"($file | path basename): ($body | str substring 0..600)"
  let started: datetime = (date now)
  let laws: list<LawHit> = (law-hits $sample 16 2 $QUERY_BUDGET)
  let latencyMs: int = ((((date now) - $started) / 1ms) | math floor)
  if ($laws | is-empty) {
    audit $LEDGER ($file | path basename) 0 $latencyMs false
    trace-event $sid 'rag-guard' 'silence' ($file | path basename) --tool $tool --hits 0 --latency $latencyMs --text 'no law hit'
    exit 0
  }
  # something worth saying: stamp the throttle (silences burn no context,
  # only ~2s of local query — retrying on the next edit is cheap)
  try { $now | save -f $STATE } catch { null }
  audit $LEDGER ($file | path basename) ($laws | length) $latencyMs true

  let text: string = (format-laws $laws)
  let ctx: string = $"🧠 RAG guard — auto before editing ($file | path basename) — brain laws matching this pattern:\n($text)\nIf the design touches something non-trivial with no hit, run rag_query yourself BEFORE continuing."
  trace-event $sid 'rag-guard' 'inject' ($file | path basename) --tool $tool --chars ($ctx | str length) --hits ($laws | length) --latency $latencyMs --text $ctx
  { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: $ctx } } | to json -r | print
}
