# census unit: the coverage law's pure core — exemption patterns, the owning
# root (longest prefix wins), name-based claims inside that root, the declared
# `# covers:` globs, and the covered/uncovered split. The full-machine walk is
# tests/census.nu; this file pins the decisions with fixture roots and files.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/census.nu *

type PathText = string
type Paths = list<PathText>
type Flag = bool
type GlobText = string
type Globs = list<GlobText>
type DirPath = path
type FilePath = path
type TestFilePath = path

# ── exempt?: generated, archived and vendored trees are patterns ────────
assert equal (exempt? '/tmp/venv/lib/a.nu') true 'a venv anywhere is exempt'
assert equal (exempt? '/tmp/venvx/a.nu') false 'the pattern carries its slashes'
assert equal (exempt? '/Users/x/archive/old.nu') true 'an archive is exempt'
assert equal (exempt? '/Users/x/.worktrees/repo/a.nu') true 'a worktree is not a production tree'
assert equal (exempt? '/Users/x/nushell-fp/mods/a.nu') true 'the fp subtree has its own gate'
assert equal (exempt? '/Users/x/scripts/a.nu') false 'an ordinary script is covered'
assert equal (exempt? '/Users/x/tests/b.nu') false 'the tests tree is not an exemption'

# ── root-of: the LONGEST root that prefixes the path ─────────────────────
let nested: Paths = ['/a' '/a/b' '/a/b/c']
assert equal (root-of '/a/b/c/scripts/x.nu' $nested) '/a/b/c' 'the deepest root owns a nested file'
assert equal (root-of '/a/b/other/x.nu' $nested) '/a/b' 'a sibling branch falls to its own prefix'
assert equal (root-of '/a/x.nu' $nested) '/a' 'the outer root still owns its files'
assert equal (root-of '/outside/dir/x.nu' $nested) '/outside/dir' 'outside every root the dirname stands in'

# ── name-matches: same basename AND same root ────────────────────────────
let roots: Paths = ['/root' '/other']
let tests: Paths = ['/root/tests/lib/brain.nu' '/other/tests/lib/brain.nu' '/root/tests/lib/unrelated.nu']
let matches: Paths = (name-matches '/root/lib/brain.nu' $tests $roots)
assert equal $matches ['/root/tests/lib/brain.nu'] 'only the same-root name claims the script'
assert equal (name-matches '/root/lib/holon.nu' $tests $roots) [] 'a basename with no test claims nothing'

# ── uncovered: the covered set is subtracted, never the reverse ─────────
let scripts: Paths = ['/root/a.nu' '/root/b.nu' '/root/c.nu']
assert equal (uncovered $scripts ['/root/b.nu']) ['/root/a.nu' '/root/c.nu'] 'only uncovered scripts remain'
assert equal (uncovered $scripts []) $scripts 'no coverage leaves every script uncovered'
assert equal (uncovered $scripts $scripts) [] 'full coverage leaves nothing'

# ── the law on a fixture tree: declared glob + name mirror ──────────────
let tmp: DirPath = (mktemp -d)
let scriptsDir: DirPath = ($tmp | path join 'scripts')
let testsDir: DirPath = ($tmp | path join 'tests')
mkdir $scriptsDir $testsDir
let alpha: FilePath = ($scriptsDir | path join 'alpha.nu')
let beta: FilePath = ($scriptsDir | path join 'beta.nu')
let gamma: FilePath = ($scriptsDir | path join 'gamma.nu')
'print alpha' | save -f $alpha
'print beta' | save -f $beta
'print gamma' | save -f $gamma
let declaredTest: TestFilePath = ($testsDir | path join 'alpha-declared.nu')
let mirroredTest: TestFilePath = ($testsDir | path join 'beta.nu')
([
    ('# covers: ' + ($alpha | path expand))
    '# covers: /nowhere/absent.nu'
    '# an ordinary comment is not a cover'
] | str join (char nl)) | save -f $declaredTest
'print test' | save -f $mirroredTest

let declared: Globs = (declared-covers $declaredTest)
assert equal ($declared | length) 2 'every covers line is read; prose is not'
assert equal $declared.0 ($alpha | path expand) 'the glob keeps its literal text'

let coverageTests: Paths = [($declaredTest | path expand) ($mirroredTest | path expand)]
let fixtureRoots: Paths = [($tmp | path expand)]
let fixtureScripts: Paths = ([$alpha $beta $gamma] | path expand)
let covered: Paths = (covered-set $fixtureScripts $coverageTests $fixtureRoots)
assert equal (($covered | path expand) | sort) (([$alpha $beta] | path expand) | sort) 'the glob and the name mirror both claim'
assert equal ((uncovered $fixtureScripts $covered) | path expand | sort) [($gamma | path expand)] 'the untested script stays named'

rm -rf $tmp
print 'census core ok — exemptions, longest root, name mirror and declared covers hold'
