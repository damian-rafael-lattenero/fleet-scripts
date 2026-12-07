#!/usr/bin/env nu
# langcheck.nu — the English gate (owner 2026-11-26).
# lang-ok: detector input (the gate itself carries the Spanish word lists)
# Walk the owned roots and report every file, line or basename that still says
# Spanish. A file whose first three lines carry a `lang-ok:` pragma is skipped,
# and so is any path under a prefix listed in the allowlist, with its reason.
# Worktrees are skipped by default; --include-worktrees scans a branch before
# it is merged (it also enables hidden entries, which is where .worktrees lives).
#
#   nu ~/Scripts/scripts/langcheck.nu ~/Projects ~/Scripts
#   nu ~/Scripts/scripts/langcheck.nu ~/Projects/agent-brain --mode files
#   nu ~/Scripts/scripts/langcheck.nu ~/Projects/.worktrees/repo --include-worktrees
#
# aliases: strict
use ../lib/lang-detect.nu *

export type PathText = string
export type PlainPath = string
export type ExtText = string
export type KindText = string
export type ModeText = string
export type PatternText = string
export type AllowFile = path
export type LimitCount = int
export type Flag = bool
export type Extensions = list<string>
export type SkipSegments = list<string>
export type Roots = list<string>
export type Files = list<string>
export type ExtraFlags = list<string>
export type GlobArgs = list<string>
export type HeadLines = list<string>

type Allow = record<prefix: string, reason: string>
type Finding = record<path: string, line: int, kind: string, text: string>

export type AllowList = list<Allow>
export type Findings = list<Finding>
export type NumberedLine = record<index: int, item: string>
export type NumberedLines = list<NumberedLine>
export type Run = record<exit_code: int, stdout: string, stderr: string>

const EXTS: Extensions = ['md' 'txt' 'kt' 'kts' 'nu' 'hs' 'ts' 'tsx' 'js' 'jsx' 'mjs' 'cjs' 'css' 'scss' 'less' 'py' 'sh' 'sql' 'yaml' 'yml' 'json' 'toml' 'plist' 'cabal' 'tex' 'nix']

const SKIP: SkipSegments = ['/node_modules/' '/build/' '/dist/' '/.gradle/' '/.kotlin/' '/official/' '/third-party/' '/vendor/' '/target/' '/.git/' '/Backups/' '/.worktrees/' '/evals/artifacts/' '/.nu-orphans-archive/' '/archive/']

def skipped? [path: PathText, skip: SkipSegments]: nothing -> Flag {
    $skip | any {|seg| $path | str contains $seg }
}

def ext-of [path: PathText]: nothing -> ExtText {
    $path | path parse | get extension | str lowercase
}

def load-allow [file: AllowFile]: nothing -> AllowList {
    if not ($file | path exists) { return [] }
    open --raw $file
    | lines
    | where {|l| (not ((($l | str trim)) | is-empty)) and (not ((($l | str trim)) | str starts-with '#')) }
    | each {|l|
        let parts: Extensions = ($l | split row "\t")
        {prefix: ($parts | first | str trim), reason: ($parts | get -o 1 | default '' | str trim)}
    }
}

# macOS reports temp paths as /var/... while rg returns the resolved
# /private/var/... twin; the allowlist must compare the same form.
def plain [path: PathText]: nothing -> PlainPath {
    $path
    | str replace --regex '^/private/var/' '/var/'
    | str replace --regex '^/private/tmp/' '/tmp/'
    | str replace --regex '^/private/etc/' '/etc/'
}

def allowed? [path: PathText, allow: AllowList]: nothing -> Flag {
    let p: PlainPath = (plain $path)
    $allow | any {|a|
        let q: PlainPath = (plain $a.prefix)
        ($p == $q) or ($p | str starts-with ($q + '/'))
    }
}

def glob-args []: nothing -> GlobArgs {
    $EXTS | each {|e| $'--glob=*.($e)' }
}

