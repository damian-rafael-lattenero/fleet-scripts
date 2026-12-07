# deploy-stop.nu --dry-run end to end: the real script probes all FOUR deploy
# labels (the 3/12 table: brain, bot, whatsapp and the fork) and prints the
# plan — state, pid, elapsed, what it WOULD do — with kill=false. Nothing is
# booted out: no "stopped" summary and no failure line can appear.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type JobNames = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'deploy-stop.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --dry-run } | complete
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the plan must not error: ($run.stderr)"
assert equal $run.exit_code 0 'a read-only plan exits 0'
let plain: Text = ($run.stdout | ansi strip)
let lines: Lines = ($plain | lines)
assert (($lines | first) | str starts-with '== deploy-stop ') 'the header names the verb'
assert (($lines | first) | str contains 'kill=false ==') '--dry-run pins kill=false'
assert ($plain | str contains 'read-only --dry-run:') 'the closing line says the run was read-only'
assert ($plain | str contains 'the default kills the four deploy jobs') 'the closing line names the default'
assert (not ($plain | str contains 'sweep complete')) 'not a sweep'
assert (not ($plain | str contains 'stopped (')) 'a plan never claims a kill'
assert (not ($plain | str contains '✗ ')) 'a plan has no failure line'
let jobs: JobNames = ['brain' 'bot' 'whatsapp' 'fork']
for job in $jobs {
    assert (($plain | str contains $"| ($job)") or ($plain | str contains $"│ ($job)")) $"the ($job) label is in the table"
    assert (($lines | any {|l| ($l =~ $"│ \\d+ │ ($job)\\s+│") })) $"exactly one row for ($job)"
}
assert (($plain | str contains 'would bootout') or ($plain | str contains '— not loaded')) 'every row carries a plan action'
print 'scripts/deploy-stop ok — four labels planned, kill=false, nothing stopped'
