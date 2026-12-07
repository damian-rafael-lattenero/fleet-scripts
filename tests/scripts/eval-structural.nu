# eval-scripts structural — the effect-only e2e proof for the two eval entry
# points. `brain-eval` and `canon-eval` take no safe flag: every run POSTs to
# the live RAG service, executes the absolute agent-brain CLI and writes
# evals/artifacts, so a test cannot execute them without changing production.
# The house law for such edges is lib/structural.nu (parses, interpreter
# resolves, no stale import); that is the e2e leg here.
#
# kind: e2e
# covers: /Users/lattenero/Scripts/scripts/brain-eval.nu
# covers: /Users/lattenero/Scripts/scripts/canon-eval.nu
use std/assert
use /Users/lattenero/Scripts/lib/structural.nu [findings, Findings]

export type ScriptPaths = list<string>
export type Flag = bool

let scripts: ScriptPaths = [
    '/Users/lattenero/Scripts/scripts/brain-eval.nu'
    '/Users/lattenero/Scripts/scripts/canon-eval.nu'
]

let issues: Findings = (findings $scripts)
let clean: Flag = ($issues | is-empty)
assert $clean ($issues | each {|i| $"($i.path): ($i.reason) — ($i.detail)" } | str join (char nl))

print $"eval-scripts structural ok — ($scripts | length) effect-only entry points resolve"
