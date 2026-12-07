#!/usr/bin/env nu
# canon-survey.nu — the Kotlin `var` / `!!` survey (U10, plan-denotational-engine).
# Counts, per package directory, two mechanical signals the Canon cares about:
#   var  — mutable declarations (`\bvar\s+[A-Za-z_<]`)
#   !!   — non-null assertions
# rg respects .gitignore, so build/ and vendor trees stay out. Counts are an
# approximation (string/comment occurrences included) — fine for a trend line:
# the instrument is identical every weekly sample, so the DELTA is honest.
#
# Usage: canon-survey.nu [repo...]  (default: agent-brain + zcode-bot-kotlin)
#
# aliases: strict

export type RepoArg = string
export type PatternArg = string
export type OutputText = string
export type PackageName = string
export type PackageNames = list<PackageName>
export type SplitCols = record<column0: string, column1: string, column2: string>
export type RgRun = record<stdout: string, exit_code: int>
export type Files = list<string>
export type HitIndexes = list<int>
export type HitsCount = int
export type Targets = list<string>
export type HitsRow = record<package: string, hits: int>
export type HitsRows = list<HitsRow>
export type SurveyRow = record<repo: string, package: string, files: int, var: int, bang: int>
export type SurveyRows = list<SurveyRow>

# The rg output parsed: `path:line:content` rows → one hit per package
# directory. PURE: the parser is the half a unit test pins without rg.
export def scan-rows [stdout: OutputText]: nothing -> HitsRows {
    $stdout
    | lines
    | each {|row|
        let parts: SplitCols = ($row | split column --number 3 ':' | into record)
        {package: ($parts.column0 | path dirname)}
    }
    | group-by package
    | items {|pkg, rows| {package: $pkg, hits: ($rows | length)}}
    | sort-by package
}

# One signal over one repo: the rg run is the edge, scan-rows the core.
def scan [
  repo: RepoArg,
  pattern: PatternArg,
]: nothing -> HitsRows {
    let res: RgRun = (do { ^rg -n --glob '*.kt' --no-heading -e $pattern $repo } | complete)
    if ($res.exit_code != 0) and ($res.stdout | is-empty) {
        return []
    }
    scan-rows $res.stdout
}

# Hits of a scan within one package (0 when the scan found nothing there).
export def hits-of [
  rows: HitsRows,
  pkg: PackageName,
]: nothing -> HitsCount {
    let hits: HitIndexes = ($rows | where package == $pkg | get -o hits | default [])
    if ($hits | is-empty) { return 0 }
    $hits | math sum
}

# The survey for one repo: files + both signals, per package directory.
export def survey [
  repo: RepoArg,
]: nothing -> SurveyRows {
    let files: Files = (do { ^rg --files --glob '*.kt' $repo } | complete | get stdout | lines)
    let var: HitsRows = (scan $repo '\bvar\s+[A-Za-z_<]')
    let bang: HitsRows = (scan $repo '!!')
    let packages: PackageNames = ($files
        | each {|f| ($f | path dirname)}
        | uniq
        | sort)
    $packages
    | wrap package
    | each {|r|
        {
            repo: ($repo | path basename),
            package: $r.package,
            files: ($files | where {|f| ($f | path dirname) == $r.package} | length),
            var: (hits-of $var $r.package),
            bang: (hits-of $bang $r.package),
        }
    }
    | sort-by var
}

export def main [...repos: string]: nothing -> SurveyRows {
    let targets: Targets = (if ($repos | is-empty) {
        [/Users/lattenero/Projects/agent-brain /Users/lattenero/Projects/zcode-bot-kotlin]
    } else {
        $repos
    })
    $targets | each {|r| survey $r} | flatten
}
