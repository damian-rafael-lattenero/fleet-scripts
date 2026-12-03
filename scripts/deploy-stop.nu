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

const LOG_FILE: string = "/Users/lattenero/Library/Logs/deploy-stop.log"

use ../lib/deploy.nu user-id
use ../lib/deploy-status.nu [JOBS pid-of state-of]
use ../lib/deploy-stop.nu *
use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *

type StopRow = record<job: string, label: string, state: string, pid: int, elapsed: string, action: string>

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: string]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

def elapsed-of [pid: int]: nothing -> string {
    if $pid <= 0 { return "-" }
    let probe: record = (do { ^ps -p $pid -o etime= } | complete)
    if $probe.exit_code != 0 { "-" } else { $probe.stdout | str trim }
}

# One label's bootout: the action column AND whether the line is a failure.
def bootout-job [uid: string, label: string, was_running: bool]: nothing -> string {
    let r: record = (do { ^launchctl bootout $"gui/($uid)/($label)" } | complete)
    let text: string = ([$r.stderr $r.stdout] | str join " ")
    (bootout-verdict $r.exit_code $was_running $text)
}

# One job's line: launchd's state + the action this run takes (or would take).
def scan-job [uid: string, job: string, label: string, kill: bool]: nothing -> StopRow {
    let probe: record = (do { ^launchctl print $"gui/($uid)/($label)" } | complete)
    let loaded: bool = ($probe.exit_code == 0)
    let running: bool = ($loaded and ($probe.stdout | lines | any {|l| $l =~ 'state = running'}))
    let pid: int = (if $running { pid-of $probe.stdout } else { 0 })
    let action: string = (match (action-mode-for $kill $loaded) {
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
    let kill: bool = ($force or (not $dry_run))
    let uid: string = (user-id)
    let stamp: string = (date now | format date "%Y-%m-%d %H:%M:%S")
    emit $"== deploy-stop ($stamp) kill=($kill) =="
    let rows: list<StopRow> = ($JOBS | each {|j| scan-job $uid $j.job $j.label $kill})
    emit ($rows | select job state pid elapsed action | table -w 96)
    let running: int = ($rows | where {|r| $r.state == "RUNNING"} | length)
    let failed: list<StopRow> = ($rows | where {|r| failed? $r.action})
    let warnings: list<string> = (
        $rows | each {|r| swap-warning $r.job $r.state} | where {|w| $w | is-not-empty}
    )
    $warnings | each {|w| emit $w }
    if $kill {
        emit (stop-summary ($rows | where {|r| $r.action == "stopped"} | length) $running)
        $failed | each {|r| emit $"✗ ($r.job) ($r.label): ($r.action)" }
        if ($failed | is-empty) {
            emit "the labels are free — the next deploy-all can launch"
        } else {
            emit "⚠️ some labels survived the bootout — read the lines above"
            exit 1
        }
    } else {
        emit $"read-only (--dry-run): ($running) running — the default kills the four deploy jobs"
    }
}
