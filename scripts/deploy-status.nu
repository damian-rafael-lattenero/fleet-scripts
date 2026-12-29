#!/opt/homebrew/bin/nu
# deploy-status.nu — liveness of the fleet's deploy jobs. READ-ONLY.
# The law measured on 21/11: a log's mtime proves NOTHING during a build's
# silent phases; %CPU of the job's pid (one ps read of the average since
# start) is the only progress proof, and a job loaded+running at ~0% cpu is a
# STUCK suspect — exactly how the 23:56 fork deploy died with neither error
# line nor notification.
# Also reports how each job's LAST run ended: done / failed / unknown.
# Every line goes to stdout AND ~/Library/Logs/deploy-status.log.
#
# aliases: strict

use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use /Users/lattenero/Scripts/nushell-fp/mods/fmt.nu *
use ../lib/log-scan.nu *
use ../lib/deploy-status.nu *

export type LogPath = string
export type LineText = string
export type UidText = string
export type Stamp = string
export type PidText = string
export type LastLine = string
export type MarkerText = string
export type StateText = string
export type AgeDuration = duration
export type Pid = int
export type Port = int
export type Ports = list<Port>
export type Ratio = float
export type Count = int
export type Flag = bool
export type TailCount = int
export type TailLines = list<string>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

# The type aliases (the owner's 22/11 law): the shapes read once, the
# signatures spell the name. JOBS itself rides the lib — ONE table for both
# consumers (the 3/12 drift put the wrong fork label in this copy).
type DeployJob = record<job: string, label: string, log: string>
type PsRow = record<pid: int, ppid: int, cpu: float>
type JobStatus = record<job: string, state: string, pid: int, written: string, marker: string, last: string>

export type PsRows = list<PsRow>
export type JobStatuses = list<JobStatus>

const LOG_FILE: LogPath = "/Users/lattenero/Library/Logs/deploy-status.log"

# Nested script nu does NOT load config.nu — the owner's thin theme rides
# the script itself (measured 21/11).
$env.config.table.mode = "thin"

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: LineText]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

# The client's daemon port: the wrapper's java child holds the ESTABLISHED
# loopback socket, so the search is over the job's TREE (the nu script itself
# has no socket — measured 3/12). 0 = this process is not a daemon client.
def client-port-of [pid: Pid]: nothing -> Port {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^lsof -nP -p $pid -a -iTCP } | complete)
    if $code != 0 { return 0 }
    (daemon-port-of $stdout)
}

# The Gradle daemon a job's tree is a CLIENT of: the LISTENER on the client's
# port is the pid doing the work (measured 3/12: the brain job at 0.0/0.0%
# for 17 min while its daemon held 197% — detekt writes nothing, so neither
# the pid nor the log mtime could answer). 0 = no daemon behind this job.
def daemon-of [rows: PsRows, root: Pid]: nothing -> Port {
    let ports: Ports = (
        tree-pids $rows $root | each {|p| client-port-of $p} | where {|port| $port > 0}
    )
    if ($ports | is-empty) { return 0 }
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^lsof -nP $"-iTCP:($ports | last)" -sTCP:LISTEN -t } | complete)
    let pid_text: PidText = ($stdout | str trim)
    if ($code != 0) or ($pid_text | is-empty) { return 0 }
    ($pid_text | into int)
}

# One tick's progress proof: the job's TREE plus its daemon (the wrapper
# delegates the build and waits at ~0%).
def sample-cpu [pid: Pid]: nothing -> Ratio {
    let rows: PsRows = (ps-rows (^ps -axo "pid=,ppid=,%cpu=" | str trim))
    (cpu-of-tree $rows $pid) + (cpu-of-pid $rows (daemon-of $rows $pid))
}

# The cpu verdict of a RUNNING job whose pid is known: ONE ps read answers the
# average %cpu since start on macOS, which is enough against the 5% bar — no
# interval, no sleep, the sample itself is the event. A missing pid keeps the
# plain RUNNING (lib state-of true true).
def sampled-state [pid: Pid]: nothing -> StateText {
    if $pid <= 0 { return 'RUNNING' }
    let c: Ratio = (sample-cpu $pid)
    if $c > 5.0 { $"RUNNING alive cpu ($c)%" } else { $"STUCK SUSPECT cpu ($c)%" }
}

def log-tail [log: LogPath, n: TailCount]: nothing -> TailLines {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^tail -n $n $log } | complete)
    if $code != 0 { [] } else { $stdout | lines | where {|l| ($l | str trim) != "" } }
}

def scan [uid: UidText, j: DeployJob]: nothing -> JobStatus {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^launchctl print $"gui/($uid)/($j.label)" } | complete)
    let probe_ok: Flag = ($code == 0)
    let running: Flag = ($probe_ok and ($stdout | lines | any {|l| $l =~ "state = running"}))
    # the 3-way classifiers ride lib/deploy-status.nu (predicate tables,
    # tested); the script keeps the launchctl/ps/tail effects.
    let pid: Pid = (if $running { pid-of $stdout } else { 0 })
    let state: StateText = (if $running { sampled-state $pid } else { state-of $probe_ok $running })
    let full: TailLines = (log-tail $j.log 60)
    # only the CURRENT run speaks: everything after the last build start —
    # an older run's ✗ must not convict a newer success (measured brain).
    let tail: TailLines = (current-run $full '==>')
    let last: LastLine = (last-line $tail)
    let marker: MarkerText = (marker-of $tail)
    if ($j.log | path exists) {
        let age: AgeDuration = ((date now) - (ls $j.log | get 0.modified))
        {job: $j.job, state: $state, pid: $pid, written: $"($age) ago", marker: $marker, last: $last}
    } else {
        {job: $j.job, state: $state, pid: $pid, written: "no log file", marker: $marker, last: $last}
    }
}

def main []: nothing -> nothing {
    let uid: UidText = (^id -u | str trim)
    let stamp: Stamp = (date now | format date "%Y-%m-%d %H:%M:%S")
    emit $"== deploy-status ($stamp) =="
    let rows: JobStatuses = ($JOBS | each {|j| scan $uid $j })
    emit ($rows | select job state pid written marker | table -w 85)
    for {$job, $last} in $rows {
        emit $"($job) last line: ($last | str substring 0..69)"
    }
    let stuck: Count = ($rows | where {|r| $r.state =~ 'STUCK' } | length)
    emit $"stuck suspects: ($stuck)"
    if $stuck > 0 { exit 1 }
}
