# lib/deploy-status.nu — the pure core of deploy-status.nu: the three state
# classifiers as predicate tables (probe state, cpu verdict, end marker) plus
# the pid and last-line projections. The script keeps the launchctl/ps/tail
# effects.
use /Users/lattenero/Scripts/nushell-fp/mods/fmt.nu *

# not loaded wins, then RUNNING, then the honest idle catch-all.
export def state-of [probe_ok: bool, running: bool]: nothing -> string {
    let rows: list<record<when: bool, state: string>> = [
        {when: (not $probe_ok), state: "not loaded"}
        {when: $running, state: "RUNNING"}
        {when: true, state: "idle"}
    ]
    $rows | where when | first | get state
}

# The launchd print's pid line; 0 when absent.
export def pid-of [stdout: string]: nothing -> int {
    let rows: list<string> = ($stdout | lines | where {|l| ($l | str trim) =~ '^pid = \d+' })
    if ($rows | is-empty) { 0 } else { ($rows | get 0 | str trim | str replace -r 'pid = ' '' | into int) }
}

# Two cpu samples: a breathing job is alive, ~0% twice is the STUCK suspect
# (the 23:56 fork deploy's death shape).
export def cpu-verdict [c1: float, c2: float]: nothing -> string {
    if (($c1 + $c2) > 5.0) {
        $"RUNNING alive cpu ($c1)/($c2)%"
    } else {
        $"STUCK SUSPECT cpu ($c1)/($c2)%"
    }
}

# ✗ convicts first, then done, then the honest unknown — row order is the law.
export def marker-of [tail: list<string>]: nothing -> string {
    let rows: list<record<when: bool, marker: string>> = [
        {when: ($tail | any {|l| $l =~ '✗|BUILD FAILED'}), marker: "last run FAILED"}
        {when: ($tail | any {|l| $l =~ '\bdone\b'}), marker: "last run done"}
        {when: true, marker: "running or unknown end"}
    ]
    $rows | where when | first | get marker
}

# The LAST line of the current run, hard-wrapped so a stack-trace token never
# blows the table width.
export def last-line [tail: list<string>]: nothing -> string {
    if ($tail | is-empty) { "no log" } else { hard-wrap ($tail | last) 35 }
}

# THE DEPLOY JOB TABLE — ONE home, TWO consumers (deploy-status and
# deploy-stop). A second copy is how the phone lost the fork: deploy-status
# carried `com.zcode.deploy-fork` while the daemon arms
# `com.zcode.bot-fork-deploy`, so the very job blocking a deploy read «idle»
# (measured 3/12, the owner's refused deploy-all).
type Job = record<job: string, label: string, log: string>

# One `ps -axo pid=,ppid=,%cpu=` row (the type alias law: the fold's input is
# a name, not a shape spelled three times).
type PsRow = record<pid: int, ppid: int, cpu: float>

export const JOBS: list<Job> = [
    {job: "brain", label: "com.zcode.brain-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-brain.log"}
    {job: "bot", label: "com.zcode.bot-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-daemon.log"}
    {job: "whatsapp", label: "com.zcode.wd-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-whatsapp.log"}
    {job: "fork", label: "com.zcode.bot-fork-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-fork.log"}
]

# The script samples ONCE per tick and every job folds from the same snapshot
# (four jobs, one ps).
export def ps-rows [text: string]: nothing -> list<PsRow> {
    $text
    | lines
    | where {|l| $l =~ '^\s*\d+\s+\d+\s+[0-9.]+$'}
    | parse -r '^\s*(?<pid>\d+)\s+(?<ppid>\d+)\s+(?<cpu>[0-9.]+)'
    | each {|r| {pid: ($r.pid | into int), ppid: ($r.ppid | into int), cpu: ($r.cpu | into float)} }
}

# The reachable set under a pid: the job's own script is often idle while its
# CHILDREN build (nu waits on pnpm/tsc/electron-builder), so the progress
# proof is the TREE's cpu, not the root's (measured 3/12: job 0.0% for 15 min
# while its electron-builder heartbeat wrote the log).
export def tree-pids [rows: list<PsRow>, root: int]: nothing -> list<int> {
    let kids: list<int> = ($rows | where ppid == $root | get pid)
    [$root] ++ ($kids | each {|k| tree-pids $rows $k } | flatten)
}

export def cpu-of-tree [rows: list<PsRow>, root: int]: nothing -> float {
    let ids: list<int> = (tree-pids $rows $root)
    let hits: list<PsRow> = ($rows | where {|r| $r.pid in $ids})
    if ($hits | is-empty) { 0.0 } else { $hits | get cpu | math sum }
}

export def cpu-of-pid [rows: list<PsRow>, pid: int]: nothing -> float {
    let hits: list<PsRow> = ($rows | where pid == $pid)
    if ($hits | is-empty) { 0.0 } else { $hits | get cpu | first }
}

# The gradle daemon behind a wrapper job: the wrapper is a CLIENT, and its
# loopback ESTABLISHED socket names the daemon's port; the LISTENER on that
# port is the pid doing the work (measured 3/12: the brain job read 0.0/0.0%
# for 17 min while its daemon held 197% — the 21/11 «0% = stuck» law was
# measured on pnpm builds, which run inside the job's tree).
export def daemon-port-of [lsof_text: string]: nothing -> int {
    let lines: list<string> = (
        $lsof_text | lines | where {|l| ($l =~ 'ESTABLISHED') and ($l =~ '127\.0\.0\.1:\d+->127\.0\.0\.1:\d+')}
    )
    if ($lines | is-empty) { return 0 }
    let parsed: table<port: string> = ($lines | last | parse -r '127\.0\.0\.1:\d+->127\.0\.0\.1:(?<port>\d+)')
    if ($parsed | is-empty) { return 0 }
    ($parsed | get 0.port | into int)
}
