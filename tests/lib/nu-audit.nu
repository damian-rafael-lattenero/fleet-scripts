# nu-audit.nu — the pure inventory core: classification order, scope law,
# path dedupe and summary arithmetic. No filesystem here.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/nu-audit.nu *

export type NuFiles = list<NuFile>
export type SummaryRows = list<SummaryRow>

# 1. kind-of: the FIRST matching rule wins, so an archive inside a repo is an
# archive, not source; a test keeps its test kind; installed hooks are not
# canonical source.
assert equal (kind-of '/Users/lattenero/Scripts/scripts/trace.nu') 'source'
assert equal (kind-of '/Users/lattenero/Scripts/tests/scripts/trace.nu') 'test'
assert equal (kind-of '/Users/lattenero/Scripts/nushell-fp/examples/x.nu') 'example'
assert equal (kind-of '/Users/lattenero/Projects/zcode-bot-kotlin/scripts/deploy.nu') 'source'
assert equal (kind-of '/Users/lattenero/Projects/.worktrees/repo-x/tests/a.nu') 'worktree'
assert equal (kind-of '/Users/lattenero/Projects/ZCode/node_modules/pkg/a.nu') 'vendor'
assert equal (kind-of '/Users/lattenero/Projects/nushell-kb/official/a.nu') 'vendor'
assert equal (kind-of '/Users/lattenero/Projects/kap/build/a.nu') 'generated'
assert equal (kind-of '/Users/lattenero/Projects/.nu-orphans-archive/a.nu') 'archive'
assert equal (kind-of '/Users/lattenero/.zcode/hooks/nu-law.nu') 'installed'
assert equal (kind-of '/Users/lattenero/.zcode/workspace/sess/tmp.nu') 'ephemeral'
assert equal (kind-of '/Users/lattenero/Library/Application Support/nushell/config.nu') 'config'

# 2. scope-of: only owner source/test/example/config are canonical; ignored
# files and every inventory kind are not; a stray is unclassified, not source.
assert equal (scope-of 'source' 'tracked') 'canonical'
assert equal (scope-of 'test' 'tree') 'canonical'
assert equal (scope-of 'config' 'tree') 'canonical'
assert equal (scope-of 'source' 'ignored') 'inventory'
assert equal (scope-of 'worktree' 'tracked') 'inventory'
assert equal (scope-of 'ephemeral' 'tree') 'inventory'
assert equal (scope-of 'source' 'stray') 'unclassified'
assert equal (scope-of 'installed' 'tree') 'inventory'

# 3. dedupe keeps one row per path, regardless of discovery order.
let rows: NuFiles = [
    {path: '/a.nu', repo: 'r', kind: 'source', tracked: 'tracked', lines: 10, scope: 'canonical'}
    {path: '/b.nu', repo: 'r', kind: 'test', tracked: 'tracked', lines: 5, scope: 'canonical'}
    {path: '/a.nu', repo: 'r', kind: 'source', tracked: 'tree', lines: 10, scope: 'canonical'}
]
let unique: NuFiles = (dedupe $rows)
assert equal ($unique | length) 2
assert equal (($unique | where {|f| $f.path == '/a.nu'} | length)) 1

# 4. summary-rows groups by scope+kind and sums files and lines.
let summary: SummaryRows = (summary-rows $unique)
let canonicalSource: SummaryRow = ($summary | where {|r| $r.scope == 'canonical' and $r.kind == 'source'} | first)
assert equal $canonicalSource.files 1
assert equal $canonicalSource.lines 10
let canonicalTest: SummaryRow = ($summary | where {|r| $r.kind == 'test'} | first)
assert equal $canonicalTest.lines 5

# 5. counts and editability: unclassified is never editable.
assert equal (scope-count $unique 'canonical') 2
assert equal (total-lines $unique 'canonical') 15
assert equal (scope-count $unique 'inventory') 0
assert equal ((editable $unique) | length) 2

let stray: NuFiles = [
    {path: '/x/y.nu', repo: 'stray', kind: 'source', tracked: 'stray', lines: 1, scope: 'unclassified'}
]
assert equal ((editable $stray) | length) 0
assert equal (scope-count $stray 'unclassified') 1

print 'lib/nu-audit ok — classification, scope, dedupe, summary and editability hold'
