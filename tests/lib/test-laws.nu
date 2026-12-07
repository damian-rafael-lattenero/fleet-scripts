# test-laws.nu — the pure coverage law: explicit unit/e2e markers, the
# executable edge requirement, and no self-coverage.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/test-laws.nu *

export type TestDecls = list<TestDecl>

# 1. kind flags are explicit lines, not substrings in prose.
let both: KindFlags = (kind-flags "# kind: unit\n# kind: e2e\nprint 1")
assert $both.unit
assert $both.e2e
let none: KindFlags = (kind-flags '# kind: unit is mentioned in prose only')
assert (not $none.unit) 'a prose mention is not a declaration'
assert equal (kind-label $both) 'unit+e2e'

# 2. only a file with a main needs e2e.
assert (need-e2e 'def main []: nothing -> nothing { }')
assert (not (need-e2e 'def add [x: int]: nothing -> int { $x }'))

# 3. missing kinds: no tests, unit-only on an executable, complete coverage.
let unitOnly: TestDecls = [{path: '/t/a.nu', unit: true, e2e: false}]
let bothKinds: TestDecls = [{path: '/t/a.nu', unit: true, e2e: true}]
assert equal (missing-kinds true []) ['unit' 'e2e']
assert equal (missing-kinds false []) ['unit']
assert equal (missing-kinds true $unitOnly) ['e2e']
assert equal (missing-kinds true $bothKinds) []
assert equal (missing-kinds false $unitOnly) []

# 4. check rows and gap projection.
let cleanRow: CoverageCheck = (check-row '/x/pure.nu' false [{path: '/x/pure.nu', unit: true, e2e: false}])
assert $cleanRow.clean
let badRow: CoverageCheck = (check-row '/x/app.nu' true $unitOnly)
assert (not $badRow.clean)
assert equal (gaps [$cleanRow $badRow] | length) 1
assert equal ((gaps [$cleanRow $badRow] | first).missing) 'e2e'

print 'lib/test-laws ok — markers, executable edge, missing kinds and gaps hold'
