# restart-zcode.nu — the verb's read-only leg on THIS Mac: --dry-run censuses
# the live ZCode processes, names them, and touches nothing (no SIGKILL, no
# `open`). Every pid it lists must still be alive after the run. The kill+open
# path itself is the owner's live test (it closes the app this test runs in).
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = string
type Text = string
type Count = int
type Pid = int
type Lines = list<Text>
type PidList = list<Pid>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'restart-zcode.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --dry-run } | complete
}

# The victim rows of the dry-run census: "<pid>\t<comm>".
def victim-lines [lines: Lines]: nothing -> Lines {
    $lines | where {|l| $l =~ '^\s*\d+\t'}
}

def pid-of [line: Text]: nothing -> Pid {
    $line | str trim | split row (char tab) | first | into int
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the dry run must not error: ($run.stderr)"
assert equal $run.exit_code 0 'a read-only census exits 0'
let plain: Text = ($run.stdout | ansi strip)
assert ($plain | str contains 'dry run — nothing killed, nothing opened') 'the closing line says read-only'
assert (not ($plain | str contains '✓ killed')) 'a dry run never claims a kill'
assert (not ($plain | str contains 'open -a ZCode accepted')) 'a dry run never opens'

# A live app appears in the census — and every listed pid survives the run.
let lines: Lines = ($plain | lines)
let victims: Lines = (victim-lines $lines)
if not ($victims | is-empty) {
    assert ($plain | str contains 'hard restart —') 'a live census opens with the verb header'
    let pids: PidList = ($victims | each {|l| pid-of $l })
    for pid in $pids {
        let alive: Run = (do { ^/bin/kill -0 $pid } | complete)
        assert equal $alive.exit_code 0 $"the dry run left pid ($pid) alive"
    }
}

print 'scripts/restart-zcode ok — the dry-run census is read-only'
