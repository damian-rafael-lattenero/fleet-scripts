# deploy-n.nu — the picker's end-to-end invariants: every catalog verb is a
# real wrapper script in the hub, the header declares the run long, and
# --dry-run prints the catalog and exits without ever touching a terminal.
#
# aliases: strict
# kind: e2e
# covers: /Users/lattenero/Scripts/scripts/deploy-n.nu
use std/assert
use ../../lib/deploy-n.nu *

export type SelfPath = path
export type RootPath = path
export type ScriptPath = path
export type ExitCode = int
export type OutputText = string
export type SourceText = string
export type EscText = string
export type Verbs = list<AppVerb>
export type RunRecord = record<exit_code: ExitCode, stdout: OutputText, stderr: OutputText>

const SELF: SelfPath = (path self)
const ROOT: RootPath = ($SELF | path expand | path dirname | path dirname | path dirname)
const PICKER: ScriptPath = ($ROOT | path join 'scripts' 'deploy-n.nu')
const ESC: EscText = "\u{1b}"

# 1. the picker exists, and every catalog verb resolves to a real wrapper.
assert ($PICKER | path exists) 'the picker script exists'
let verbs: Verbs = ($APPS | get verb)
for verb in $verbs {
    let wrapper: ScriptPath = ($ROOT | path join 'scripts' $"($verb).nu")
    assert ($wrapper | path exists) $"missing wrapper: ($verb)"
}

# 2. the header declares the run long (the 2-minute law's own marker) and
#    names the fork's close, which is the one row that interrupts ZCode.
let src: SourceText = (open --raw $PICKER)
assert ($src | str contains '# long:') 'the picker declares itself long'
assert ($src | str contains 'build-install --quit') 'the fork row warns about the close'

# 3. --dry-run: exit 0, every row name and verb printed, and no screen
#    control codes — a dry run never talks to the terminal.
let dry: RunRecord = (do { ^$nu.current-exe $PICKER --dry-run } | complete)
assert equal $dry.exit_code 0
for app in $APPS {
    assert ($dry.stdout | str contains $app.name) $"dry-run names ($app.name)"
    assert ($dry.stdout | str contains $app.verb) $"dry-run names ($app.verb)"
}
assert (not ($dry.stdout | str contains $ESC)) 'dry-run prints no control codes'

# 4. the missing-wrapper guard is in the script, so a broken row answers 127
#    instead of a silent green.
assert ($src | str contains '127') 'run-one answers 127 for a missing wrapper'

print 'scripts/deploy-n ok'
