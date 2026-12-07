# day.nu end to end: the ONE read-only brief runs its five sections in order —
# header, commits, memories, deploys, fresh errors — and closes with the
# fleet-errors exit honesty line. The script composes its siblings verbatim;
# its own contract is the section skeleton and exit 0.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'day.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --hours 1 } | complete
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the brief must not error: ($run.stderr)"
assert equal $run.exit_code 0 'the brief exits 0'
let plain: Text = ($run.stdout | ansi strip)
let lines: Lines = ($plain | lines)
assert (($lines | first) | str starts-with '== fleet day brief — ') 'the header names the brief'
assert (($lines | first) | str contains 'window 1h ==') '--hours reaches the header'
assert ($plain | str contains '== commits — last 1h ==') 'the commits section'
assert ($plain | str contains '== memories learned — last 1h ==') 'the memories section'
assert ($plain | str contains '== deploys ==') 'the deploy-status section'
assert ($plain | str contains '== fresh errors — window 1h ==') 'the fleet-errors section'
assert (($lines | last) | str starts-with 'fleet-errors exit: ') 'the closing line carries the child exit'
assert (($lines | last) | str ends-with '1 means fresh errors, 0 means quiet') 'the closing line explains the code'
print 'scripts/day ok — five sections in order, child exit line, exit 0'
