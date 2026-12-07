# agents-check.nu — the edge end to end on a fixture built for the run: a
# clean instruction file exits 0 and prints its counts; a broken hook, a
# broken verb, a missing path and an unserved tool each show by name with
# exit 1; --json answers one value with the verdicts and the size. Nothing
# touches the real AGENTS.md or the real lookups.
# covers: /Users/lattenero/Scripts/scripts/agents-check.nu
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type CitationText = string
type FilePath = path
type HooksPath = path
type ProjectsPath = path
type HubPath = path
type FixtureRoot = path
type Flag = bool
type Args = list<string>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'agents-check.nu')

# A clean file: one citation per family, all present in the fixture.
const CLEAN: CitationText = "# Law\n\n- a hook `good.nu`, a path `kb/notes/a.md`, a verb `fleet real`, an explicit verb `fleet list`, a tool `mcp__serper__scrape`\n"

# The same file with every citation broken.
const BROKEN: CitationText = "# Law\n\n- `ghost.nu`, `fleet gone`, `fleet lost`, `mcp__serper__nope`, `kb/notes/missing.md`\n"

# What a run answers.
type Run = record<exit_code: int, stdout: string, stderr: string>

type BrokenRef = record<ref: string>
type BrokenRefs = list<BrokenRef>
type Stats = record<bullets: int>
# boundary: agents-check --json stdout is untrusted process output; parsed into Report immediately.
type Report = record<broken: BrokenRefs, checked: int, stats: Stats>

# Fire the script over a file, with or without the JSON switch.
def fire [file: FilePath, hooks: HooksPath, projects: ProjectsPath, hub: HubPath, json: Flag]: nothing -> Run {
    let args: Args = (if $json { [$file --hooks $hooks --projects $projects --hub $hub --json] } else { [$file --hooks $hooks --projects $projects --hub $hub] })
    do { ^$nu.current-exe $SCRIPT ...$args } | complete
}

let root: FixtureRoot = (mktemp -d -t 'agents-check.XXXXXX')
let hooks: HooksPath = ($root | path join 'hooks')
let projects: ProjectsPath = ($root | path join 'projects')
let hub: HubPath = ($root | path join 'hub')
mkdir $hooks ($projects | path join 'kb' 'notes') $hub
'' | save --force ($hooks | path join 'good.nu')
'' | save --force ($projects | path join 'kb' 'notes' 'a.md')
'' | save --force ($hub | path join 'real.nu')
$CLEAN | save --force ($root | path join 'clean.md')
$BROKEN | save --force ($root | path join 'broken.md')

let clean: Run = (fire ($root | path join 'clean.md') $hooks $projects $hub false)
assert equal ($clean.stderr | str trim) '' $"the script must answer, never error: ($clean.stderr)"
assert equal $clean.exit_code 0 'exit 0 when every citation holds'
assert str contains ($clean.stdout | str trim) 'citations checked: 5 · broken: 0'

let bad: Run = (fire ($root | path join 'broken.md') $hooks $projects $hub true)
assert equal ($bad.stderr | str trim) '' $"the script must answer, never error: ($bad.stderr)"
assert equal $bad.exit_code 1 'exit 1 on a broken citation'
let report: Report = ($bad.stdout | from json)
assert equal ($report.broken | get ref | sort) ['ghost.nu' 'gone' 'kb/notes/missing.md' 'lost' 'mcp__serper__nope']
assert equal $report.checked 5
assert equal ($report.stats | get bullets) 1

rm -r -f $root
print 'scripts/agents-check ok — exit 0 when clean with the counts, four broken families by name with exit 1, one JSON value'
