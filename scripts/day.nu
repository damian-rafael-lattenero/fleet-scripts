#!/opt/homebrew/bin/nu
# day.nu — the fleet day brief, ONE read-only shot: commits across the
# fleet repos, memories the brain learned, deploys run, fresh errors —
# everything the last N hours produced, one command from any terminal.
# Composes the family verbatim (deploy-status and fleet-errors speak their
# own sections; day adds the two sections only it owns: commits, memories).
# Every line goes to stdout AND ~/Library/Logs/day.log.
#
# aliases: strict

use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use ../lib/day.nu *
use ../lib/json-lines.nu *

export type LogPath = string
export type BrainPath = string
export type ScriptsRoot = string
export type LineText = string
export type HoursCount = int
export type SinceText = string
export type Stamp = string
export type CutoffAt = datetime
export type TotalCount = int
export type Repos = list<string>
export type RunOut = record<exit_code: int, stdout: string, stderr: string>
export type RepoBriefs = list<RepoBrief>
export type MemoryBriefs = list<MemoryBrief>
export type MemoryWindow = JsonRecords

const LOG_FILE: LogPath = "/Users/lattenero/Library/Logs/day.log"
const BRAIN: BrainPath = "/Users/lattenero/Projects/agent-brain/core/build/install/agent-brain/bin/agent-brain"
const SCRIPTS: ScriptsRoot = "/Users/lattenero/Scripts"

# The brief shapes and their projections ride lib/day.nu (tested).

$env.config.table.mode = "thin"

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: LineText]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

def fleet-repos []: nothing -> Repos {
    # same enumeration law as worktree-sweep: direct ~/Projects/* git repos,
    # plus the ~/Scripts hub itself — it carries fleet commits too.
    ls /Users/lattenero/Projects
    | where type == dir
    | get name
    | where {|d| ($d + "/.git") | path exists }
    | append $SCRIPTS
}

def commits-section [hours: HoursCount]: nothing -> nothing {
    let since: SinceText = $"($hours) hours ago"
    emit $'== commits — last ($hours)h =='
    let rows: RepoBriefs = (fleet-repos | each {|repo|
        let {exit_code: $code, stdout: $stdout}: RunOut = (do { git -C $repo log --since $since --oneline } | complete)
        if $code != 0 { [] } else {
            # git colorizes even piped on this machine — ansi strip BEFORE
            # parsing (the anti-patterns law #18, measured on worktree-sweep).
            repo-briefs $repo ($stdout | ansi strip | lines)
        }
    } | flatten)
    if ($rows | is-empty) {
        emit "no commits in the window — the fleet is quiet"
    } else {
        emit ($rows | sort-by -r n | table)
        let total: TotalCount = ($rows | get n | math sum)
        emit $"total: ($total) commits across ($rows | length) repos"
    }
}

def memories-section [hours: HoursCount]: nothing -> nothing {
    emit $'== memories learned — last ($hours)h =='
    let cutoff: CutoffAt = ((date now) - ($hours * 1hr))
    let {exit_code: $code, stdout: $stdout}: RunOut = (do { ^$BRAIN memory recent --k 40 } | complete)
    if $code != 0 {
        emit "brain degraded: memory recent unavailable"
        return
    }
    let all: MemoryWindow = (in-window ($stdout | json-or-null "list" | default []) $cutoff)
    # newest first (the CLI's own order), and a BRIEF — cap the display,
    # count everything (lib/day.nu).
    let rows: MemoryBriefs = (memory-briefs $all)
    if ($rows | is-empty) {
        emit "the brain learned nothing new in the window"
    } else {
        emit ($rows | table)
        emit $"total: ($all | length) memories in the window — showing the latest ($rows | length)"
    }
}

def main [--hours: HoursCount = 24  # the look-back window for every section
]: nothing -> nothing {
    let stamp: Stamp = (date now | format date "%Y-%m-%d %H:%M")
    emit $"== fleet day brief — ($stamp), window ($hours)h =="

    commits-section $hours
    memories-section $hours

    emit "== deploys =="
    let {stdout: $dsOut}: RunOut = (do { nu $"($SCRIPTS)/deploy-status.nu" } | complete)
    emit ($dsOut | str trim -r)

    emit $'== fresh errors — window ($hours)h =='
    let since: SinceText = $"($hours)hr"
    let {exit_code: $feCode, stdout: $feOut}: RunOut = (do { nu $"($SCRIPTS)/fleet-errors.nu" --since $since } | complete)
    emit ($feOut | str trim -r)
    emit $'fleet-errors exit: ($feCode) — 1 means fresh errors, 0 means quiet'
}