def all-files [roots: Roots, skip: SkipSegments, extra: ExtraFlags]: nothing -> Files {
    let globs: GlobArgs = (glob-args)
    $roots | each {|root|
        let run: Run = (^rg --files --no-messages ...$globs ...$extra $root | complete)
        if $run.exit_code == 0 { $run.stdout | lines } else { [] }
    } | flatten | where {|f| (not (skipped? $f $skip)) and ((ext-of $f) in $EXTS) } | sort | uniq
}

def content-candidates [roots: Roots, skip: SkipSegments, extra: ExtraFlags]: nothing -> Files {
    let coarse: PatternText = (coarse-pattern)
    let globs: GlobArgs = (glob-args)
    $roots | each {|root|
        let run: Run = (^rg -l --no-messages -e $coarse ...$globs ...$extra $root | complete)
        if $run.exit_code == 0 { $run.stdout | lines } else { [] }
    } | flatten | where {|f| not (skipped? $f $skip) } | sort | uniq
}

# One file's line findings, extracted so the pragma branch stays flat.
def file-findings [f: PathText]: nothing -> Findings {
    let coarse: PatternText = (coarse-pattern)
    let hits: NumberedLines = (open --raw $f | lines | enumerate | where {|it| ($it.item =~ $coarse) and (spanish-line? $it.item) })
    $hits | each {|it|
        let kind: KindText = (if ($it.item =~ $ACCENT) { 'accent' } else { 'words' })
        {path: $f, line: ($it.index + 1), kind: $kind, text: ($it.item | str trim | str substring 0..110)}
    }
}

def content-findings [files: Files]: nothing -> Findings {
    $files | each {|f|
        let head: HeadLines = (open --raw $f | lines | first 3)
        if (has-pragma? $head) { [] } else { file-findings $f }
    } | flatten
}

# The human report, extracted so main's branch carries no if inside an if.
def render-human [findings: Findings]: nothing -> nothing {
    if not ($findings | is-empty) {
        $findings | each {|h| $"($h.path)\t($h.line)\t($h.kind)\t($h.text)" } | str join (char nl) | print
    }
    print -e $"langcheck: ($findings | length) findings"
}

def main [...roots: string, --mode: ModeText = 'all', --allow: AllowFile, --json, --limit: LimitCount = 1000, --include-worktrees]: nothing -> nothing {
    let home: PathText = $env.HOME
    if not ($mode in ['files' 'names' 'all']) {
        error make {msg: $"unknown --mode ($mode): use files, names or all"}
    }
    # The memories root rides the defaults since 27/11 (owner order: the
    # memory-notes folder sits under the English gate too; its baseline then
    # was 803 flagged lines over 195 files — the translation is its own unit).
    let defaults: Roots = [$'($home)/Projects' $'($home)/Scripts' $'($home)/evals' $'($home)/.zcode/cli/memories']
    let chosen: Roots = (if ($roots | is-empty) { $defaults } else { $roots })
    let effective: Roots = ($chosen | path expand)
    let skip: SkipSegments = (if $include_worktrees { $SKIP | where {|s| $s != '/.worktrees/' } } else { $SKIP })
    let extra: ExtraFlags = (if $include_worktrees { ['--hidden'] } else { [] })
    let allow_file: AllowFile = ($allow | default ($home | path join 'Scripts' 'langcheck-allow.tsv'))
    let allow_list: AllowList = (load-allow $allow_file)

    let files: Files = (if $mode == 'files' { [] } else { all-files $effective $skip $extra })
    let names: Findings = ($files
        | where {|f| (spanish-name? ($f | path basename)) and (not (allowed? $f $allow_list)) }
        | each {|f| {path: $f, line: 0, kind: 'name', text: ($f | path basename)} })
    let content: Findings = (if $mode == 'names' { [] } else { content-findings (content-candidates $effective $skip $extra) })
    let findings: Findings = (($names | append $content)
        | where {|h| not (allowed? $h.path $allow_list) }
        | sort-by path line
        | first $limit)

    if $json {
        print ($findings | to json -r)
    } else {
        render-human $findings
    }
    if ($findings | is-empty) { exit 0 } else { exit 1 }
}
