#!/opt/homebrew/bin/nu
# nu-audit.nu — the modernization audit's READ-ONLY inventory edge.
#
# It discovers every .nu path two ways and reconciles them:
#   · git index (tracked, untracked, ignored) for every repository under the
#     approved roots;
#   · bounded filesystem walks of the non-git owner roots plus a Spotlight
#     cross-check for paths outside every known root.
#
# It never edits, moves or deletes; it prints rows and a coverage summary.
# Canonical source is the only editable universe. Worktrees, installed
# symlinks, vendored copies, generated trees, caches, archives and backups are
# inventory-only. A path nobody classified is 'unclassified', not source.
#
# usage:
#   fleet nu-audit                 # summary by scope and kind
#   fleet nu-audit --json          # flat rows: path, repo, kind, tracked, lines, scope
#   fleet nu-audit --no-defaults <repo-or-dir>...
#
# Denotation: the audit denotes «where every Nushell file stands», never what
# to change. Findings come from the separate law engine.

use ../lib/nu-audit.nu *
use ../lib/nu-code-laws.nu *

type GitAnswer = record<exit_code: int, stdout: string, stderr: string>
type FileRows = list<NuFile>
type Errors = list<string>
type Scan = record<files: FileRows, errors: Errors>
type Paths = list<string>
type FindAnswer = record<exit_code: int, stdout: string, stderr: string>
type GitLines = record<lines: Paths, error: string>
type GitBatches = list<GitLines>
type FindingRows = list<NuFinding>
type SummaryLines = list<string>
type RuleCount = record<rule: string, disposition: string, findings: int>
type FileFindingCount = record<path: string, findings: int>

const HOME: string = '/Users/lattenero'
const REPO_SEARCH_ROOTS: Paths = [
    '/Users/lattenero/Projects'
    '/Users/lattenero/Scripts'
    '/Users/lattenero/.agents'
]
const TREE_ROOTS: Paths = [
    '/Users/lattenero/.zcode'
    '/Users/lattenero/.agents'
    '/Users/lattenero/Library/Application Support/nushell'
    '/Users/lattenero/Backups'
    '/Users/lattenero/Projects/.worktrees'
    '/Users/lattenero/.config'
]

def empty-scan []: nothing -> Scan {
    {files: [], errors: []}
}

def merge-scan [left: Scan, right: Scan]: nothing -> Scan {
    {files: ($left.files ++ $right.files), errors: ($left.errors ++ $right.errors)}
}

def read-lines [path: NuPath]: nothing -> LineTotal {
    try {
        open --raw $path | lines | length
    } catch {
        0
    }
}

def file-row [path: NuPath, repo: RepoLabel, tracked: TrackedState]: nothing -> NuFile {
    let kind: FileKind = (kind-of $path)
    {
        path: $path
        repo: $repo
        kind: $kind
        tracked: $tracked
        lines: (read-lines $path)
        scope: (scope-of $kind $tracked)
    }
}

def git-lines [repo: string, mode: string]: nothing -> GitLines {
    let args: Paths = (match $mode {
        'tracked' => ['--']
        'untracked' => ['--others' '--exclude-standard']
        'ignored' => ['--others' '--ignored' '--exclude-standard']
        _ => ['--']
    })
    let answer: GitAnswer = (do { ^git -C $repo ls-files ...$args -- '*.nu' } | complete)
    if $answer.exit_code != 0 {
        return {lines: [], error: $"git ls-files failed in ($repo): ($answer.stdout | str trim)"}
    }
    {lines: ($answer.stdout | lines | where {|l| not ($l | is-empty)} | each {|l| $repo | path join $l}), error: ''}
}

def repo-scan [repo: string]: nothing -> Scan {
    let label: RepoLabel = (label-of $repo)
    let modes: Paths = ['tracked' 'untracked' 'ignored']
    let batches: GitBatches = ($modes | each {|mode| git-lines $repo $mode})
    let errors: Errors = ($batches | get error | where {|e| not ($e | is-empty)})
    let rows: FileRows = ($modes | each {|mode|
        let batch: GitLines = (git-lines $repo $mode)
        $batch.lines | each {|p| file-row $p $label $mode}
    } | flatten)
    {files: $rows, errors: $errors}
}

def find-files-args [root: string]: nothing -> Paths {
    [
        '-P' '-x' $root
        '-name' '.git' '-prune' '-o'
        '-name' 'node_modules' '-prune' '-o'
        '-name' 'build' '-prune' '-o'
        '-name' 'target' '-prune' '-o'
        '-name' 'dist' '-prune' '-o'
        '-name' '__pycache__' '-prune' '-o'
        '-name' '.venv' '-prune' '-o'
        '-name' 'venv' '-prune' '-o'
        '(' '-type' 'f' '-o' '-type' 'l' ')' '-name' '*.nu' '-print'
    ]
}

def find-path [root: string]: nothing -> FindAnswer {
    ^find ...(find-files-args $root) | complete
}

def tree-scan [root: string, repo: RepoLabel, mode: string]: nothing -> Scan {
    let answer: FindAnswer = (find-path $root)
    let errors: Errors = (if ($answer.stderr | str trim | is-empty) { [] } else {[$"find partial under ($root): ($answer.stderr | str trim)"]})
    let paths: Paths = ($answer.stdout | lines | where {|l| not ($l | is-empty)})
    {files: ($paths | each {|p| file-row $p $repo $mode}), errors: $errors}
}

