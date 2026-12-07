# nu-audit script — the read-only edge over a fixture tree and a fixture git
# repo: JSON rows are flat, tracked/untracked/ignored are distinguished, and
# an ignored source file is inventory-only even though its kind is source.
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type FilePaths = list<string>
type FixtureRoot = string

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'nu-audit.nu')

type Fired = record<exit_code: int, stdout: string, stderr: string>
# boundary: nu-audit --json stdout is untrusted process output; parsed into AuditRows immediately.
type AuditRow = record<path: string, repo: string, kind: string, tracked: string, lines: int, scope: string>
type AuditRows = list<AuditRow>
# boundary: nu-audit --json --findings stdout is untrusted process output; parsed into FindingRows immediately.
type FindingRow = record<path: string, line: int, rule: string, severity: string, text: string, disposition: string>
type FindingRows = list<FindingRow>

def fire [paths: FilePaths]: nothing -> Fired {
    let answer: Fired = (do { ^$nu.current-exe $SCRIPT '--json' '--no-defaults' ...$paths } | complete)
    {exit_code: $answer.exit_code, stdout: $answer.stdout, stderr: $answer.stderr}
}

def fire-findings [paths: FilePaths]: nothing -> Fired {
    let answer: Fired = (do { ^$nu.current-exe $SCRIPT '--json' '--findings' '--no-defaults' ...$paths } | complete)
    {exit_code: $answer.exit_code, stdout: $answer.stdout, stderr: $answer.stderr}
}

def main []: nothing -> nothing {
    let tmp: FixtureRoot = (mktemp -d)
    let repo: FixtureRoot = (mktemp -d)

    mkdir ($tmp | path join 'tests')
    (['let value: any = read' 'mut total = 0'] | str join (char nl)) | save -f ($tmp | path join 'sample.nu')
    'print 2' | save -f ($tmp | path join 'tests' 'sample.nu')

    let treeRun: Fired = (fire [$tmp])
    assert equal $treeRun.exit_code 0 'the tree scan exits 0'
    let treeRows: AuditRows = ($treeRun.stdout | from json)
    assert equal ($treeRows | length) 2 'two fixture files are inventoried'
    let source: AuditRow = ($treeRows | where {|r| ($r.path | str ends-with '/sample.nu') and (not ($r.path | str contains '/tests/'))} | first)
    let testRow: AuditRow = ($treeRows | where {|r| $r.path | str ends-with '/tests/sample.nu'} | first)
    assert equal $source.kind 'source'
    assert equal $source.scope 'canonical'
    assert equal $source.lines 2
    assert equal $testRow.kind 'test'
    assert equal $testRow.scope 'canonical'

    let findingsRun: Fired = (fire-findings [$tmp])
    assert equal $findingsRun.exit_code 0 'the findings scan exits 0'
    let found: FindingRows = ($findingsRun.stdout | from json)
    let rootFindings: FindingRows = ($found | where {|f| ($f.path | str ends-with '/sample.nu') and (not ($f.path | str contains '/tests/'))})
    assert equal (($rootFindings | where {|f| $f.rule == 'weak-any'} | length)) 1 'one any finding'
    assert equal (($rootFindings | where {|f| $f.rule == 'mutation'} | length)) 1 'one mut finding'
    let testFindings: FindingRows = ($found | where {|f| $f.path | str ends-with '/tests/sample.nu'})
    assert equal (($testFindings | where {|f| $f.rule == 'weak-any'} | length)) 0 'the test fixture carries no any'

    ^git -C $repo init -q
    'print tracked' | save -f ($repo | path join 'tracked.nu')
    ^git -C $repo add tracked.nu
    'print untracked' | save -f ($repo | path join 'untracked.nu')
    'ignored.nu' | save -f ($repo | path join '.gitignore')
    'print ignored' | save -f ($repo | path join 'ignored.nu')

    let repoRun: Fired = (fire [$repo])
    assert equal $repoRun.exit_code 0 'the repo scan exits 0'
    let repoRows: AuditRows = ($repoRun.stdout | from json)
    let tracked: AuditRow = ($repoRows | where {|r| $r.path | str ends-with '/tracked.nu'} | first)
    let untracked: AuditRow = ($repoRows | where {|r| $r.path | str ends-with '/untracked.nu'} | first)
    let ignored: AuditRow = ($repoRows | where {|r| $r.path | str ends-with '/ignored.nu'} | first)
    assert equal $tracked.tracked 'tracked'
    assert equal $tracked.scope 'canonical'
    assert equal $untracked.tracked 'untracked'
    assert equal $untracked.scope 'canonical'
    assert equal $ignored.tracked 'ignored'
    assert equal $ignored.scope 'inventory'

    rm -rf $tmp $repo
    print 'scripts/nu-audit ok — flat rows, tree kinds, git states and ignored scope hold'
}
