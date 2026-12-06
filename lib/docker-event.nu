# lib/docker-event.nu — wait for a container's HEALTH event, never a poll.
# A compose service with a healthcheck emits `health_status: healthy` on the
# docker event stream; `docker events --since` replays the one that may have
# landed between our inspect and our subscription.
#
# aliases: strict

export type ContainerName = string
export type Budget = duration
export type EventFlag = bool
export type JobId = int
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type SinceStamp = string
export type StatusLine = string

# pure
export def healthy? [status: StatusLine]: nothing -> EventFlag {
    (($status | str trim) == 'healthy')
}

# pure — EXACT: "health_status: unhealthy" CONTAINS the word healthy, and the
# substring check made a sick container pass (the containers-verdict lesson).
export def healthy-event? [line: StatusLine]: nothing -> EventFlag {
    (($line | str trim) == 'health_status: healthy')
}

# effect: shell + job — inspect once, then subscribe to the health event
export def await-healthy [container: ContainerName, budget: Budget]: nothing -> EventFlag {
    let since: SinceStamp = (date now | format date '%s')
    let probe: ShellRun = (^docker inspect --format '{{.State.Health.Status}}' $container | complete)
    if $probe.exit_code == 0 and (healthy? $probe.stdout) { return true }
    let watcher: JobId = (job spawn --auto-kill {
        ^docker events --since $since --filter $"container=($container)" --filter 'event=health_status' --format '{{.Status}}'
        | where {|l| healthy-event? $l}
        | first
        | default null
        | if ($in != null) { job send 0 }
    })
    let answered: EventFlag = (try {
        job recv --timeout $budget | ignore
        true
    } catch { false })
    try { job kill $watcher } catch { }
    $answered
}
