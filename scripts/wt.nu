#!/opt/homebrew/bin/nu
# wt.nu — the isolation law at typing speed: one word creates the worktree.
#
#   wt                      lists every worktree across the fleet repos
#   wt <slug>               creates ~/Projects/.worktrees/<repo>-<slug> on
#                           branch agent/<slug>, based on the repo's main
#                           line (master, else main, else damian — the fleet's
#                           one order in lib/worktree.nu)
#   wt <slug> --repo name   targets a repo you are NOT inside (else the git
#                           repo of the current directory)
#
# The convention is the isolation law's own (agent-worktrees-isolation):
# .worktrees/ holds every checkout, agent/<slug> names every branch, and
# `wt-done <slug>` is the audit-then-clean mirror (merged + clean or it
# refuses). Read-only when listing; the only mutation is the worktree add.
#
# aliases: strict

use ../lib/worktree.nu *

export type RepoDir = string
export type RepoName = string
export type RepoArg = string
export type SlugArg = string
export type BranchName = string
export type BranchNames = list<BranchName>
export type BranchRef = string
export type WorktreePath = string
export type LineText = string
export type Repos = list<string>
export type Lines = list<string>
export type AddArgs = list<string>
export type Flag = bool
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

# Every direct ~/Projects/* git repo (the day.nu enumeration law) plus the
# ~/Scripts hub itself.
def fleet-repos []: nothing -> Repos {
    ls /Users/lattenero/Projects
    | where type == dir
    | get name
    | where {|d| ($d + "/.git") | path exists }
    | append "/Users/lattenero/Scripts"
}

# The repo's main line from the fleet's one order (lib MAIN_CANDIDATES).
def main-branch [repo: RepoDir]: nothing -> BranchName {
    let present: BranchNames = ($MAIN_CANDIDATES | where {|b|
        ((do { ^git -C $repo rev-parse --verify $b } | complete).exit_code == 0)
    })
    pick-branch-of $MAIN_CANDIDATES $present
}

# The repo of the current directory, or the honest refusal.
def cwd-repo []: nothing -> RepoDir {
    let top: ShellRun = (do { ^git rev-parse --show-toplevel } | complete)
    if $top.exit_code != 0 {
        print -e "✗ not inside a git repo — pass --repo <name>"
        exit 1
    }
    ($top.stdout | str trim)
}

# A repo named by --repo: ~/Projects/<name>, else the ~/Scripts hub.
def named-repo [repo: RepoArg]: nothing -> RepoDir {
    let by_projects: RepoDir = ("/Users/lattenero/Projects" | path join $repo)
    let dir: RepoDir = (if ($by_projects | path exists) { $by_projects } else { "/Users/lattenero/Scripts" })
    if not ($dir | path exists) { print -e $"✗ no such repo: ($by_projects)"; exit 1 }
    $dir
}

def list-all []: nothing -> nothing {
    for repo in (fleet-repos) {
        let out: ShellRun = (do { ^git -C $repo worktree list --porcelain } | complete)
        if $out.exit_code != 0 { continue }
        let rows: Lines = (linked-blocks $out.stdout
            | each {|b| $"  ($b.branch) ← ($b.path)" })
        if not ($rows | is-empty) {
            print $"($repo | path basename):"
            $rows | each {|r| print $r }
        }
    }
}

def create [slug: SlugArg, repo_dir: RepoDir]: nothing -> nothing {
    let name: RepoName = ($repo_dir | path basename)
    let path: WorktreePath = (worktree-path $name $slug)
    if ($path | path exists) {
        print $"worktree already exists: ($path) — cd there and work"
        return
    }
    let base: BranchName = (main-branch $repo_dir)
    if ($base | is-empty) { print $"✗ ($repo_dir) has no master/main/damian to base on"; exit 1 }
    let ref: BranchRef = $"agent/($slug)"
    let existing: Flag = ((do { ^git -C $repo_dir rev-parse --verify $ref } | complete).exit_code == 0)
    let args: AddArgs = (add-args $path $ref $base $existing)
    let out: ShellRun = (do { ^git -C $repo_dir ...$args } | complete)
    if $out.exit_code != 0 {
        print -e $"✗ worktree add failed: ($out.stderr | str trim | str substring 0..200)"
        exit 1
    }
    print $"✓ ($path) on agent/($slug) (base ($base)) — cd there and work"
}

def main [
    slug?: SlugArg     # create the worktree for this slug
    --repo: RepoArg    # repo NAME under ~/Projects (default: cwd's repo)
]: nothing -> nothing {
    if ($slug | default "" | is-empty) {
        list-all
        return
    }
    let repo_dir: RepoDir = (if ($repo | default "" | is-empty) {
        cwd-repo
    } else {
        # the hub lives at ~/Scripts, the rest at ~/Projects/<name>
        named-repo $repo
    })
    create $slug $repo_dir
}
