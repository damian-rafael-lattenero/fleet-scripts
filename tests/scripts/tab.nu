# tests/scripts/tab.nu — the verb's end-to-end invariants that open NO tab: the
# listing row, the bare usage, the label refusal, and the read/status answers
# for a label that never ran. The live launch is the manual receipt (a tab is a
# side effect a test must not have); its purity is proven in tests/lib/tab.nu.
# kind: e2e
use std/assert

type HubPath = string
type NuPath = string
type ScriptPath = string
type Run = record<exit_code: int, stdout: string, stderr: string>

const HUB: HubPath = '/Users/lattenero/Scripts'
const NU: NuPath = '/Users/lattenero/.local/bin/nu-nightly'
const SCRIPT: ScriptPath = '/Users/lattenero/Scripts/scripts/tab.nu'

# 1. the door advertises the verb (the row comes from the script's own header)
let door: Run = (do { ^$NU ($HUB | path join 'scripts' 'fleet.nu') list } | complete)
assert equal $door.exit_code 0 'fleet list must exit 0'
assert (($door.stdout | ansi strip) | str contains 'tab') 'fleet list must name the tab verb'

# 2. no args answers the usage, exit 0 — never a silent nothing
let bare: Run = (do { ^$NU $SCRIPT } | complete)
assert equal $bare.exit_code 0 'a bare tab must exit 0'
assert (($bare.stdout | ansi strip) | str contains 'fleet tab <label>') 'a bare tab must print the usage'

# 3. a bad label never opens a tab: exit 1 and the grammar in the reason
let bad: Run = (do { ^$NU $SCRIPT 'BAD LABEL' 'print 1' } | complete)
assert equal $bad.exit_code 1 'a bad label must exit 1'
assert (($bad.stderr | ansi strip) | str contains 'lowercase kebab') 'the refusal must name the grammar'

# 4. reading a label that never ran refuses instead of printing nothing
let nolog: Run = (do { ^$NU $SCRIPT read never-ran-xyz } | complete)
assert equal $nolog.exit_code 1 'reading an unknown label must exit 1'

# 5. status of a label that never ran answers 'none', never 'lost'
let none: Run = (do { ^$NU $SCRIPT status never-ran-xyz } | complete)
assert equal $none.exit_code 0 'status must answer'
assert (($none.stdout | ansi strip) | str contains 'never ran') 'an unknown label must read none'

print 'scripts/tab ok — listing, usage, label gate, unknown label'
