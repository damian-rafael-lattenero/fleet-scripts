#!/opt/homebrew/bin/nu
# find.nu — deterministic lexical search over the hub's verb catalogue: rank
# the fleet verbs whose name, arguments or description match the given words.
#
#   fleet find deploy bot        top matches with score and description
#   fleet find --json deploy     the ranked rows as JSON (score, why, name, ...)
#
# Exit 0 when something matched, 1 when nothing did, 2 with no words.
# Deterministic: same words -> same order, no model call (lib/fleet.nu match-catalog).
#
# aliases: strict

use ../lib/fleet.nu [match-catalog, clip, MatchRows, ClipText]
use ../lib/catalog.nu [catalog-all]
use ../lib/table-style.nu

export type Term = string
export type QueryText = string
export type Flag = bool
export type FindRow = record<score: int, name: string, kind: string, arguments: string, description: ClipText>
export type FindRows = list<FindRow>

def main [...terms: Term, --json]: nothing -> nothing {
    if ($terms | is-empty) {
        print -e 'usage: fleet find <words...> [--json]'
        exit 2
    }
    let query: QueryText = ($terms | str join ' ')
    let matches: MatchRows = (match-catalog (catalog-all) $query)
    let found: Flag = ($matches | is-not-empty)
    if ($json and (not $found)) {
        print ($matches | to json)
        exit 1
    }
    if $json {
        print ($matches | to json)
        exit 0
    }
    if not $found {
        print $"no fleet verb matches: ($query)"
        exit 1
    }
    let rows: FindRows = ($matches | each {|m|
        {score: $m.score, name: $m.name, kind: $m.kind, arguments: $m.arguments, description: (clip $m.description 90)}
    })
    print ($rows | table)
    print ''
    print 'run: fleet <verb> --help · --json for machines'
}
