# test-laws.nu — the test-coverage law's pure core.
#
# Denotation: for one production script and the tests that claim it, this
# module denotes «which test kinds are present». A test declares its kind with
# `# kind: unit` or `# kind: e2e`; an executable file (one with `def main`)
# needs both, a pure module needs unit coverage. A test never covers itself.

export type FilePath = string
export type SourceText = string
export type KindName = string
export type KindFlags = record<unit: bool, e2e: bool>
export type TestDecl = record<path: FilePath, unit: bool, e2e: bool>
export type CoverageGap = record<path: FilePath, missing: KindName, tests: list<FilePath>>
export type CoverageCheck = record<path: FilePath, missing: KindName, tests: list<FilePath>, clean: bool>
export type MissingList = list<KindName>

export def kind-flags [source: SourceText]: nothing -> KindFlags {
    let lines: list<string> = ($source | lines | each {|l| $l | str trim})
    {
        unit: ($lines | any {|l| $l == '# kind: unit'})
        e2e: ($lines | any {|l| $l == '# kind: e2e'})
    }
}

export def has-main [source: SourceText]: nothing -> bool {
    ($source =~ '(?m)^\s*(export\s+)?def\s+main\b')
}

export def need-e2e [source: SourceText]: nothing -> bool {
    has-main $source
}

# The kinds missing from a claimed-test set. A script with no tests is missing
# both; a pure module only needs unit.
export def missing-kinds [needE2e: bool, tests: list<TestDecl>]: nothing -> MissingList {
    let unit: bool = ($tests | any {|t| $t.unit})
    let e2e: bool = ($tests | any {|t| $t.e2e})
    let missing: MissingList = (if $unit { [] } else { ['unit'] })
    if $needE2e and (not $e2e) {
        $missing | append ['e2e']
    } else {
        $missing
    }
}

export def check-row [path: FilePath, needE2e: bool, tests: list<TestDecl>]: nothing -> CoverageCheck {
    let missing: MissingList = (missing-kinds $needE2e $tests)
    {
        path: $path
        missing: ($missing | str join '+')
        tests: ($tests | get path)
        clean: ($missing | is-empty)
    }
}

export def gaps [rows: list<CoverageCheck>]: nothing -> list<CoverageGap> {
    $rows
    | where {|r| not $r.clean}
    | each {|r| {path: $r.path, missing: $r.missing, tests: $r.tests}}
}

export def kind-label [flags: KindFlags]: nothing -> KindName {
    if $flags.unit and $flags.e2e { return 'unit+e2e' }
    if $flags.unit { return 'unit' }
    if $flags.e2e { return 'e2e' }
    'none'
}
