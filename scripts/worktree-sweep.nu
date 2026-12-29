#!/opt/homebrew/bin/nu
# worktree-sweep.nu — the audit-then-clean sweep of 17/11 and 18/11,
# scripted. READ-ONLY by default: it names every stale candidate and why.
# --clean removes only what passes the built-in gate — merged into the
# repo's main branch AND a clean working tree — via the git-native commands
# (worktree remove + branch -d), which refuse anything else by construction.
# --clean --remote also deletes the MERGED remote branches (bare branch
# names: the origin/ prefix form fails — measured 15/11).
# Every decision is emitted; the run appends to
# ~/Library/Logs/worktree-sweep.log. Scope: direct ~/Projects/* repos
# (the nested notes repos are intentionally out of this sweep), PLUS the
# orphan-fixture section: test-sown git CLONES in ~/Projects/.worktrees
# (their .git is a DIRECTORY — a real worktree carries a .git FILE — with
# no origin; nothing registers them, so the repo audit is blind by
# design). --clean removes only those older than ORPHAN_MIN_AGE — a fresh
# fixture may belong to a live test run.
#
# aliases: strict

use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use /Users/lattenero/Scripts/lib/log.nu [log-step]
use ../lib/worktree.nu *
use ../lib/worktree-sweep.nu *

export type LogPath = string
export type WorktreesDir = string
export type MinAge = duration
export type LineText = string
export type RepoDir = string
export type RepoName = string
export type BranchName = string
export type PathText = string
export type StampText = string
export type Count = int
export type Flag = bool
export type Repos = list<string>
export type BranchNames = list<string>
export type PorcelainBlocks = list<PorcelainBlock>
export type SweepRows = list<SweepRow>
export type ExecRule = record<when: closure, run: closure>
export type ExecRules = list<ExecRule>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

const LOG_FILE: LogPath = "/Users/lattenero/Library/Logs/worktree-sweep.log"
# The agent worktree folder — where the orphan-fixture section hunts the
# test-sown git clones the repo audit can never see.
const WT_DIR: WorktreesDir = "/Users/lattenero/Projects/.worktrees"
# An orphan clone younger than this stays: a fixture seconds-to-minutes
# old may belong to a test run STILL alive; anything older is leftover.
const ORPHAN_MIN_AGE: MinAge = 1hr

# Nested script nu does NOT load config.nu — the owner's thin theme rides
# the script itself (measured 21/11).
$env.config.table.mode = "thin"
const PROTECTED: BranchNames = [master main damian develop]

# The sweep shapes ride lib/worktree-sweep.nu (tested); the porcelain parse
# rides lib/worktree.nu.

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: LineText]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

def repos []: nothing -> Repos {
    ls /Users/lattenero/Projects
    | where type == dir
    | get name
    | where {|d| ($d + "/.git") | path exists }
}

def main-branch [repo: RepoDir]: nothing -> BranchName {
    # The fleet's one order (lib MAIN_CANDIDATES): damian rides AFTER the
    # defaults because the fork's main line IS damian — ZCode once read as
    # "skip" when only master/main were probed. PROTECTED already knew it.
    let present: BranchNames = ($MAIN_CANDIDATES | where {|b|
        ((do { ^git -C $repo rev-parse --verify $b } | complete).exit_code == 0)
    })
    pick-branch-of $MAIN_CANDIDATES $present
}

# merged local branch names, BOTH markers stripped — the `*` current branch
# and the `+` checked-out-in-a-linked-worktree marker — via the shared lib
# helper. The old `*`-only strip left `+ agent/x` standing: it escaped the
# inWts filter as a phantom candidate and --clean ran `branch -d '+ agent/x'`
# (measured 29/11; wt-done had the cure, the sweep never got it).
def merged-locals [repo: RepoDir, mb: BranchName]: nothing -> BranchNames {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^git -C $repo branch --merged $mb } | complete)
    if $code != 0 { return [] }
    # git colors its output even piped on this machine — the ANSI escapes
    # made "master" invisible to PROTECTED and -d would have offered it
    # (measured 21/11); ansi strip first, always.
    $stdout
    | ansi strip
    | lines
    | each {|l| strip-branch-markers $l }
    | where {|b| ($b | is-not-empty) and (not ($b in $PROTECTED)) }
}

def branch-in-worktrees [repo: RepoDir]: nothing -> BranchNames {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^git -C $repo worktree list --porcelain } | complete)
    if $code != 0 { return [] }
    porcelain-blocks $stdout | get branch | where {|b| $b | is-not-empty }
}

