# deploy-status.nu end to end, read-only: the real script probes the four
# deploy labels through launchd/ps/tail, prints one row per label, the last
# line per job and the stuck count — and exits 1 exactly when a stuck suspect
# exists, 0 otherwise. No bootout, no kickstart: the script has no such edge.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type JobNames = list<Text>
type StuckRecord = record<stuck: Count>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'deploy-status.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT } | complete
}

def stuck-count [plain: Text]: nothing -> StuckRecord {
    let line: Text = ($plain | lines | where {|l| $l | str starts-with 'stuck suspects: '} | first)
    let found: Count = ($line | str replace 'stuck suspects: ' '' | into int)
    {stuck: $found}
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the status must not error: ($run.stderr)"
let plain: Text = ($run.stdout | ansi strip)
let lines: Lines = ($plain | lines)
assert (($lines | first) | str starts-with '== deploy-status ') 'the header names the verb'
let jobs: JobNames = ['brain' 'bot' 'whatsapp' 'fork']
for job in $jobs {
    assert (($lines | any {|l| $l =~ $"│ ($job)\\s+│"})) $"one row for ($job)"
    assert (($plain | str contains $"($job) last line:")) $"the last line is reported for ($job)"
}
assert ($plain | str contains 'stuck suspects: ') 'the verdict line is printed'
let stuck: StuckRecord = (stuck-count $plain)
assert ($run.exit_code in [0 1]) 'the status exits 0 or 1'
assert equal ($run.exit_code == 1) ($stuck.stuck > 0) 'exit 1 exactly when a stuck suspect exists'
print $"scripts/deploy-status ok — four rows, stuck suspects ($stuck.stuck), exit ($run.exit_code) matches"
