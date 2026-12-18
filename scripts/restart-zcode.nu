#!/Users/lattenero/.local/bin/nu-nightly
# restart-zcode.nu — the ONE hard restart of ZCode on this Mac (the owner's
# 10/12: «it should be hard restart, stop all in zcode and restart», as the
# fleet verb `restart-zcode`). Every other script that closed or reopened
# the app calls THIS one: build-install's close/open legs import `close-all`
# and `open-app`, and the bot's phone door arms `fleet tab` with the verb.
#
# WHY NOT THE QUIT EVENT. The app intercepts every polite quit with the
# «Quit Z Code? In-progress sessions: 1» modal — measured 10/12: with a
# prompt running, `osascript ... to quit` waits on that dialog forever and
# the phone saw no restart. A modal is a refusal; this script never talks
# to it. SIGKILL is kernel-side: no dialog survives it, and the session
# store persists continuously (the 27/11 force-close law), so nothing
# durable is lost — the running turn is interrupted, which is exactly what
# the owner asked for.
#
# WHAT «ALL IN ZCODE» MEANS. Every process whose comm is the app main
# (`ZCode`), whose executable lives inside /Applications/ZCode.app (the
# Electron helpers and the bundled ripgrep), and the CLI runners the app
# spawns (`zcode-cli`, `zcode-node-repl-mcp`). NEVER the bot daemon, the
# fleet or Ghostty.
#
# THE LADDER, no waiting at all:
#   1. census the ZCode processes from EXTERNAL ps (nu's builtin lies about
#      zombies; the anchored regex is whitespace-proof — the 1/12 padding
#      trap);
#   2. SIGKILL them (main, helpers and CLIs in one pass);
#   3. census again; a survivor gets ONE more KILL pass, then the script
#      refuses to reopen — an honest failure beats a half restart;
#   4. /usr/bin/open /Applications/ZCode.app (explicit path, never -a).
# The fresh pid and the bot's channel reconnect are the daemon's receipt
# (RestartSpawn), not this script's guess.
#
#   fleet restart-zcode             hard restart
#   fleet restart-zcode --dry-run   the census only: no kill, no open
#
# aliases: strict

use ../lib/log.nu [log-step]

export type Pid = int
export type Comm = string
export type ProcRow = record<pid: int, comm: string>
export type ProcRows = list<ProcRow>
export type Line = string
export type Lines = list<Line>
export type KillLines = list<Line>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type ExePath = string
export type AppName = string
export type BundlePrefix = string
export type CommList = list<Comm>
export type PsOutput = string
export type Flag = bool
export type WhyText = Line

# The census as a tagged answer: a failed ps is data, never an exit from a
# library call.
export type CensusOutcome = record<ok: Flag, rows: ProcRows, why: WhyText>
export type CloseOutcome = record<ok: Flag, lines: KillLines, survivors: ProcRows>

const PS: ExePath = "/bin/ps"
const KILL: ExePath = "/bin/kill"
const OPEN: ExePath = "/usr/bin/open"
const APP: AppName = "ZCode"
const APP_PATH: AppName = "/Applications/ZCode.app"
const APP_BUNDLE: BundlePrefix = "/Applications/ZCode.app/"
const CLI_COMMS: CommList = ["zcode-cli", "zcode-node-repl-mcp"]

# Pure: `ps -axo pid=,comm=` output as rows. The anchored regex absorbs the
# right-padding that made `parse "{pid} {comm}"` put the padding inside comm
# and lose every pid (the 1/12 trap that left a deploy swapping under a live
# app).
export def parse-procs [ps_output: PsOutput]: nothing -> ProcRows {
    $ps_output
    | lines
    | parse -r '^\s*(?<pid>\d+)\s+(?<comm>.+)$'
    | each {|row| {pid: ($row.pid | into int), comm: ($row.comm | str trim)} }
}

# Pure: one process's comm belongs to ZCode — the main, the bundle's
# helpers/tools (a full executable path), or a CLI runner (bare comm).
export def is-zcode [comm: Comm]: nothing -> Flag {
    ($comm == $APP) or ($comm | str starts-with $APP_BUNDLE) or ($comm in $CLI_COMMS)
}

# Pure: the census filtered to the app's own processes.
export def zcode-procs [rows: ProcRows]: nothing -> ProcRows {
    $rows | where {|row| is-zcode $row.comm}
}

