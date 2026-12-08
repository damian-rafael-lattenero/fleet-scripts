#!/opt/homebrew/bin/nu
# wt-done.nu — the mirror of wt: ONE worktree's audit-then-clean. The gate
# is worktree-sweep's own law: merged into the repo's main line AND a clean
# tree, or it refuses and says why — never a force, never a guess. Targets
# ONLY ~/Projects/.worktrees/* (a main checkout is never a wt-done target).
# target: the slug, or any fragment of the worktree path.
#
# aliases: strict

export type WorktreesRoot = string
export type RepoDir = string
export type BranchName = string
export type BranchNames = list<BranchName>
export type TargetPath = string
export type TargetFragment = string
export type Targets = list<string>
export type DirtyText = string
export type MergedBranches = list<string>
export type Lines = list<string>
export type Flag = bool
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type BranchRow = record<branch: BranchName>

const WORKTREES: WorktreesRoot = "/Users/lattenero/Projects/.worktrees"

use ../lib/worktree.nu *

# The repo's main line from the fleet's one order (lib MAIN_CANDIDATES — the
# fork's main line IS damian; probing only master/main refused its merged
# branches forever). A repo whose main line is none of those names (rxjava's
# develop) declares it with origin/HEAD: that answer is the repo's own word.
def main-branch [repo: RepoDir]: nothing -> BranchName {
    let present: BranchNames = ($MAIN_CANDIDATES | where {|b|
        ((do { ^git -C $repo rev-parse --verify $b } | complete).exit_code == 0)
    })
    let picked: BranchName = (pick-branch-of $MAIN_CANDIDATES $present)
    if not ($picked | is-empty) { return $picked }
    let head: ShellRun = (do { ^git -C $repo symbolic-ref --short refs/remotes/origin/HEAD } | complete)
    if $head.exit_code != 0 { return '' }
    (($head.stdout | str trim) | str replace 'origin/' '')
}

# A SQUASH-merged branch is not an ancestor of the main line: its commit was
# replayed under a new sha. `git cherry <main> <branch>` marks a
# patch-equivalent commit with `-`, so an all-`-` answer (or no unique commit
# at all) proves nothing is unmerged — the honest gate for GitHub's squash
# merges, measured 08/12 (the PR merge left the branch "unmerged" forever).
def squash-merged [repo: RepoDir, main: BranchName, branch: BranchName]: nothing -> Flag {
    let out: ShellRun = (do { ^git -C $repo cherry $main $branch } | complete)
    if $out.exit_code != 0 { return false }
    let rows: Lines = ($out.stdout | lines | where {|l| not ($l | is-empty) })
    if ($rows | is-empty) { return true }
    ($rows | all {|l| $l | str starts-with '-' })
}

def main [
    target: TargetFragment
]: nothing -> nothing {
    # the bare-glob law: zero matches kill the script — the empty .worktrees
    # dir is the NORMAL post-cleanup state, guard it
    let candidates: Targets = (try {
        glob $"($WORKTREES)/*" | where {|p| ($p | path basename) =~ $target }
    } catch { [] })
    if ($candidates | is-empty) {
        print $"no worktree matches '($target)' — wt lists them"
        exit 1
    }
    if (($candidates | length) > 1) {
        print $"ambiguous — '($target)' matches:"
        $candidates | each {|c| print $"  ($c)" }
        exit 1
    }
    let path: TargetPath = ($candidates | first)
    let wtOut: ShellRun = (do { ^git -C $path worktree list --porcelain } | complete)
    if $wtOut.exit_code != 0 { print -e $"✗ not a git worktree: ($path)"; exit 1 }
    # More than one linked worktree may exist (parallel sessions): take the
    # block whose path is OUR target, never the first one in git's order.
    let blocks: PorcelainBlocks = (linked-blocks $wtOut.stdout)
    let mine: PorcelainBlocks = ($blocks | where {|b| ($b.path | path expand) == ($path | path expand)})
    if ($mine | is-empty) { print -e $"✗ ($path) is not in its own worktree list"; exit 1 }
    let branch: BranchName = ($mine | first | get branch)
    # the MAIN repo, not the worktree: show-toplevel from inside a worktree
    # answers the worktree itself — the common dir's parent is the real one
    let common: TargetPath = (do { ^git -C $path rev-parse --git-common-dir } | complete | get stdout | str trim)
    let repo: RepoDir = ($common | path dirname)
    let main: BranchName = (main-branch $repo)
    # The main line the audit trusts is the REMOTE one: a squash merge lands
    # there, and the local branch may lag behind it (a live session owns that
    # checkout — wt-done never moves it). A failed fetch falls back to local.
    do { ^git -C $repo fetch --quiet --prune origin } | complete
    let remoteMain: BranchName = $"origin/($main)"
    let remoteThere: Flag = (((do { ^git -C $repo rev-parse --verify --quiet $remoteMain } | complete).exit_code) == 0)
    let line: BranchName = (if $remoteThere { $remoteMain } else { $main })

    print $"== wt-done ($path | path basename) — branch ($branch), repo ($repo | path basename) =="

    # gate 1: the tree must be CLEAN (uncommitted work is the owner's call)
    let dirty: DirtyText = ((do { ^git -C $path status --porcelain } | complete).stdout | str trim)
    if not ($dirty | is-empty) {
        print $"✗ dirty working tree — commit or stash first:"
        $dirty | lines | each {|l| print $"  ($l)" }
        exit 1
    }
    # gate 2: the branch must be MERGED into the repo's main line
    # (the `+` prefix marks a branch checked out in a worktree — strip it
    # together with the `*` current-branch marker, or the gate refuses a
    # merged branch forever)
    let merged: MergedBranches = ((do { ^git -C $repo branch --merged $line } | complete).stdout | ansi strip | lines
        | each {|l| strip-branch-markers $l }
        | where {|l| $l | is-not-empty })
    let byAncestry: Flag = ($branch in $merged)
    let bySquash: Flag = (if $byAncestry { true } else { squash-merged $repo $line $branch })
    if not $bySquash {
        print $"✗ ($branch) is not merged into ($main) — merge it first; wt-done refuses forever"
        exit 1
    }

    let rm: ShellRun = (do { ^git -C $repo worktree remove $path } | complete)
    if $rm.exit_code != 0 {
        print -e $"✗ worktree remove failed: ($rm.stderr | str trim)"
        exit 1
    }
    let bd: ShellRun = (do { ^git -C $repo branch -d $branch } | complete)
    if $bd.exit_code != 0 {
        print -e $"⚠ branch -d ($branch) failed: ($bd.stderr | str trim)"
        exit 1
    }
    print $"✓ worktree removed, branch ($branch) deleted — done is done"
}
