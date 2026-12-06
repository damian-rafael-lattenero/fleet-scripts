# lib/file-event.nu — wait for a FILE CREATION event, never a poll. The tab's
# started marker and colima's docker socket are filesystems events: `watch`
# reports the creation, `job recv --timeout` is the deadline, and the answer
# is a bool. No interval, no predicate loop, no blind sleep.
#
# aliases: strict

export type TargetPath = path
export type NameText = string
export type Budget = duration
export type EventFlag = bool
export type JobId = int

# effect: filesystem + job — watches the parent directory, takes the first
# event for the target's basename, and kills the watcher either way
export def await-created [target: TargetPath, budget: Budget]: nothing -> EventFlag {
    if ($target | path exists) { return true }
    let dir: TargetPath = ($target | path dirname)
    if not ($dir | path exists) { return false }
    let name: NameText = ($target | path basename)
    let watcher: JobId = (job spawn --auto-kill { watch $dir | where {|e| ($e.path | path basename) == $name} | first | default null | if ($in != null) { job send 0 } })
    let answered: EventFlag = (try {
        job recv --timeout $budget | ignore
        true
    } catch { false })
    try { job kill $watcher } catch { }
    $answered
}
