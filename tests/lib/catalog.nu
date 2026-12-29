# catalog.nu unit — the catalogue edge: a Commands table joined with each
# script's own header paragraph and signature produces the exact rows
# `fleet list --json` serves, sorted by name; the real hub catalogue is
# non-empty and every verb documents itself.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/fleet.nu [verbs, verb-table, Commands, CatalogRow, CatalogRows]
use ../../lib/catalog.nu [catalog-rows, catalog-all]
use ../../lib/log.nu [log-step]

type DirPath = path
type ScriptPath = path
type ScriptPaths = list<ScriptPath>

let tmp: DirPath = ($"($env.TMPDIR? | default /tmp)/catalog-(random uuid)")
mkdir $tmp
let alpha: ScriptPath = ($tmp | path join 'alpha.nu')
let zulu: ScriptPath = ($tmp | path join 'zulu.nu')
log-step 'catalog test: writing alpha fixture'
('# alpha.nu — first demo verb' + (char nl) + 'def main [x: string]: nothing -> nothing { print $x }') | save -f $alpha
log-step 'catalog test: writing zulu fixture'
('# zulu.nu — the last demo verb' + (char nl) + 'def main []: nothing -> nothing { print 1 }') | save -f $zulu

let cmds: Commands = (verb-table [] (verbs [$alpha $zulu]))
let rows: CatalogRows = (catalog-rows $cmds)
assert equal ($rows | length) 2 'two fixture scripts yield two rows'
assert equal ($rows | get name) ['alpha' 'zulu'] 'rows are sorted by name'
let first: CatalogRow = ($rows | get 0)
assert equal $first.kind 'script' 'kind comes from the command row'
assert equal $first.script $alpha 'the script path is carried verbatim'
assert equal $first.arguments '"x" <string>' 'arguments come from the real signature'
assert equal $first.description 'first demo verb' 'the header paragraph is the description'
assert equal ($rows | get 1.arguments) '-' 'a main with no params renders as the dash cell'
assert equal ($rows | get 1.description) 'the last demo verb' 'the second header paragraph is read'

log-step 'catalog test: removing fixtures'
rm -rf $tmp

# the real hub: non-empty, sorted, unique, self-documented, find present
let all: CatalogRows = (catalog-all)
assert (($all | length) >= 48) 'the hub exposes its verbs'
assert equal ($all | get name) ($all | get name | sort) 'the catalogue is sorted by name'
assert equal (($all | get name | uniq | length)) ($all | length) 'one row per verb'
assert ('find' in ($all | get name)) 'the find verb is in the catalogue'
assert ('newscript' in ($all | get name)) 'newscript is in the catalogue'
for row in $all {
    assert (($row.description | is-not-empty) and ($row.description != '-')) $"($row.name): a header paragraph describes the verb"
}

print 'lib/catalog ok — rows extraction, sorting and the real hub hold'
