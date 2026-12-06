# lib/retry.nu — the RETRY arm of the event-or-retry law, for pull-only
# signals (an HTTP endpoint has no file event). Each failed probe IS the
# event that triggers the next attempt; the backoff only spaces attempts, and
# the caller's budget is the hard deadline. Recursion carries the state: no
# mut, no while, and the interval is never the synchronization.
#
# aliases: strict

export type Deadline = datetime
export type DelaySeconds = int
export type BudgetSeconds = int
export type Probe = closure
export type OkFlag = bool

# effect: time + the probe's own effects — bounded retry with backoff
def retry-inner [end: Deadline, delay_seconds: DelaySeconds, probe: Probe]: nothing -> OkFlag {
    let ok: OkFlag = (try { do $probe | into bool } catch {|_e| false })
    if $ok { return true }
    if (date now) >= $end { return false }
    sleep ($delay_seconds * 1sec)
    retry-inner $end ([($delay_seconds * 2) 8] | math min) $probe
}

export def retry-probe [budget_seconds: BudgetSeconds, probe: Probe]: nothing -> OkFlag {
    retry-inner ((date now) + ($budget_seconds * 1sec)) 1 $probe
}
