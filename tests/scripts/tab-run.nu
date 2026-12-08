# tab-run.nu end to end inside its own run directory: the real runner loads a
# planted command.txt, announces started/pid, runs the pinned interpreter, and
# writes the "<code> <secs>" status plus the streamed log. A malformed label is
# refused before any file is touched. The label is unique to this test and its
# directory is removed afterwards; nothing about a live tab is involved.
# aliases: strict
# kind: e2e
use std/assert
use ../../lib/file-event.nu *
use ../../lib/log.nu [log-step]

type SelfPath = path
type ScriptPath = path
type HubPath = path
type LabelText = string
type CommandText = string
type Text = string
type Count = int
type Lines = list<Text>
type StatusRecord = record<code: Count, secs: Count>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>
type RunDir = path
type RunFile = path

const SELF: SelfPath = (path self)
const HUB: HubPath = ($SELF | path expand | path dirname | path dirname | path dirname)
const SCRIPT: ScriptPath = ($HUB | path join 'scripts' 'tab-run.nu')
const LABEL: LabelText = 'e2e-tab-run-test'
const BAD_LABEL: LabelText = 'E2E Bad Label'

def fire [label: LabelText]: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --label $label } | complete
}

def status-of [text: Text]: nothing -> StatusRecord {
    let parts: Lines = ($text | str trim | split row ' ')
    {code: ($parts | get 0 | into int), secs: ($parts | get 1 | into int)}
}

let dir: RunDir = ($nu.home-dir | path join '.fleet' 'tabs' $LABEL)
let command: CommandText = 'print e2e-tab-marker'
rm -rf $dir
mkdir $dir
$command | save --force ($dir | path join 'command.txt')

let run: Run = (fire $LABEL)
# The runner logs its steps (owner law, 2026-12-08): [log] lines on stderr are
# the durable trace, not an error. Any other stderr line still fails the run.
let noise: Lines = ($run.stderr | lines | where {|l| not ($l | str starts-with '[log]')} | where {|l| not ($l | is-empty)})
assert equal ($noise | str join (char nl)) '' $"the runner must answer, never error: ($run.stderr)"
assert equal $run.exit_code 0 'a successful child exits 0'
let lines: Lines = ($run.stdout | lines)
assert equal ($lines | first) $"== ($LABEL): ($command) =="
assert (($lines | last) | str starts-with $"== ($LABEL) exit (0) in ") 'the closing line carries the child code'

let status: RunFile = ($dir | path join 'run.status')
let pid: RunFile = ($dir | path join 'run.pid')
let started: RunFile = ($dir | path join 'run.started')
let log: RunFile = ($dir | path join 'run.log')
assert ($status | path exists) 'run.status is always written'
assert ($pid | path exists) 'run.pid is written'
assert ($started | path exists) 'run.started is written'
assert ($log | path exists) 'run.log is written'
let code: StatusRecord = (status-of (open --raw $status))
assert equal $code.code 0 'the status file records the child exit'
assert ($code.secs >= 0) 'the status file records the elapsed seconds'
let recorded: Count = (open --raw $pid | str trim | into int)
assert ($recorded > 0) 'run.pid names the runner process'
let marker: Text = (open --raw $log)
assert ($marker | str contains 'e2e-tab-marker') 'the child output was streamed to run.log'

# The await verb: a finished run answers at once with its own exit code, the
# state line is the human face and --json the record. A started run whose
# status never lands spends its budget and fails with the deadline named.
let tab: ScriptPath = ($HUB | path join 'scripts' 'tab.nu')
let awaited: Run = (do { ^$nu.current-exe $tab await $LABEL --timeout 100ms --max 200ms } | complete)
assert equal $awaited.exit_code 0 'a finished run answers 0 through await'
assert (($awaited.stdout | str contains 'exited 0 in')) 'await prints the run state line'
let asJson: Run = (do { ^$nu.current-exe $tab await $LABEL --json } | complete)
assert equal (($asJson.stdout | from json) | get state) 'exited' 'await --json answers the tagged state'

let hanging: RunDir = ($nu.home-dir | path join '.fleet' 'tabs' 'e2e-tab-await-test')
rm -rf $hanging
mkdir $hanging
$nu.pid | into string | save --force ($hanging | path join 'run.pid')
'started' | save --force ($hanging | path join 'run.started')
let timedOut: Run = (do { ^$nu.current-exe $tab await 'e2e-tab-await-test' --timeout 100ms --max 150ms } | complete)
assert equal $timedOut.exit_code 1 'a run that never writes a status exits 1'
assert (($timedOut.stderr | str contains 'did not finish')) 'the deadline is named on stderr'
rm -rf $hanging
rm -rf $dir

# The live guarantee: run.log carries the child's output WHILE the child still
# runs. The child prints, signals the test, then blocks opening a fifo; the
# test waits on the signal event, reads the log mid-run, writes the fifo to
# release the child, and only then awaits the runner's own completion message.
const LIVE_LABEL: LabelText = 'e2e-tab-run-live'
let liveDir: RunDir = ($nu.home-dir | path join '.fleet' 'tabs' $LIVE_LABEL)
let signal: RunFile = ($liveDir | path join 'signal')
let gate: RunFile = ($liveDir | path join 'gate')
log-step 'tab-run e2e: preparing the live-run directory'
rm -rf $liveDir
mkdir $liveDir
^/usr/bin/mkfifo $gate
log-step 'tab-run e2e: planting the blocking command'
$"print 'e2e-live-marker'; ^touch ($signal); ^cat ($gate); print 'e2e-live-done'" | save --force ($liveDir | path join 'command.txt')
log-step 'tab-run e2e: launching the live runner as a job'
job spawn --auto-kill {
    fire $LIVE_LABEL | ignore
    'runner-finished' | job send 0
} | ignore
assert (await-created $signal 10sec) 'the live child reached its signal'
let midLog: Text = (open --raw ($liveDir | path join 'run.log'))
assert ($midLog | str contains 'e2e-live-marker') 'run.log carries output WHILE the child is still running'
assert (not (($liveDir | path join 'run.status') | path exists)) 'the status lands only after the child exits'
log-step 'tab-run e2e: releasing the child through the fifo'
'' | save --force $gate
job recv --timeout 10sec | ignore
let liveOutcome: StatusRecord = (status-of (open --raw ($liveDir | path join 'run.status')))
assert equal $liveOutcome.code 0 'the released child exits 0'
let endLog: Text = (open --raw ($liveDir | path join 'run.log'))
assert ($endLog | str contains 'e2e-live-done') 'the rest of the stream reaches the log'
log-step 'tab-run e2e: removing the live-run directory'
rm -rf $liveDir

let bad: Run = (fire $BAD_LABEL)
assert equal $bad.exit_code 1 'a malformed label is refused'
assert ($bad.stderr | str contains 'the label must be lowercase kebab') 'the refusal states the label law'
assert (not ($nu.home-dir | path join '.fleet' 'tabs' $BAD_LABEL | path exists)) 'a refused label creates no directory'
print 'scripts/tab-run ok — command executed, status/pid/started/log written, bad label refused'
