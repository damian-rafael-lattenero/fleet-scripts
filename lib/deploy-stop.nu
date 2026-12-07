# lib/deploy-stop.nu — the pure core of deploy-stop.nu: launchd's bootout
# verdict, the plan's action words, the summary and the fork's swap warning.
# The script keeps the launchctl/ps effects.
#
# aliases: strict

export type ExitCode = int
export type WasRunningFlag = bool
export type VerdictText = string
export type WhenFlag = bool
export type VerdictRow = record<when: WhenFlag, verdict: VerdictText>
export type VerdictRows = list<VerdictRow>
export type JobCount = int
export type SummaryText = string
export type LoadedFlag = bool
export type PlanText = string
export type ModeName = string
export type ModeRow = record<when: WhenFlag, mode: ModeName>
export type ModeRows = list<ModeRow>
export type FailedFlag = bool
export type JobName = string
export type StateName = string
export type WarningText = string

# launchd's answer per label: 0 = the teardown was accepted, 3 = the label was
# not loaded (nothing to clear — the same receipt DeploySpawn's bootout ladder
# reads), anything else keeps launchd's own words. THE ROWS ARE THE LAW: the
# first matching verdict wins, so "stopped" only claims a job that WAS running
# (an idle label is cleared, not stopped).
export def bootout-verdict [code: ExitCode, was_running: WasRunningFlag, text: VerdictText]: nothing -> VerdictText {
    let rows: VerdictRows = [
        {when: ($code == 0 and $was_running), verdict: "stopped"}
        {when: ($code == 0), verdict: "cleared (was idle)"}
        {when: ($code == 3), verdict: "was not loaded"}
        {when: true, verdict: $"FAILED exit ($code): ($text | str trim)"}
    ]
    $rows | where when | first | get verdict
}

# How many RUNNING jobs the force actually stopped.
export def stop-summary [stopped: JobCount, running: JobCount]: nothing -> SummaryText {
    $"stopped ($stopped) of ($running) running deploy jobs"
}

# The plan's action column: what --force WOULD do.
export def plan-action [loaded: LoadedFlag]: nothing -> PlanText {
    if $loaded { "would bootout" } else { "— not loaded" }
}

# The per-label mode, as data (the dispatch-chain law): the report plans, a
# kill clears the loaded labels and skips the unloaded ones. The owner's
# ruling (3/12): the KILL is the default — `--dry-run` asks for the plan.
export def action-mode-for [kill: LoadedFlag, loaded: LoadedFlag]: nothing -> ModeName {
    let rows: ModeRows = [
        {when: (not $kill), mode: "plan"}
        {when: $loaded, mode: "kill"}
        {when: true, mode: "skip"}
    ]
    $rows | where when | first | get mode
}

# Any FAILED verdict makes the script's exit non-zero.
export def failed? [action: VerdictText]: nothing -> FailedFlag {
    $action | str starts-with "FAILED"
}

# THE OWNER'S RULING (2026-12-03): force kills ALL FOUR deploy jobs, the fork
# included. The fork's --quit arc force-closes ZCode and then swaps
# /Applications/ZCode.app (rm -rf + ditto, build-install.nu): a kill inside
# that window leaves the app missing until the next fork deploy. The warning
# is honest, not a block.
export def swap-warning [job: JobName, state: StateName]: nothing -> WarningText {
    if ($job == "fork") and ($state == "RUNNING") {
        "⚠️ the fork is mid-arc: a kill during its close/swap can leave /Applications/ZCode.app missing until the next fork deploy"
    } else {
        ""
    }
}
