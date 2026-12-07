# lib/worktree.nu — the pure core shared by wt.nu, wt-done.nu and
# worktree-sweep.nu: the one main-line order (MAIN_CANDIDATES), the pick, the
# porcelain parse, the worktree path and the add-args decision. The scripts
# keep the effects (git calls, fs).
#
# aliases: strict

export type BranchName = string
export type BranchNames = list<BranchName>
export type RepoName = string
export type Slug = string
export type WorktreePath = string
export type ArgWord = string
export type ArgWords = list<ArgWord>
export type StdoutText = string
export type LineText = string
export type Lines = list<LineText>
export type HasFlag = bool
export type ExistingFlag = bool
export type PorcelainBlock = record<path: string, branch: BranchName>
export type PorcelainBlocks = list<PorcelainBlock>
export type BranchRow = record<branch: BranchName, has: HasFlag>
export type BranchRows = list<BranchRow>

# The fleet's main-line order: master, else main, else damian (the fork's main
# line IS damian). ONE list for every caller — wt, wt-done, worktree-sweep —
# because three copies is how wt-done once probed only master/main.
export const MAIN_CANDIDATES: BranchNames = ["master" "main" "damian"]

# The repo's main line: the FIRST candidate that exists, else "" (the
# fleet's order lives in the caller's list — the sweep adds damian).
export def pick-branch-of [candidates: BranchNames, present: BranchNames]: nothing -> BranchName {
    $candidates | where {|c| $c in $present } | get -o 0 | default ""
}

# wt's two-candidate form: master wins, then main, else "".
export def pick-branch [has_master: HasFlag, has_main: HasFlag]: nothing -> BranchName {
    let rows: BranchRows = [
        {branch: "master", has: $has_master}
        {branch: "main", has: $has_main}
    ]
    pick-branch-of ["master" "main"] ($rows | where has | get branch)
}

# The convention: ~/Projects/.worktrees/<repo>-<slug>.
export def worktree-path [repo_name: RepoName, slug: Slug]: nothing -> WorktreePath {
    "/Users/lattenero/Projects/.worktrees" | path join $"($repo_name)-($slug)"
}

# `git worktree add` args: reuse the branch when it already exists, else
# create it on the repo's main line.
export def add-args [path: WorktreePath, ref: BranchName, base: BranchName, existing: ExistingFlag]: nothing -> ArgWords {
    if $existing {
        ["worktree" "add" $path $ref]
    } else {
        ["worktree" "add" "-b" $ref $path $base]
    }
}

# Parse `git worktree list --porcelain` into path/branch blocks (a detached
# HEAD block has no `branch` line and answers "").
export def porcelain-blocks [stdout: StdoutText]: nothing -> PorcelainBlocks {
    let text: StdoutText = ($stdout | str trim)
    if ($text | is-empty) { return [] }
    $text | split row "\n\n" | each {|block|
        let lines: Lines = ($block | lines)
        {
            path: ($lines | where {|l| $l =~ '^worktree ' } | get -o 0 | default "" | str replace 'worktree ' '')
            branch: ($lines | where {|l| $l =~ '^branch ' } | get -o 0 | default "" | str replace 'branch refs/heads/' '')
        }
    }
}

# The linked worktrees only: git lists the main checkout first, skip it.
export def linked-blocks [stdout: StdoutText]: nothing -> PorcelainBlocks {
    porcelain-blocks $stdout | skip 1
}

# `git branch --merged` marks the current branch with `*` and a branch checked
# out in a worktree with `+` — strip both or the merged gate refuses forever.
export def strip-branch-markers [line: LineText]: nothing -> BranchName {
    $line | str trim | str replace -r '^[\*\+\s]+' ''
}
