#!/opt/homebrew/bin/nu
# deploy-stop.nu — the escape hatch for a wedged deploy: by DEFAULT it
# bootouts the FOUR deploy labels (brain, bot, whatsapp and the fork) so a
# new tap can launch. --dry-run is the READ-ONLY report (state, pid, elapsed;
# nothing killed); --force is accepted and redundant (the default). The
# owner's ruling (2026-12-03): the kill is the default and it takes all four,
# the fork included; a kill inside the fork's close/swap window is warned,
# not blocked. `fleet deploy-all` runs this exact kill before its wave.
#
# Usage:
#   fleet deploy-stop              # bootout brain, bot, whatsapp and fork
#   fleet deploy-stop --dry-run    # the report; nothing is killed
#   fleet deploy-stop --force      # the same as the bare form (compat)
#
# aliases: strict

use ../lib/deploy.nu user-id
use ../lib/deploy-status.nu [JOBS pid-of state-of]
use ../lib/deploy-stop.nu *
use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *

export type LogPath = string
export type LineText = string
export type UidText = string
export type LabelText = string
export type JobName = string
export type ActionText = string
export type ElapsedText = string
export type Stamp = string
export type StateText = string
export type Pid = int
export type Count = int
export type Flag = bool
export type Messages = list<LineText>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

const LOG_FILE: LogPath = "/Users/lattenero/Library/Logs/deploy-stop.log"

type StopRow = record<job: string, label: string, state: string, pid: int, elapsed: string, action: string>
export type StopRows = list<StopRow>

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: LineText]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

def elapsed-of [pid: Pid]: nothing -> ElapsedText {
    if $pid <= 0 { return "-" }
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^ps -p $pid -o etime= } | complete)
    if $code != 0 { "-" } else { $stdout | str trim }
}

# One label's bootout: the action column AND whether the line is a failure.
def bootout-job [uid: UidText, label: LabelText, was_running: Flag]: nothing -> ActionText {
    let {exit_code: $code, stdout: $stdout, stderr: $stderr}: ShellRun = (do { ^launchctl bootout $"gui/($uid)/($label)" } | complete)
    let text: LineText = ([$stderr $stdout] | str join " ")
    (bootout-verdict $code $was_running $text)
}

# One job's line: launchd's state + the action this run takes (or would take).
def scan-job [uid: UidText, job: JobName, label: LabelText, kill: Flag]: nothing -> StopRow {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^launchctl print $"gui/($uid)/($label)" } | complete)
    let loaded: Flag = ($code == 0)
    let running: Flag = ($loaded and ($stdout | lines | any {|l| $l =~ 'state = running'}))
    let pid: Pid = (if $running { pid-of $stdout } else { 0 })
    let action: ActionText = (match (action-mode-for $kill $loaded) {
        "plan" => (plan-action $loaded)
        "kill" => (bootout-job $uid $label $running)
        _ => "— not loaded"
    })
    {
        job: $job
        label: $label
        state: (state-of $loaded $running)
        pid: $pid
        elapsed: (elapsed-of $pid)
        action: $action
    }
}

def main [--force, --dry-run]: nothing -> nothing {
    let kill: Flag = ($force or (not $dry_run))
    let uid: UidText = (user-id)
    let stamp: Stamp = (date now | format date "%Y-%m-%d %H:%M:%S")
    emit $"== deploy-stop ($stamp) kill=($kill) =="
    let rows: StopRows = ($JOBS | each {|{$job, $label}| scan-job $uid $job $label $kill})
    emit ($rows | select job state pid elapsed action | table -w 96)
    let running: Count = ($rows | where {|{$state}| $state == "RUNNING"} | length)
    let failed: StopRows = ($rows | where {|r| failed? $r.action})
    let warnings: Messages = (
        $rows | each {|{$job, $state}| swap-warning $job $state} | where {|w| $w | is-not-empty}
    )
    $warnings | each {|w| emit $w }
    # The verdict lines as DATA, so the kill branch carries no second if.
    let verdict: Messages = (if ($failed | is-empty) {
        ["the labels are free — the next deploy-all can launch"]
    } else {
        ["⚠️ some labels survived the bootout — read the lines above"]
    })
    if $kill {
        emit (stop-summary ($rows | where {|r| $r.action == "stopped"} | length) $running)
        $failed | each {|{$job, $label, $action}| emit $"✗ ($job) ($label): ($action)" }
        $verdict | each {|m| emit $m }
    } else {
        emit $"read-only (--dry-run): ($running) running — the default kills the four deploy jobs"
    }
    let survived: Flag = ($kill and (not ($failed | is-empty)))
    if $survived { exit 1 }
}
