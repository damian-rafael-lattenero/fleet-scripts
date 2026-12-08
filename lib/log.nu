# lib/log.nu — the logging law's one primitive (owner 2026-12-08: every step
# logs, in every language; in nushell no more than a minute may pass silent).
# The sink is stderr: the tab runner already tees both streams into run.log, so
# a logged step is a durable line with no new store. The line is timestamped at
# the edge; the message is the caller's.
#
# aliases: strict

export type LogText = string
export type StampText = string

# effect: stdout/stderr — one timestamped step line on stderr
export def log-step [msg: LogText]: nothing -> nothing {
    let now: StampText = (date now | format date '%FT%T%:z')
    print -e $"[log] ($now) ($msg)"
}
