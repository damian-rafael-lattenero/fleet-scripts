# eval-numbers.nu end to end on a fixture store: --dry-run prints the ledger
# rows as JSON and POSTs NOTHING (the --brain points at a dead port — a stray
# POST would fail the run), the language leg reads the planted gradlew part in
# the last full ISO week, and the store is opened read-only (its hash survives).
# aliases: strict
# kind: e2e
use std/assert
use ../../lib/log.nu [log-step]

type SelfPath = path
type ScriptPath = path
type FixtureRoot = path
type DbPath = string
type LogPath = string
type DenialsPath = string
type BrainUrl = string
type Text = string
type Instant = datetime
type EpochMs = int
type SqlText = string
type JsonText = string
type HashText = string
type SuiteName = string
type SuiteNames = list<SuiteName>
type Row = record<exit_code: int, stdout: string, stderr: string>
type MetricRow = record<suite: SuiteName, kind: string, passed: int, total: int, gate: float, ok: bool>
type MetricRows = list<MetricRow>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'eval-numbers.nu')

def fire [root: FixtureRoot]: nothing -> Row {
    let db: DbPath = ($root | path join 'db.sqlite')
    let log: LogPath = ($root | path join 'daemon.log')
    let denials: DenialsPath = ($root | path join 'denials.tsv')
    let brain: BrainUrl = 'http://127.0.0.1:9'
    do { ^$nu.current-exe $SCRIPT --dry-run --db $db --log $log --denials $denials --brain $brain } | complete
}

def store-hash [root: FixtureRoot]: nothing -> HashText {
    open --raw ($root | path join 'db.sqlite') | hash sha256
}

let root: FixtureRoot = (mktemp -d -t 'eval-numbers.XXXXXX')
let db: DbPath = ($root | path join 'db.sqlite')
let log: LogPath = ($root | path join 'daemon.log')
let denials: DenialsPath = ($root | path join 'denials.tsv')
'' | save --force $log
'' | save --force $denials
^sqlite3 $db 'create table part(session_id text, time_created integer, data text);'

# The planted part sits at noon of the PREVIOUS ISO week — the script measures
# the last FULL week, so "now" would be the wrong fixture.
let prevWeek: Text = ((date now) - 7day | format date '%G-W%V')
let monday: Instant = ($prevWeek + '-1' | into datetime --format '%G-W%V-%u')
let noon: EpochMs = (($monday + 12hr) | into int) // 1_000_000
let stamp: Text = ($noon | into string)
let bashData: JsonText = ({type: 'tool', tool: 'Bash', state: {status: 'completed', input: {command: './gradlew test'}, output: 'BUILD SUCCESSFUL'}} | to json -r)
let editData: JsonText = ({type: 'tool', tool: 'Edit', state: {status: 'completed', input: {file_path: '/repo/src/A.kt'}, output: ''}} | to json -r)
let sql: SqlText = ("insert into part values ('s1', " + $stamp + ", '" + $bashData + "'); insert into part values ('s1', " + $stamp + ", '" + $editData + "');")
^sqlite3 $db $sql
let denialTs: Text = ($monday + 12hr | format date '%Y-%m-%dT%H:%M:%S%:z')
let denialLine: Text = ($denialTs + "\ts_eval_numbers\tnushell-law\tblind-sleep\tshell\tfixture shell denial\n")
log-step 'test: planting a nu shell denial with 0 writes in the measured week'
$denialLine | save --append $denials
let before: HashText = (store-hash $root)

let run: Row = (fire $root)
assert equal ($run.stderr | str trim) '' $"the script must answer, never error: ($run.stderr)"
assert equal $run.exit_code 0 'a dry-run over a healthy fixture exits 0'
assert equal (store-hash $root) $before 'the store is opened read-only: its hash survives'
let rows: MetricRows = ($run.stdout | from json)
assert equal ($rows | get suite) ['first-pass-kt' 'rumbo'] 'one first-pass row for the planted oracle run, then rumbo'
let fp: MetricRow = ($rows | get 0)
assert equal $fp.kind 'metric'
assert equal $fp.passed 1 'the clean gradlew run passed'
assert equal $fp.total 1 'one oracle run measured'
assert equal $fp.ok true '1/1 clears the 0.95 gate'
let rumbo: MetricRow = ($rows | get 1)
assert equal $rumbo.total 0 'no sealed log: the rumbo population is empty, never invented'
assert equal $rumbo.passed 0
assert equal $rumbo.ok true 'the empty replay is honest, not a failure'
rm -r -f $root
print 'scripts/eval-numbers ok — dry-run JSON, read-only store, no POST, two ledger rows'