def audit [repo: RepoDir]: nothing -> SweepRows {
    let mb: BranchName = (main-branch $repo)
    if $mb == "" { return [{repo: ($repo | path basename), item: "-", action: "skip", why: "no master/main/damian branch"}] }
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^git -C $repo worktree list --porcelain } | complete)
    if $code != 0 { return [{repo: ($repo | path basename), item: "-", action: "skip", why: "git worktree list failed"}] }
    let inWts: BranchNames = (branch-in-worktrees $repo)
    let merged: BranchNames = (merged-locals $repo $mb)
    # worktrees beyond the main one (lib/worktree.nu's linked-blocks):
    # candidate when the branch is merged and the tree is clean (git refuses
    # the rest even at --clean time). The verdict table rides the lib.
    let wts: PorcelainBlocks = (linked-blocks $stdout)
    let wtRows: SweepRows = ($wts | each {|{$path, $branch}|
        let dirty: Flag = (((do { ^git -C $path status --porcelain } | complete).stdout | str trim) != "")
        let v: Verdict = (wt-verdict $dirty ($branch in $merged) $mb)
        {repo: ($repo | path basename), item: $"($branch) at ($path)", action: $v.action, why: $v.why}
    })
    # merged local branches not checked out anywhere and not the main line.
    let brRows: SweepRows = ($merged
        | where {|b| not ($b in $inWts) }
        | each {|b| {repo: ($repo | path basename), item: $b, action: "BRANCH-able", why: $"merged into ($mb), no worktree"} })
    $wtRows ++ $brRows
}

# Orphan fixtures in the agent worktree folder: test-sown git CLONES — the
# .git inside is a DIRECTORY (a real worktree carries a .git FILE pointing
# at its owning repo) and no origin claims them. Nothing registers them in
# any repo's worktree list, so the audit above is blind to them by design.
# Verdict as a predicate table (the mode-table law): real-worktree first,
# then origin-owned clone, then the age gate over the fixture class.
def orphan-audit []: nothing -> SweepRows {
    if not ($WT_DIR | path exists) { return [] }
    ls $WT_DIR
    | where type == dir
    | each {|{$name, $modified}|
        let dotgit: PathText = ($name + "/.git")
        let isClone: Flag = (($dotgit | path exists) and (($dotgit | path type) == "dir"))
        let originLive: Flag = ((do { ^git -C $name remote get-url origin } | complete).exit_code == 0)
        let ageH: Hours = (age-h $modified (date now))
        let v: Verdict = (orphan-verdict $isClone $originLive $ageH ($ORPHAN_MIN_AGE / 1hr | into int))
        {repo: "orphan", item: $name, action: $v.action, why: $"($v.why) — age ($ageH)h"}
    }
}

# One executor per action kind — the mode-table law again: rows pick the
# branch, only the winner runs (no else-if chain). The ORPHAN row carries
# the full path in item; the gate already vetted its age at audit time.
def sweep-exec [r: SweepRow, remote: Flag]: nothing -> nothing {
    let branches: ExecRules = [
        {when: {|rr: SweepRow| $rr.action =~ 'ORPHAN'}
         run: {|| log-step $"removing orphan fixture ($r.item)"
                 rm -rf $r.item
                 emit $"orphan fixture removed: ($r.item)" }}
        {when: {|rr: SweepRow| $rr.action =~ 'CLEAN'}
         run: {|| let parts: ItemParts = (item-parts $r.item)
                 let {exit_code: $remCode}: ShellRun = (do { ^git worktree remove $parts.path } | complete)
                 emit $"worktree remove ($parts.path): exit ($remCode)"
                 let {exit_code: $bdCode}: ShellRun = (do { ^git -C /Users/lattenero/Projects/($r.repo) branch -d $parts.branch } | complete)
                 emit $"branch -d ($parts.branch): exit ($bdCode)" }}
        {when: {|rr: SweepRow| true}
         run: {|| let {exit_code: $bdCode}: ShellRun = (do { ^git -C /Users/lattenero/Projects/($r.repo) branch -d $r.item } | complete)
                 emit $"branch -d ($r.item): exit ($bdCode)"
                 if $remote {
                     let name: BranchName = ($r.item | str replace "origin/" "")
                     let {exit_code: $pdCode}: ShellRun = (do { ^git -C /Users/lattenero/Projects/($r.repo) push origin --delete $name } | complete)
                     emit $"push origin --delete ($name): exit ($pdCode)"
                 } }}
    ]
    ($branches | where {|row| do $row.when $r } | first | get run | do $in)
}

def main [--clean, --remote]: nothing -> nothing {
    let stamp: StampText = (date now | format date "%Y-%m-%d %H:%M:%S")
    emit $"== worktree-sweep ($stamp) — clean=($clean) remote=($remote) =="
    let repos: Repos = (repos)
    emit $"fleet repos: ($repos | length)"
    let rows: SweepRows = (($repos | each {|r| audit $r } | flatten) ++ (orphan-audit))
    let cleanable: SweepRows = ($rows | where {|r| $r.action =~ 'able' })
    emit ($rows | where {|r| $r.action != "KEEP" } | table -w 85)
    let keeps: Count = ($rows | where action == KEEP | length)
    emit $"keeps — not merged or dirty: ($keeps)"
    if ($cleanable | is-empty) {
        emit "nothing to sweep"
        exit 0
    }
    if not $clean {
        emit $"($cleanable | length) candidates — re-run with --clean to execute"
        exit 0
    }
    for r in $cleanable {
        sweep-exec $r $remote
    }
    emit "sweep complete"
}
