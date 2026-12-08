# lib/retry.nu — the RETRY arm of the event-or-retry law, for pull-only
# signals (an HTTP endpoint has no file event). Each failed probe IS the
# event that triggers the next attempt; the backoff only spaces attempts, and
# the caller's budget is the hard deadline. The gap is a mailbox deadline over
# a silent timer job — no sleep statement anywhere, owner law 2026-12-08.
# Recursion carries the state: no mut, no while.
#
# aliases: strict

use ./log.nu [log-step]

export type Deadline = datetime
export type DelaySeconds = int
export type BudgetSeconds = int
export type Probe = closure
export type OkFlag = bool
export type JobId = int

# The gap as a deadline, never a sleep: the timer job is armed to stay silent,
# and `job recv --timeout` raises exactly at the budget — the deadline is the
# error branch and the wait ends on it.
# effect: time + job — waits one backoff gap
def await-gap [seconds: DelaySeconds]: nothing -> nothing {
    let timer: JobId = (job spawn --auto-kill { try { job recv --timeout 1day } catch { } })
    try { job recv --timeout ($seconds * 1sec) } catch { }
    try { job kill $timer } catch { }
}

# effect: time + the probe's own effects — bounded retry with backoff
def retry-inner [end: Deadline, delay_seconds: DelaySeconds, probe: Probe]: nothing -> OkFlag {
    let ok: OkFlag = (try { do $probe | into bool } catch {|_e| false })
    if $ok { return true }
    if (date now) >= $end { return false }
    log-step $"probe failed, next attempt in ($delay_seconds)s"
    await-gap $delay_seconds
    retry-inner $end ([($delay_seconds * 2) 8] | math min) $probe
}

export def retry-probe [budget_seconds: BudgetSeconds, probe: Probe]: nothing -> OkFlag {
    retry-inner ((date now) + ($budget_seconds * 1sec)) 1 $probe
}
