# lib/file-event.nu — wait for a FILE CREATION event, never a poll. The tab's
# started marker and colima's docker socket are filesystems events: `watch`
# reports the creation, `job recv --timeout` is the deadline, and the answer
# is a bool. No interval, no predicate loop, no blind sleep.
#
# aliases: strict

use ./log.nu [log-step]

export type TargetPath = path
export type NameText = string
export type Budget = duration
export type Budgets = list<duration>
export type EventFlag = bool
export type JobId = int

# effect: filesystem + job — watches the parent directory, takes the first
# event for the target's basename, and kills the watcher either way. The second
# existence check closes the window between the first check and the watcher
# arming: a file born inside it still answers true.
export def await-created [target: TargetPath, budget: Budget]: nothing -> EventFlag {
    if ($target | path exists) { return true }
    let dir: TargetPath = ($target | path dirname)
    if not ($dir | path exists) { return false }
    let name: NameText = ($target | path basename)
    let watcher: JobId = (job spawn --auto-kill { watch $dir | where {|e| ($e.path | path basename) == $name} | first | default null | if ($in != null) { job send 0 } })
    let born: EventFlag = ($target | path exists)
    let answered: EventFlag = (if $born {
        true
    } else {
        try {
            job recv --timeout $budget | ignore
            true
        } catch {
            # the lost-wakeup re-check: a creation landing between the last
            # existence check and the OS subscription arming is not delivered
            # as an event — the file itself is the durable truth.
            ($target | path exists)
        }
    })
    try { job kill $watcher } catch { }
    $answered
}

# The exponential schedule as a pure value: attempt budgets double from the
# base to the 60 s ceiling — the logging law makes a silent minute impossible,
# so no attempt holds longer — and the last attempt carries the remainder, so
# the total never exceeds the cap.
# pure
export def backoff-steps [base: Budget, cap: Budget]: nothing -> Budgets {
    def go [step: Budget, total: Budget, acc: Budgets]: nothing -> Budgets {
        if ($total >= $cap) or ($step <= 0sec) { return $acc }
        let wanted: Budget = (if $step < 60sec { $step } else { 60sec })
        let next: Budget = (if $wanted < ($cap - $total) { $wanted } else { $cap - $total })
        go ($step * 2) ($total + $next) ($acc | append $next)
    }
    go $base 0sec []
}

# effect: filesystem + job — the backoff schedule spent on one marker: `any`
# short-circuits at the first attempt that sees the event, every attempt is
# watch + job recv --timeout (never a sleep), and every attempt logs its start,
# so a wait never runs a minute silent.
export def await-created-by-backoff [target: TargetPath, base: Budget, cap: Budget]: nothing -> EventFlag {
    let name: NameText = ($target | path basename)
    (backoff-steps $base $cap) | enumerate | any {|row|
        log-step $"wait for ($name), attempt (($row.index + 1)), budget (($row.item | into string))"
        await-created $target $row.item
    }
}
