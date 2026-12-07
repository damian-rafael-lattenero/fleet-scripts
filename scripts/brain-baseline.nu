#!/opt/homebrew/bin/nu
# brain-baseline.nu — the "before" numbers of the denotational-engine plan.
# READ-ONLY against its sources. Two legs: the LANGUAGE leg (per language per
# ISO week: writes, oracle runs, oracle failures, law denials — how well the
# agent writes each language) and the RUMBO leg (the replay of the owner's
# cancelled turns, tables A-E). Every definition the numbers rest on prints
# under its table.
#
#   fleet brain-baseline [--weeks 8] [--db ..] [--log ..] [--denials ..]
#
# aliases: strict
use ../lib/brain-baseline.nu *
use ../nushell-fp/mods/proc.nu fold-stderr

export type DbPath = string
export type LogPath = string
export type DenialsPath = string
export type ZoneText = string
export type SqlText = string
export type ConsoleText = string
export type TextOut = string
export type EpochMs = int
export type WeeksCount = int
export type Count = int
export type Ratio = float
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type Parts = list<Part>
export type Ledgers = list<Ledger>
export type Weeks = list<Week>
export type Cells = list<Cell>
export type Sids = list<string>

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

const DB: DbPath = '/Users/lattenero/.zcode/cli/db/db.sqlite'
const LOG: LogPath = '/Users/lattenero/.zcode/bot-kotlin/logs/launchd.out.log'
const DENIALS: DenialsPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The render laws: compact tables, one line per row. Colors go only with an
# explicit strip (measured 0.117.0: an empty color_config keeps them), so the
# numbers paste clean anywhere.
$env.config.table.mode = 'compact'

# A rendered table, printed without colors.
def plain []: ConsoleText -> nothing {
    ansi strip | print
}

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
    let rows: SqlRows = (if ($res.stdout | str trim | is-empty) { [] } else { $res.stdout | from json })
    $rows
}

# Everything the language table's numbers rest on, read off the same tables
# the core computes with (the honest-indicators law).
def print-definitions [parts: Parts, ledger: Ledgers, zone: ZoneText]: nothing -> nothing {
    let exts: TextOut = ($LANGS | each {|l| $'($l.lang) [($l.exts | str join " ")]' } | str join ' · ')
    let fails: Parts = ($parts | where status == error)
    let retired: Count = ($fails | where {|p| (denial-line? $p.err) and ((denial-of $p.err) == null) } | length)
    let sub: Parts = ($parts | where sub == 1)
    let subDenials: Count = ($sub | where {|p| (denial-of $p.err) != null } | length)
    let unguarded: TextOut = (if (($sub | length) > 0) and ($subDenials == 0) { ' — no hook denial among them: law denials only see the guarded sessions' } else { '' })
    print 'Definitions — every number above rests on these:'
    print $'  weeks     ISO weeks read in ($zone); the last one is partial'
    print $'  write     a COMPLETED Edit/Write/MultiEdit part, by extension: ($exts)'
    $LANGS | each {|l| print $'  oracle    ($l.lang): a completed Bash step whose command matches /($l.oracle)/' }
    $MARKERS | group-by lang --to-table | rename lang markers | each {|g|
        # the escape character prints as <esc>: an invisible byte must not ride into a pasted table
        let shown: TextOut = ($g.markers | each {|m| $m.kind + ' "' + ($m.text | str replace -a (char --integer 27) '<esc>') + '"' } | str join ' | ')
        print ('  fails     ' + $g.lang + ': the output carries ' + $shown)
    }
    print '  status    a failing run is `completed` with the failure inside state.output; `error` is the harness (cancelled, plan mode, a hook) and no exit code is stored'
    print $'  law       ($ledger | length) ledger lines, authoritative from its first line ($ledger | get -o 0.ts | default 'none'); before it, stored parts whose error STARTS as a hook line, by the rule substrings the three hooks carry today; shell counts as nu. ($retired) stored denials carry a rule no hook has today — not counted'
    print $'  unguarded ($sub | length) of ($parts | length) tool steps came from subagent sessions and ($subDenials) of them carry a hook denial($unguarded)'
}

def main [
    --weeks: WeeksCount = 8       # how many ISO weeks, oldest first
    --zone: ZoneText = 'local'    # where the weeks are read: local, or an offset like -03:00
    --db: DbPath = $DB            # the CLI session store, opened read-only
    --log: LogPath = $LOG         # the daemon log: one `live view sealed` line per turn
    --denials: DenialsPath = $DENIALS  # the hooks' denial ledger
]: nothing -> nothing {
    let nowMs: EpochMs = ((date now) | into int) // 1_000_000
    let weeks: Weeks = (recent-weeks $nowMs $zone $weeks)

    # ── 1. language ────────────────────────────────────────────────────────
    # one curve per language: its eight weeks, side by side
    let sinceMs: EpochMs = ($nowMs - ($weeks | length) * 7 * 86400_000)
    let parts: Parts = (query $db (parts-query $sinceMs))
    let ledger: Ledgers = (ledger-rows (read-text $denials))
    let cells: Cells = (language-table (tallies-of $parts $ledger $zone) $weeks)
    print $"== 1. LANGUAGE — ($weeks | length) ISO weeks · ($parts | length) tool parts · ($ledger | length) ledger lines =="
    $LANGS | each {|lang|
        print $"\n($lang.lang) — files [($lang.exts | str join ' ')]"
        $cells | where lang == $lang.lang | reject lang | table --index false --width 150 | plain
    }
    print-definitions $parts $ledger $zone

    # ── 2. rumbo ───────────────────────────────────────────────────────────
    print "\n== 2. RUMBO — the replay of the owner's cancelled turns =="
    let seals: Seals = (parse-seals (read-text $log))
    let sids: Sids = (if ($seals | is-empty) { [] } else { $seals | get sid | uniq })
    let steps: StepRows = (if ($sids | is-empty) { [] } else { query $db (steps-query $sids) })
    let requests: RequestRows = (if ($sids | is-empty) { [] } else { query $db (requests-query $sids) })
    print $"sealed turns in the log: ($seals | length) · sessions: ($sids | length) · tool steps loaded: ($steps | length) · user messages: ($requests | length)"

    let rows: FeatureRows = (replay-rows $seals $steps $requests)
    let matched: Count = ($rows | length)
    let killedN: Count = ($rows | where reason == cancelled | length)
    let okN: Count = ($rows | where reason == success | length)
    let base: Ratio = (base-rate $killedN $matched)
    let basePct: Ratio = (($base * 100) | math round --precision 1)
    print $"turns matched to real steps: ($matched) · cancelled ($killedN) = ($basePct) in 100 · success ($okN)"

    print "\n=== A. Where the cancel lands (step count of the cancelled turns) ==="
    cancel-landing $rows $killedN | table -e | plain

    print "\n=== B. Cancelled vs success — the measured facts ==="
    population-table $rows | table -e -w 260 | plain

    print $"\n=== C. Discrimination — base rate of a cancelled turn = ($basePct) in 100 · lift 1.0 means no signal ==="
    metric-table $rows $base | select signal at flagged cancelled_in_flagged precision_pct lift recall_pct coverage_pct | table -e -w 260 | plain

    print "\n=== D. Sample of cancelled turns — for a human read of the cause (every 4th) ==="
    $rows | where reason == cancelled
    | sort-by sid
    | enumerate
    | where index mod 4 == 0
    | each {|pair| sample-line $pair }
    | str join "\n"
    | print

    print "\n=== E. What the cancel actually was — mechanical causes ==="
    cause-table $rows | table -e -w 260 | plain
}
