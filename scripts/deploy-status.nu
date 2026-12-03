#!/opt/homebrew/bin/nu
# deploy-status.nu — liveness of the fleet's deploy jobs. READ-ONLY.
# The law measured on 21/11: a log's mtime proves NOTHING during a build's
# silent phases; %CPU of the job's pid (two samples) is the only progress
# proof, and a job loaded+running at ~0% cpu is a STUCK suspect — exactly
# how the 23:56 fork deploy died with neither error line nor notification.
# Also reports how each job's LAST run ended: done / failed / unknown.
# Every line goes to stdout AND ~/Library/Logs/deploy-status.log.

const LOG_FILE: string = "/Users/lattenero/Library/Logs/deploy-status.log"

# The type aliases (the owner's 22/11 law): the shapes read once, the
# signatures spell the name. JOBS itself rides the lib — ONE table for both
# consumers (the 3/12 drift put the wrong fork label in this copy).
type DeployJob = record<job: string, label: string, log: string>
type PsRow = record<pid: int, ppid: int, cpu: float>
type JobStatus = record<job: string, state: string, pid: int, written: string, marker: string, last: string>

# Nested script nu does NOT load config.nu — the owner's thin theme rides
# the script itself (measured 21/11).
$env.config.table.mode = "thin"

use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use /Users/lattenero/Scripts/nushell-fp/mods/fmt.nu *
use ../lib/log-scan.nu *
use ../lib/deploy-status.nu *

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: string]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

# The client's daemon port: the wrapper's java child holds the ESTABLISHED
# loopback socket, so the search is over the job's TREE (the nu script itself
# has no socket — measured 3/12). 0 = this process is not a daemon client.
def client-port-of [pid: int]: nothing -> int {
    let probe: record = (do { ^lsof -nP -p $pid -a -iTCP } | complete)
    if $probe.exit_code != 0 { return 0 }
    (daemon-port-of $probe.stdout)
}

# The Gradle daemon a job's tree is a CLIENT of: the LISTENER on the client's
# port is the pid doing the work (measured 3/12: the brain job at 0.0/0.0%
# for 17 min while its daemon held 197% — detekt writes nothing, so neither
# the pid nor the log mtime could answer). 0 = no daemon behind this job.
def daemon-of [rows: list<PsRow>, root: int]: nothing -> int {
    let ports: list<int> = (
        tree-pids $rows $root | each {|p| client-port-of $p} | where {|port| $port > 0}
    )
    if ($ports | is-empty) { return 0 }
    let listener: record = (do { ^lsof -nP $"-iTCP:($ports | last)" -sTCP:LISTEN -t } | complete)
    let pid_text: string = ($listener.stdout | str trim)
    if ($listener.exit_code != 0) or ($pid_text | is-empty) { return 0 }
    ($pid_text | into int)
}

# One tick's progress proof: the job's TREE plus its daemon (the wrapper
# delegates the build and waits at ~0%).
def sample-cpu [pid: int]: nothing -> float {
    let rows: list<PsRow> = (ps-rows (^ps -axo "pid=,ppid=,%cpu=" | str trim))
    (cpu-of-tree $rows $pid) + (cpu-of-pid $rows (daemon-of $rows $pid))
}

def log-tail [log: string, n: int]: nothing -> list<string> {
    let out: record = (do { ^tail -n $n $log } | complete)
    if $out.exit_code != 0 { [] } else { $out.stdout | lines | where {|l| ($l | str trim) != "" } }
}

def scan [uid: string, j: DeployJob]: nothing -> JobStatus {
    let probe: record = (do { ^launchctl print $"gui/($uid)/($j.label)" } | complete)
    let probe_ok: bool = ($probe.exit_code == 0)
    let running: bool = ($probe_ok and ($probe.stdout | lines | any {|l| $l =~ "state = running"}))
    # the 3-way classifiers ride lib/deploy-status.nu (predicate tables,
    # tested); the script keeps the launchctl/ps/tail effects.
    mut state: string = (state-of $probe_ok $running)
    mut pid: int = 0
    if $running {
        $pid = (pid-of $probe.stdout)
        if $pid > 0 {
            let c1: float = (sample-cpu $pid)
            sleep 2sec
            let c2: float = (sample-cpu $pid)
            $state = (cpu-verdict $c1 $c2)
        }
    }
    let full: list<string> = (log-tail $j.log 60)
    # only the CURRENT run speaks: everything after the last build start —
    # an older run's ✗ must not convict a newer success (measured brain).
    let tail: list<string> = (current-run $full '==>')
    let last: string = (last-line $tail)
    let marker: string = (marker-of $tail)
    if ($j.log | path exists) {
        let age: duration = ((date now) - (ls $j.log | get 0.modified))
        {job: $j.job, state: $state, pid: $pid, written: $"($age) ago", marker: $marker, last: $last}
    } else {
        {job: $j.job, state: $state, pid: $pid, written: "no log file", marker: $marker, last: $last}
    }
}

def main []: nothing -> nothing {
    let uid: string = (^id -u | str trim)
    let stamp: string = (date now | format date "%Y-%m-%d %H:%M:%S")
    emit $"== deploy-status ($stamp) =="
    let rows: list<JobStatus> = ($JOBS | each {|j| scan $uid $j })
    emit ($rows | select job state pid written marker | table -w 85)
    for r in $rows {
        emit $"($r.job) last line: ($r.last | str substring 0..69)"
    }
    let stuck: int = ($rows | where {|r| $r.state =~ 'STUCK' } | length)
    emit $"stuck suspects: ($stuck)"
    if $stuck > 0 { exit 1 }
}
