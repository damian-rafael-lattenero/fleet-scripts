# canon-survey-units.nu — the survey's pure core: the `rg -n` row parser
# (`path:line:content` → one hit per package directory) and the per-package
# sum, over literal fixtures. No rg process, no repository, no clock.
# covers: /Users/lattenero/Scripts/scripts/canon-survey.nu
# kind: unit
use std/assert
use ../../scripts/canon-survey.nu [scan-rows hits-of]

type OutputText = string
type PackageNames = list<string>
type HitCounts = list<int>
type HitsRow = record<package: string, hits: int>
type HitsRows = list<HitsRow>

# 1. the parser: one row per package, the dirname of the file, sorted. The
# content keeps its own colons (`http://x:8080`), so a three-column split
# must not eat the path; a nested package is its own row.
let output: OutputText = ([
    'src/main/kotlin/A.kt:3:var hits = 1'
    'src/main/kotlin/nested/B.kt:7:var url = "http://x:8080"'
    'src/test/kotlin/C.kt:1:val forced = listOf(1)!!'
] | str join (char nl))
let rows: HitsRows = (scan-rows $output)
let packages: PackageNames = ($rows | get package)
let counts: HitCounts = ($rows | get hits)
assert equal $packages ['src/main/kotlin' 'src/main/kotlin/nested' 'src/test/kotlin'] 'one row per package directory, sorted by package'
assert equal $counts [1 1 1] 'a colons-in-content row still counts once'
assert equal (scan-rows '') [] 'an empty run parses to no rows'

# 2. the grouping: two files of one package collapse into one row with hits=2,
# and the input order never decides the output order.
let grouped: OutputText = ([
    'z-pkg/C.kt:9:!!'
    'pkg/A.kt:1:var a = 1'
    'pkg/B.kt:2:var b = 2'
] | str join (char nl))
let groupedRows: HitsRows = (scan-rows $grouped)
assert equal ($groupedRows | get package) ['pkg' 'z-pkg'] 'sorted, not in input order'
assert equal ($groupedRows | get hits) [2 1] 'hits is the row count of the package'

# 3. the sum: the per-package lookup answers its hits and 0 when the scan
# found nothing there — never an error, never a null leaking into the survey.
assert equal (hits-of $groupedRows 'pkg') 2
assert equal (hits-of $groupedRows 'z-pkg') 1
assert equal (hits-of $groupedRows 'absent') 0
assert equal (hits-of [] 'pkg') 0

print 'scripts/canon-survey ok — parser, grouping, per-package sum'
