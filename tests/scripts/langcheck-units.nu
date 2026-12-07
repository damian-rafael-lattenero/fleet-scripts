# langcheck-units.nu — the gate's pure core: the skip segments, the file
# extension, the /private twin normalization, the allowlist boundary and the
# rg glob list. The walk, the findings and the exit code stay in langcheck's
# e2e test; nothing here reads a file or runs rg.
# covers: /Users/lattenero/Scripts/scripts/langcheck.nu
# kind: unit
use std/assert

type SelfPath = path
type PathText = string
type SkipSegments = list<string>
type AllowRow = record<prefix: string, reason: string>
type AllowList = list<AllowRow>
type ExtText = string
type GlobArgs = list<string>

const SELF: SelfPath = (path self)

# langcheck keeps its helpers private; the do block scopes the sourced module
# so its main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'langcheck.nu')

    # 1. the skip segments carry their slashes: /build/ skips, /builder/ does not.
    let skip: SkipSegments = ['/build/' '/node_modules/' '/.worktrees/']
    assert (skipped? '/r/build/a.kt' $skip)
    assert (not (skipped? '/r/builder/a.kt' $skip)) 'the segment is delimited, not a text prefix'
    assert (skipped? '/r/.worktrees/agent/x/a.md' $skip)
    assert (not (skipped? '/r/src/a.kt' $skip))

    # 2. the extension is the last suffix, lowercased.
    assert equal (ext-of '/r/README.MD') 'md'
    assert equal (ext-of '/r/a.tar.kt') 'kt'

    # 3. the /private twin normalizes so the allowlist compares ONE form.
    assert equal (plain '/private/var/folders/x.md') '/var/folders/x.md'
    assert equal (plain '/private/tmp/x.nu') '/tmp/x.nu'
    assert equal (plain '/private/etc/hosts') '/etc/hosts'
    assert equal (plain '/Users/u/x') '/Users/u/x'

    # 4. the allowlist boundary: the prefix is a path, not a string prefix; a
    # /private/var path still matches a /var prefix.
    let allow: AllowList = [{prefix: '/Users/u/keep', reason: 'fixture'}]
    assert (allowed? '/Users/u/keep' $allow) 'the prefix itself is allowed'
    assert (allowed? '/Users/u/keep/a.md' $allow) 'a child is allowed'
    assert (not (allowed? '/Users/u/keeper/a.md' $allow)) 'a sibling sharing the text is not'
    assert (not (allowed? '/Users/u/other.md' $allow))
    let tmpAllow: AllowList = [{prefix: '/var/folders/keep', reason: 'fixture'}]
    assert (allowed? '/private/var/folders/keep/a.md' $tmpAllow) 'the /private twin reads as the allowlist form'

    # 5. the rg globs: one per extension, every one a --glob=*.ext.
    let globs: GlobArgs = (glob-args)
    assert equal ($globs | length) 26 'one glob per extension in EXTS'
    assert equal ($globs | first) '--glob=*.md'
    assert equal ($globs | last) '--glob=*.nix'
    assert equal ($globs | all {|g| $g =~ '^--glob=\*\.' }) true
}

print 'scripts/langcheck ok — skip segments, extension, twin, allowlist boundary, globs'
