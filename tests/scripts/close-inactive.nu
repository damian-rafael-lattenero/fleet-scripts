# tests/scripts/close-inactive.nu — the verb's end-to-end invariants that touch
# no tab: the fleet door advertises it and its help names the dry run. The live
# close is the manual receipt (closing a tab is a side effect a test must not
# have); the verdict logic is proven in tests/lib/close-inactive.nu.
# kind: e2e
use std/assert

type HubPath = string
type NuPath = string
type ScriptPath = string
type Run = record<exit_code: int, stdout: string, stderr: string>

const HUB: HubPath = '/Users/lattenero/Scripts'
const NU: NuPath = '/Users/lattenero/.local/bin/nu-nightly'
const SCRIPT: ScriptPath = '/Users/lattenero/Scripts/scripts/close-inactive.nu'

# 1. the door advertises the verb (the row comes from the script's own header)
let door: Run = (do { ^$NU ($HUB | path join 'scripts' 'fleet.nu') list } | complete)
assert equal $door.exit_code 0 'fleet list must exit 0'
assert (($door.stdout | ansi strip) | str contains 'close-inactive') 'fleet list must name the close-inactive verb'

# 2. --help names the dry run and exits 0
let help: Run = (do { ^$NU $SCRIPT --help } | complete)
assert equal $help.exit_code 0 'the help must exit 0'
assert (($help.stdout | ansi strip) | str contains 'dry-run') 'the help must list --dry-run'

print 'scripts/close-inactive ok — listing, help'
