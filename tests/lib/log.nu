# tests/lib/log.nu — the logging law's primitive: one timestamped line on
# stderr, which the tab runner already tees into run.log. The child process is
# the only way to capture stderr, so the probe runs in its own nu.
#
# aliases: strict
# kind: unit
use std/assert

type Run = record<exit_code: int, stdout: string, stderr: string>
type ProbeText = string

let program: ProbeText = 'use /Users/lattenero/Scripts/lib/log.nu [log-step]; log-step "probe-line"'
let run: Run = (do { ^$nu.current-exe --commands $program } | complete)
assert equal $run.exit_code 0 'a logged step is not an error'
assert ($run.stderr | str contains '[log]') 'the line carries the log marker'
assert ($run.stderr | str contains 'probe-line') 'the line carries the message'
assert ($run.stderr | str contains (date now | format date '%Y-%m-%d')) 'the line carries the date'
assert equal ($run.stdout | str trim) '' 'the step logs to stderr, never stdout'
print 'lib/log ok — one timestamped line on stderr, stdout untouched'
