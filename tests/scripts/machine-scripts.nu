# machine-scripts.nu — the scripts that live OUTSIDE any repo but still run on
# this Mac every session: the ZCode hooks (they guard every tool call) and the
# skill scripts (the phone's drills). They are machine state, so their tests
# live here — parse + shebang resolves + no stale pre-hub import.
# covers: /Users/lattenero/.zcode/hooks/*.nu
# covers: /Users/lattenero/Scripts/scripts/hooks/*.nu
# covers: /Users/lattenero/.agents/skills/*/scripts/*.nu
# kind: e2e
use std/assert
use ../../lib/structural.nu *

type ScriptPath = string
type ScriptPaths = list<ScriptPath>
type Findings = list<Finding>

let hooks: ScriptPaths = (glob '/Users/lattenero/.zcode/hooks/*.nu')
let skills: ScriptPaths = (glob '/Users/lattenero/.agents/skills/*/scripts/*.nu')
let files: ScriptPaths = ($hooks | append $skills)
assert greater ($hooks | length) 10 "the hook family must be seen"
assert greater ($skills | length) 0 "the skill family must be seen"

let found: Findings = (findings $files)
assert equal $found [] ($found | to json)

print $"machine scripts structural ok — ($hooks | length) hooks, ($skills | length) skill scripts"
