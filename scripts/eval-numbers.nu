#!/opt/homebrew/bin/nu
# eval-numbers.nu — the plan's three numbers as eval-ledger rows (U22).
# first-pass: per tracked language (nu, kt, hs, go — TypeScript stays out), the
# last FULL ISO week's oracle runs and failures, read off the session store
# through lib/brain-baseline.nu's language leg. rumbo: the cancel replay over
# the whole sealed log. The rows POST to the brain's /eval/record — the ledger
# keeps ONE writer, the brain — and /learn shows them.
#
#   fleet eval-numbers [--dry-run] [--weeks 2] [--brain http://127.0.0.1:8765]
# Exit 1 when a row is refused or the brain is down: a number that did not
# land is not a number.
#
# aliases: strict

use ../lib/brain-baseline.nu *
use ../lib/eval-numbers.nu *
use ../nushell-fp/mods/proc.nu fold-stderr

export type DbPath = string
export type LogPath = string
export type DenialsPath = string
export type BrainUrl = string
export type ZoneText = string
export type SqlText = string
export type TextOut = string
export type WeekLabel = string
export type EpochMs = int
export type WeeksCount = int
export type Flag = bool
export type Sids = list<string>
export type Weeks = list<Week>
export type Parts = list<Part>
export type Ledgers = list<Ledger>
export type Cells = list<Cell>
export type MetricRuns = list<MetricRun>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

# One `live view sealed` row, as the lib parses it.
export type SealRow = record<sid: string, ts: int, reason: string, tools: int, thought: int>

# One slim tool step of a session.
export type StepRow = record<sid: string, t: int, tool: string, status: string, path: string, cmd: string>

# One real user message of a session.
export type RequestRow = record<sid: string, t: int, txt: string>

export type Seals = list<SealRow>
export type StepRows = list<StepRow>
export type RequestRows = list<RequestRow>
export type FeatureRows = list<Features>

# boundary: sqlite3 -readonly -json writes untrusted JSON rows; the caller's SQL names the columns and each call site validates them once.
export type SqlRows = any

# boundary: the brain's /eval/record answer is untrusted JSON; only suite and error are read.
export type EvalAnswer = any

const DB: DbPath = '/Users/lattenero/.zcode/cli/db/db.sqlite'
const LOG: LogPath = '/Users/lattenero/.zcode/bot-kotlin/logs/launchd.out.log'
const DENIALS: DenialsPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

$env.config.table.mode = 'compact'

# The file's text; a missing source reads as empty.
def read-text [path: DbPath]: nothing -> TextOut {
    if ($path | path exists) { open --raw $path } else { '' }
}

# One query: the database opens with sqlite3 -readonly, never otherwise.
def query [db: DbPath, sql: SqlText]: nothing -> SqlRows {
    let res: ShellRun = (do { ^sqlite3 -readonly -json $db $sql } | complete)
    if $res.exit_code != 0 {
        print -e (fold-stderr $res | str trim | str substring 0..300)
        exit 1
    }
    if ($res.stdout | str trim | is-empty) { [] } else { $res.stdout | from json }
}

def main [
    --dry-run              # print the rows as JSON, POST nothing
    --weeks: WeeksCount = 2  # the language leg loads this many; the row uses the last FULL one
    --zone: ZoneText = 'local'
    --db: DbPath = $DB
    --log: LogPath = $LOG
    --denials: DenialsPath = $DENIALS
    --brain: BrainUrl = 'http://127.0.0.1:8765'
]: nothing -> nothing {
    let nowMs: EpochMs = ((date now) | into int) // 1_000_000
    let weeks: Weeks = (recent-weeks $nowMs $zone $weeks)
    let sinceMs: EpochMs = ($nowMs - ($weeks | length) * 7 * 86400_000)

    # ── first-pass: the language leg, the LAST FULL week ──
    let parts: Parts = (query $db (parts-query $sinceMs))
    let ledger: Ledgers = (ledger-rows (read-text $denials))
    let cells: Cells = (language-table (tallies-of $parts $ledger $zone) $weeks)
    let fullWeek: WeekLabel = ($weeks | first | get week)
    let fpRows: MetricRuns = (first-pass-rows $cells $fullWeek)

    # ── rumbo: the whole sealed log ──
    let seals: Seals = (parse-seals (read-text $log))
    let sids: Sids = (if ($seals | is-empty) { [] } else { $seals | get sid | uniq })
    let steps: StepRows = (if ($sids | is-empty) { [] } else { query $db (steps-query $sids) })
    let requests: RequestRows = (if ($sids | is-empty) { [] } else { query $db (requests-query $sids) })
    let turns: FeatureRows = (replay-rows $seals $steps $requests)
    let rRow: MetricRun = (rumbo-row $turns)

    let rows: MetricRuns = ($fpRows | append $rRow)
    if $dry_run {
        print ($rows | to json -r)
        return
    }

    print $"== eval-numbers: ($fpRows | length) first-pass rows + 1 rumbo row → ($brain) =="
    let failed: Flag = ($rows | each {|row|
        let res: EvalAnswer = (try {
            http post --content-type application/json $"($brain)/eval/record" ($row | to json -r)
        } catch {|e| {error: ($e.msg | str substring 0..200)} })
        if ($res | get -o suite? | default '') == $row.suite {
            print $"✅ ($row.suite) ($row.passed)/($row.total) gate ($row.gate) — recorded"
            false
        } else {
            print $"❌ ($row.suite) — refused: (($res | get -o error? | default 'no answer'))"
            true
        }
    } | any {|f| $f })

    if $failed { exit 1 }
}