def repo-find-args [root: string]: nothing -> Paths {
    [
        '-P' '-x' $root
        '-name' '.worktrees' '-prune' '-o'
        '-name' 'node_modules' '-prune' '-o'
        '-name' 'build' '-prune' '-o'
        '-name' '.git' '-prune' '-print'
    ]
}

def discover-repos []: nothing -> Paths {
    $REPO_SEARCH_ROOTS
    | each {|root|
        let answer: FindAnswer = (do { ^find ...(repo-find-args $root) } | complete)
        $answer.stdout | lines | where {|l| not ($l | is-empty)} | each {|g| $g | path dirname}
    }
    | flatten
    | sort
    | uniq
}

def is-repo [path: string]: nothing -> bool {
    (($path | path join '.git') | path exists)
}

def label-of [path: string]: nothing -> string {
    try {
        $path | path relative-to $HOME
    } catch {
        $path | path basename
    }
}

def explicit-scan [path: string]: nothing -> Scan {
    if (is-repo $path) { return (repo-scan $path) }
    tree-scan $path (label-of $path) 'tree'
}

def stray-scan [known: Paths]: nothing -> Scan {
    let answer: GitAnswer = (do { ^mdfind 'kMDItemFSName == "*.nu"c' } | complete)
    if $answer.exit_code != 0 {
        return {files: [], errors: ["Spotlight cross-check unavailable (mdfind failed)"]}
    }
    let paths: Paths = ($answer.stdout
    | lines
    | where {|l| not ($l | is-empty)}
    | where {|l| $l | str starts-with '/Users/lattenero/'}
    | where {|l| ($l | path type) == 'file'}
    | where {|l| not ($l in $known)})
    {files: ($paths | each {|p| file-row $p 'stray' 'stray'}), errors: []}
}

def default-scan []: nothing -> Scan {
    let repos: Paths = (discover-repos)
    let repo_scans: list<Scan> = ($repos | each {|r| repo-scan $r})
    let tree_scans: list<Scan> = ($TREE_ROOTS | each {|r| tree-scan $r ($r | path relative-to $HOME) 'tree'})
    ($repo_scans ++ $tree_scans) | reduce --fold (empty-scan) {|scan, acc| merge-scan $acc $scan}
}

def file-findings [row: NuFile]: nothing -> FindingRows {
    if $row.scope != 'canonical' { return [] }
    let source: SourceText = (try { open --raw $row.path } catch { '' })
    findings-of $row.path $source
}

def scan-findings [files: FileRows]: nothing -> FindingRows {
    $files | each {|row| file-findings $row} | flatten
}

def render-findings [hits: FindingRows, json: bool]: nothing -> nothing {
    if $json {
        print ($hits | to json)
        return
    }
    let byRule: list<RuleCount> = ($RULES
    | each {|rule| {rule: $rule.id, disposition: $rule.disposition, findings: (count-by $hits $rule.id)}}
    | where {|r| $r.findings > 0}
    | sort-by findings -r)
    let byFile: list<FileFindingCount> = ($hits
    | group-by path
    | transpose path rows
    | each {|g| {path: $g.path, findings: ($g.rows | length)}}
    | sort-by findings -r
    | first 25)
    print 'Nushell findings — raw candidates, read-only'
    print ''
    print $"findings: ($hits | length) across ($hits | get path | uniq | length) files"
    print ''
    print ($byRule | each {|r| $"($r.rule) · ($r.disposition): ($r.findings)"} | str join (char nl))
    print ''
    print 'top files:'
    print ($byFile | each {|r| $"($r.findings) · ($r.path)"} | str join (char nl))
}

def print-partial [errors: Errors]: nothing -> nothing {
    if ($errors | is-empty) { return }
    print ''
    print 'Coverage is PARTIAL:'
    for message in $errors { print $"- ($message)" }
}

def main [--json, --findings, --no-defaults, --no-stray, ...paths: string]: nothing -> nothing {
    let base: Scan = (if $no_defaults {
        empty-scan
    } else {
        default-scan
    })
    let explicit: Scan = (if ($paths | is-empty) {
        empty-scan
    } else {
        $paths | each {|p| explicit-scan ($p | path expand)} | reduce --fold (empty-scan) {|scan, acc| merge-scan $acc $scan}
    })
    let merged: Scan = (merge-scan $base $explicit)
    let known: Paths = ($merged.files | get path)
    let stray: Scan = (if $no_stray or $no_defaults {
        empty-scan
    } else {
        stray-scan $known
    })
    let all: FileRows = (dedupe ($merged.files ++ $stray.files))
    let errors: Errors = (($merged.errors ++ $stray.errors) | uniq)

    if $findings {
        let hits: FindingRows = (scan-findings (editable $all))
        render-findings $hits $json
        return
    }

    if $json {
        print ($all | to json)
    } else {
        print 'Nushell inventory — read-only'
        print ''
        print (summary-rows $all | each {|row| $"($row.scope) · ($row.kind): ($row.files) files, ($row.lines) lines"} | str join (char nl))
        print ''
        print $"canonical files: (scope-count $all 'canonical') · lines: (total-lines $all 'canonical')"
        print $"inventory-only files: (scope-count $all 'inventory') · unclassified: (scope-count $all 'unclassified')"
        print-partial $errors
    }
}
