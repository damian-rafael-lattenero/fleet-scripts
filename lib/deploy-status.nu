# lib/deploy-status.nu — the pure core of deploy-status.nu: the three state
# classifiers as predicate tables (probe state, cpu verdict, end marker) plus
# the pid and last-line projections. The script keeps the launchctl/ps/tail
# effects.
#
# aliases: strict
use /Users/lattenero/Scripts/nushell-fp/mods/fmt.nu *

export type ProbeFlag = bool
export type RunningFlag = bool
export type StateName = string
export type WhenFlag = bool
export type StateRow = record<when: WhenFlag, state: StateName>
export type StateRows = list<StateRow>
export type StdoutText = string
export type LineText = string
export type Lines = list<LineText>
export type Pid = int
export type Pids = list<Pid>
export type CpuSample = float
export type CpuPercent = float
export type CpuVerdictText = string
export type MarkerText = string
export type MarkerRow = record<when: WhenFlag, marker: MarkerText>
export type MarkerRows = list<MarkerRow>
export type PortText = string
export type Port = int
export type PortRow = record<port: PortText>
export type PortRows = list<PortRow>

# not loaded wins, then RUNNING, then the honest idle catch-all.
export def state-of [probe_ok: ProbeFlag, running: RunningFlag]: nothing -> StateName {
    let rows: StateRows = [
        {when: (not $probe_ok), state: "not loaded"}
        {when: $running, state: "RUNNING"}
        {when: true, state: "idle"}
    ]
    $rows | where when | first | get state
}

# The launchd print's pid line; 0 when absent.
export def pid-of [stdout: StdoutText]: nothing -> Pid {
    let rows: Lines = ($stdout | lines | where {|l| ($l | str trim) =~ '^pid = \d+' })
    if ($rows | is-empty) { 0 } else { ($rows | get 0 | str trim | str replace -r 'pid = ' '' | into int) }
}

# Two cpu samples: a breathing job is alive, ~0% twice is the STUCK suspect
# (the 23:56 fork deploy's death shape).
export def cpu-verdict [c1: CpuSample, c2: CpuSample]: nothing -> CpuVerdictText {
    if (($c1 + $c2) > 5.0) {
        $"RUNNING alive cpu ($c1)/($c2)%"
    } else {
        $"STUCK SUSPECT cpu ($c1)/($c2)%"
    }
}

# ✗ convicts first, then done, then the honest unknown — row order is the law.
export def marker-of [tail: Lines]: nothing -> MarkerText {
    let rows: MarkerRows = [
        {when: ($tail | any {|l| $l =~ '✗|BUILD FAILED'}), marker: "last run FAILED"}
        {when: ($tail | any {|l| $l =~ '\bdone\b'}), marker: "last run done"}
        {when: true, marker: "running or unknown end"}
    ]
    $rows | where when | first | get marker
}

# The LAST line of the current run, hard-wrapped so a stack-trace token never
# blows the table width.
export def last-line [tail: Lines]: nothing -> LineText {
    if ($tail | is-empty) { "no log" } else { hard-wrap ($tail | last) 35 }
}

# THE DEPLOY JOB TABLE — ONE home, TWO consumers (deploy-status and
# deploy-stop). A second copy is how the phone lost the fork: deploy-status
# carried `com.zcode.deploy-fork` while the daemon arms
# `com.zcode.bot-fork-deploy`, so the very job blocking a deploy read «idle»
# (measured 3/12, the owner's refused deploy-all).
export type JobName = string
export type LabelName = string
export type LogPath = string
type Job = record<job: JobName, label: LabelName, log: LogPath>
export type Jobs = list<Job>

# One `ps -axo pid=,ppid=,%cpu=` row (the type alias law: the fold's input is
# a name, not a shape spelled three times).
export type PsRow = record<pid: Pid, ppid: Pid, cpu: CpuSample>
export type PsRows = list<PsRow>

export const JOBS: Jobs = [
    {job: "brain", label: "com.zcode.brain-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-brain.log"}
    {job: "bot", label: "com.zcode.bot-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-daemon.log"}
    {job: "whatsapp", label: "com.zcode.wd-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-whatsapp.log"}
    {job: "fork", label: "com.zcode.bot-fork-deploy", log: "/Users/lattenero/.zcode/bot-kotlin/logs/deploy-fork.log"}
]

# The script samples ONCE per tick and every job folds from the same snapshot
# (four jobs, one ps).
export def ps-rows [text: StdoutText]: nothing -> PsRows {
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
export def tree-pids [rows: PsRows, root: Pid]: nothing -> Pids {
    let kids: Pids = ($rows | where ppid == $root | get pid)
    [$root] ++ ($kids | each {|k| tree-pids $rows $k } | flatten)
}

export def cpu-of-tree [rows: PsRows, root: Pid]: nothing -> CpuPercent {
    let ids: Pids = (tree-pids $rows $root)
    let hits: PsRows = ($rows | where {|r| $r.pid in $ids})
    if ($hits | is-empty) { 0.0 } else { $hits | get cpu | math sum }
}

export def cpu-of-pid [rows: PsRows, pid: Pid]: nothing -> CpuPercent {
    let hits: PsRows = ($rows | where pid == $pid)
    if ($hits | is-empty) { 0.0 } else { $hits | get cpu | first }
}

# The gradle daemon behind a wrapper job: the wrapper is a CLIENT, and its
# loopback ESTABLISHED socket names the daemon's port; the LISTENER on that
# port is the pid doing the work (measured 3/12: the brain job read 0.0/0.0%
# for 17 min while its daemon held 197% — the 21/11 «0% = stuck» law was
# measured on pnpm builds, which run inside the job's tree).
export def daemon-port-of [lsof_text: StdoutText]: nothing -> Port {
    let lines: Lines = (
        $lsof_text | lines | where {|l| ($l =~ 'ESTABLISHED') and ($l =~ '127\.0\.0\.1:\d+->127\.0\.0\.1:\d+')}
    )
    if ($lines | is-empty) { return 0 }
    let parsed: PortRows = ($lines | last | parse -r '127\.0\.0\.1:\d+->127\.0\.0\.1:(?<port>\d+)')
    if ($parsed | is-empty) { return 0 }
    ($parsed | get 0.port | into int)
}
