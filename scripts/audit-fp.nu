#!/Users/lattenero/.local/bin/nu-nightly
# audit-fp.nu — U0 of the FP/concurrency audit: the mechanical inventory of
# the four suspect categories (forbidden reactive/blocking constructs,
# hand-rolled concurrency, impure clock/random/file IO, broad errors) over a
# repo's MAIN sources. This used to be four divergent copies (bot, brain,
# whatsapp, kap) that differed only in the repo constant and the scope globs;
# now it is one script and the differences are ARGUMENTS.
#
# Every hit is a SUSPECT for the U1 semantic review, not a verdict.
#
#   fleet audit-fp <repo> 'modules/*/src/main/**' 'x/src/main/**'
#   fleet audit-fp /Users/lattenero/Projects/kap 'kap-*/src/main/**'
#
# Default scope: modules/*/src/main/** (the house Kotlin layout). Exit is 0
# even with hits — this is an inventory, not a gate.
#
# aliases: strict
use ../lib/audit-fp.nu *

export type RepoDir = path
export type LabelText = string
export type PatternText = string
export type ScopeGlob = string
export type ScopeGlobs = list<ScopeGlob>
export type GlobArgs = list<string>
export type RgRun = record<exit_code: int, stdout: string>
export type Hits = list<Hit>
export type BannerText = string

def scan [repo: RepoDir, label: LabelText, pattern: PatternText, scopes: ScopeGlobs]: nothing -> Hits {
    let args: GlobArgs = ($scopes | each {|s| ['-g' (rg-glob $s)]} | flatten)
    let res: RgRun = (do { ^rg -n --no-heading -e $pattern ($repo | into string) ...$args } | complete)
    if $res.exit_code != 0 { return [] }
    parse-hits $res.stdout $label ($repo | into string)
}

def main [repo?: RepoDir, ...scopes: string]: nothing -> nothing {
    let root: RepoDir = ($repo | default '.' | path expand)
    let globs: ScopeGlobs = (if ($scopes | is-empty) { ['modules/*/src/main/**'] } else { $scopes })
    let all: Hits = ($CATEGORIES | each {|c| scan $root $c.name $c.pattern $globs } | flatten)
    let banner: BannerText = ($root | path basename)

    print $"# Concurrency/FP audit — U0 mechanical inventory for ($banner)"
    print ''
    print $"Scope: ($globs | str join ' · ') \(tests excluded\)."
    print 'Every hit is a SUSPECT for the U1 semantic review, not a verdict.'
    print ''
    for c in $CATEGORIES {
        print (counts-line $all $c.name)
    }
    print ''
    for c in $CATEGORIES {
        for line in (category-report $all $c.name) {
            print $line
        }
        print ''
    }
}