# The live census, read once through the EXTERNAL ps.
def census []: nothing -> CensusOutcome {
    let run: ShellRun = (do { ^$PS -axo pid=,comm= } | complete)
    if $run.exit_code != 0 {
        return {ok: false, rows: [], why: $"ps failed: ($run.stderr | str trim)"}
    }
    {ok: true, rows: (parse-procs $run.stdout), why: ""}
}

# One SIGKILL per pid; a pid that is already gone is said, not failed.
def kill-pass [rows: ProcRows]: nothing -> KillLines {
    $rows | each {|row|
        let run: ShellRun = (do { ^$KILL -KILL $row.pid } | complete)
        if $run.exit_code == 0 {
            $"✓ killed ($row.pid) ($row.comm)"
        } else {
            $"· ($row.pid) already gone: ($run.stderr | str trim)"
        }
    }
}

# The closing verdict: the dead say so, the living are named.
def survivor-lines [left: ProcRows]: nothing -> KillLines {
    if ($left | is-empty) { return ["✓ every ZCode process is dead"] }
    $left | each {|row| $"⛔ survived: ($row.pid) ($row.comm)"}
}

# The shared close edge (build-install imports this): two bounded KILL
# passes, no wait invented. ok=false names the survivors or the ps failure.
export def close-all []: nothing -> CloseOutcome {
    let first: CensusOutcome = (census)
    if not $first.ok {
        return {ok: false, lines: [$first.why], survivors: []}
    }
    let victims: ProcRows = (zcode-procs $first.rows)
    if ($victims | is-empty) {
        return {ok: true, lines: ["no ZCode process was up"], survivors: []}
    }
    let killed: KillLines = (kill-pass $victims)
    let second: CensusOutcome = (census)
    if not $second.ok {
        return {ok: false, lines: ($killed ++ [$second.why]), survivors: []}
    }
    let survivors: ProcRows = (zcode-procs $second.rows)
    if ($survivors | is-empty) {
        return {ok: true, lines: ($killed ++ (survivor-lines [])), survivors: []}
    }
    let rekilled: KillLines = (kill-pass $survivors)
    let third: CensusOutcome = (census)
    if not $third.ok {
        return {ok: false, lines: ($killed ++ $rekilled ++ [$third.why]), survivors: []}
    }
    let left: ProcRows = (zcode-procs $third.rows)
    {ok: ($left | is-empty), lines: ($killed ++ $rekilled ++ (survivor-lines $left)), survivors: $left}
}

# `open /Applications/ZCode.app` — the EXPLICIT path, never `-a ZCode`:
# LaunchServices may know other copies of the same bundle id (a mounted
# official volume, the backup stash), and the name lookup could launch one of
# them instead of the fork installed here. The new pid is the receipt.
export def open-app []: nothing -> Flag {
    log-step $"restart-zcode: opening ($APP_PATH)"
    let run: ShellRun = (do { ^$OPEN $APP_PATH } | complete)
    if $run.exit_code != 0 {
        print -e $"⛔ open ($APP_PATH) failed: ($run.stderr | str trim)"
        return false
    }
    true
}

# The empty-census leg: a dry run only says it, a live run opens.
def open-when-live [dry_run: Flag]: nothing -> nothing {
    if $dry_run { return }
    print "open /Applications/ZCode.app — the app starts fresh"
    open-app | ignore
}

def main [--dry-run]: nothing -> nothing {
    let first: CensusOutcome = (census)
    if not $first.ok {
        print -e $"⛔ ($first.why)"
        exit 1
    }
    let victims: ProcRows = (zcode-procs $first.rows)
    if ($victims | is-empty) {
        print "no ZCode process is up"
        open-when-live $dry_run
        return
    }
    print $"hard restart — ($victims | length) ZCode processes:"
    for row in $victims { print $"  ($row.pid)\t($row.comm)" }
    if $dry_run {
        print "dry run — nothing killed, nothing opened"
        return
    }
    let closed: CloseOutcome = (close-all)
    for line in $closed.lines { print $line }
    if not $closed.ok { exit 1 }
    if not (open-app) { exit 1 }
    print "✓ ZCode is gone; open /Applications/ZCode.app accepted — the app starts fresh"
}
