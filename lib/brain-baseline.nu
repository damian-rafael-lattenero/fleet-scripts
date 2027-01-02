# lang-ok: historical denial spellings (rule 6 — the ledger keeps Spanish-era lines)
# brain-baseline.nu core — the "before" numbers of the denotational-engine
# plan, as data. Two pure legs; the script keeps the effects (the sqlite
# reads, the daemon log, the denial ledger, the printing).
#
#   LANGUAGE  how well the agent writes each language, week by week: writes,
#             oracle runs, oracle failures, law denials
#   RUMBO     the replay of the owner's cancelled turns (tables A-E)
#
# Everything here answers from its arguments alone.
#
# aliases: strict

# ── shared ──────────────────────────────────────────────────────────────────

export type LangName = string
export type LangNames = list<LangName>
export type LangExt = string
export type LangExts = list<LangExt>
export type OraclePattern = string
export type PatternText = string
export type SidText = string
export type SidTexts = list<SidText>
export type EpochMs = int
export type EpochMsList = list<EpochMs>
export type ToolName = string
export type ToolNames = list<ToolName>
export type StatusName = string
export type CommandText = string
export type PathText = string
export type ErrorText = string
export type FlagInt = int
export type TimeStamp = string
export type HookName = string
export type RuleName = string
export type LanguageName = string
export type TargetText = string
export type MarkerKind = string
export type MarkerText = string
export type WeekLabel = string
export type DayText = string
export type Count = int
export type Counts = list<Count>
export type Indices = list<Count>
export type Ratio = float
export type Threshold = float
export type MaybeRatio = oneof<float, nothing>
export type MaybeRatios = list<MaybeRatio>
export type MaybeText = oneof<string, nothing>
export type OkFlag = bool
export type SignalName = string
export type SignalNames = list<SignalName>
export type HorizonName = string
export type HorizonNames = list<HorizonName>
export type ReasonName = string
export type RequestText = string
export type ZoneText = string
export type LedgerText = string
export type LogText = string
export type SqlText = string
export type TextBlock = string
export type BucketName = string
export type CauseName = string
export type IndexNo = int
export type ColText = string
export type CausePredicate = closure

# The edit-shaped tools (a write to a file).
export const EDIT_TOOLS: ToolNames = [Edit Write MultiEdit]

# An epoch-ms instant from an ISO timestamp.
export def epoch-ms [ts: TimeStamp]: nothing -> EpochMs {
    $ts | into datetime | format date '%s%3f' | into int
}

# ══ LANGUAGE LEG ═════════════════════════════════════════════════════════════

# A tracked language: the file extensions that make a write its own, and the
# oracle command that verifies it (a regex on a Bash command; one step may run
# several languages' oracles).
export type Lang = record<lang: LangName, exts: LangExts, oracle: OraclePattern>
export type Langs = list<Lang>

# One tool part as the core sees it: the slim columns the one scan hands over.
export type Part = record<sid: SidText, t: EpochMs, tool: ToolName, status: StatusName, cmd: CommandText, path: PathText, err: ErrorText, sub: FlagInt, fail_kt: FlagInt, fail_ts: FlagInt, fail_hs: FlagInt, fail_nu: FlagInt, fail_go: FlagInt>
export type Parts = list<Part>

# One line of the hooks' denial ledger (denials.tsv).
export type Ledger = record<ts: TimeStamp, sid: SidText, hook: HookName, rule: RuleName, language: LanguageName, target: TargetText>
export type Ledgers = list<Ledger>

# A failure marker in an oracle's output. `has` = anywhere in the output,
# `bol` / `eol` = at the start / end of a line, `digit` = right after a digit,
# `glob` = the text is the whole SQLite GLOB pattern.
export type Marker = record<lang: LangName, kind: MarkerKind, text: MarkerText>
export type Markers = list<Marker>

# What one part, or one ledger line, adds to one (language, week) cell.
export type Tally = record<lang: LangName, week: WeekLabel, writes: Count, oracle_runs: Count, oracle_fails: Count, law_denials: Count>
export type Tallies = list<Tally>

# One ISO week of the grid: its label and its Monday.
export type Week = record<week: WeekLabel, monday: DayText>
export type Weeks = list<Week>

# One cell of the language leg (the ratio is null where no writes divide it).
export type Cell = record<week: WeekLabel, monday: DayText, lang: LangName, writes: Count, oracle_runs: Count, oracle_fails: Count, law_denials: Count, denials_per_1000_writes: MaybeRatio>
export type Cells = list<Cell>

# The totals per (language, week), as sum-tallies answers them.
export type SummedRow = record<lang: LangName, week: WeekLabel, writes: Count, oracle_runs: Count, oracle_fails: Count, law_denials: Count>
export type SummedRows = list<SummedRow>

# An oracle is a COMMAND: it stands right after a command separator, optional
# env assignments and an optional directory (`cd x && ./gradlew`). Reading
# about it is not running it (`cat build.gradle.kts`, `grep "detekt"`). The one
# quote that opens a command is a shell's `-c '...'` wrapper.
const CMD_START: PatternText = '(?m)(?:^|[;&|({\n]|-{1,2}\w*c\w*\s+[\x22\x27])\s*\^?(?:[A-Za-z_][\w.]*=(?:"[^"]*"|\x27[^\x27]*\x27|\S*)\s+)*'
const DIR_PREFIX: PatternText = '[\w.$@~(){}<>/+\-]*/?'
const RUNS_FILE: PatternText = ($CMD_START + $DIR_PREFIX + '(?:nu|nu-nightly)\s+(?:-{1,2}[\w-]+\s+)*\S+\.nu\b')
const RUNS_CHECK: PatternText = ($CMD_START + $DIR_PREFIX + 'nu-check\b')
const RUNS_PATH: PatternText = ($CMD_START + '(?:\.{1,2}/|~/|/)[^\s\x22\x27]*\.nu\b')
const VIA_NPX: PatternText = '(?:(?:npx|bunx)\s+|pnpm\s+exec\s+|yarn\s+dlx\s+|npm\s+exec\s+)?'

export const LANGS: Langs = [
    {lang: 'nu', exts: [nu], oracle: ($RUNS_FILE + '|' + $RUNS_CHECK + '|' + $RUNS_PATH)}
    {lang: 'kt', exts: [kt kts], oracle: ($CMD_START + $DIR_PREFIX + '(?:gradlew?|kotlinc|detekt)\b')}
    {lang: 'ts', exts: [ts tsx js mjs], oracle: ($CMD_START + $DIR_PREFIX + $VIA_NPX + '(?:tsc|vitest|eslint|jest)\b|' + $CMD_START + '(?:npm|pnpm|yarn|bun)\s+(?:run\s+)?test\b')}
    {lang: 'hs', exts: [hs], oracle: ($CMD_START + $DIR_PREFIX + '(?:ghc|cabal|stack)\b')}
    {lang: 'go', exts: [go], oracle: ($CMD_START + $DIR_PREFIX + '(?:go\s+(?:-[A-Za-z]+\s+\S+\s+)*(?:build|vet|test)\b|staticcheck\b|golangci-lint\b)')}
]

# MEASURED 2026-11-26 on the store: a failing run is `status = completed` with
# the failure text inside state.output. `status = error` is the harness's own
# (a cancelled step, plan mode, a hook denial) and no exit code is stored.
# The markers are the failure voices seen in real outputs, per oracle.
export const MARKERS: Markers = [
    {lang: 'kt', kind: 'has', text: 'BUILD FAILED'}
    {lang: 'kt', kind: 'eol', text: 'FAILED'}
    {lang: 'kt', kind: 'bol', text: 'e: '}
    {lang: 'kt', kind: 'bol', text: 'error: '}
    {lang: 'kt', kind: 'has', text: 'Compilation error'}
    {lang: 'kt', kind: 'has', text: 'FAILURE: Build'}
    {lang: 'ts', kind: 'has', text: 'error TS'}
    {lang: 'ts', kind: 'has', text: 'FAIL '}
    {lang: 'ts', kind: 'digit', text: ' failed'}
    {lang: 'ts', kind: 'glob', text: '*([1-9]* errors*'}
    {lang: 'hs', kind: 'has', text: ': error:'}
    {lang: 'hs', kind: 'has', text: 'Failed to build'}
    {lang: 'hs', kind: 'has', text: 'FAIL '}
    {lang: 'hs', kind: 'has', text: '*** Exception:'}
    {lang: 'hs', kind: 'has', text: 'HasCallStack backtrace'}
    {lang: 'nu', kind: 'has', text: 'Error: nu::'}
    {lang: 'nu', kind: 'has', text: ('Error:' + (char --integer 27) + '[')}
    {lang: 'go', kind: 'has', text: '.go:'}
    {lang: 'go', kind: 'bol', text: '--- FAIL: '}
    {lang: 'go', kind: 'has', text: ('FAIL' + (char tab))}
    {lang: 'go', kind: 'has', text: 'go: '}
    {lang: 'go', kind: 'has', text: 'is not in std'}
    {lang: 'go', kind: 'has', text: 'no required module provides package'}
    {lang: 'go', kind: 'has', text: 'build constraints exclude'}
]

# The anchored shape of a hook denial in the store: the hook's own line, or
# the fork's newer wrapper around it. Harness errors QUOTE hook text too (a
# failed Edit naming the line it could not find), so the line must START as one.
const DENIAL_HEAD: PatternText = '^(PreToolUse:\w+ hook error: (\[command hidden\]: )?)?⛔ '

# A rule of one of the three denying hooks, by a substring of its real message
# (the Spanish-era spelling of the same law included).
export type RuleRow = record<hook: HookName, rule: RuleName, needle: PatternText>
export type RuleRows = list<RuleRow>
export type MaybeRuleRow = oneof<RuleRow, nothing>
export const DENIAL_RULES: RuleRows = [
    {hook: 'nushell-typing', rule: 'def-without-signature', needle: 'WITHOUT an IO signature'}
    {hook: 'nushell-typing', rule: 'def-without-signature', needle: 'SIN firma'}
    {hook: 'nushell-typing', rule: 'untyped-params', needle: 'params WITHOUT a type'}
    {hook: 'nushell-typing', rule: 'hyphenated-variable', needle: 'hyphenated variables are INVALID'}
    {hook: 'nushell-typing', rule: 'hyphenated-variable', needle: 'variables con guión'}
    {hook: 'nushell-typing', rule: 'blind-sleep', needle: 'Reactive law — blind sleep'}
    {hook: 'nushell-typing', rule: 'blind-sleep', needle: 'Ley reactiva — sleep ciego'}
    {hook: 'nushell-law', rule: 'blind-sleep', needle: 'Reactive law: blind sleep'}
    {hook: 'nushell-law', rule: 'paren-let', needle: 'Paren-wrapped `let` law'}
    {hook: 'anti-pattern-lint', rule: 'paren-let', needle: 'paren-wrapped let'}
    {hook: 'anti-pattern-lint', rule: 'dispatch-chain', needle: 'dispatch-chain'}
    {hook: 'anti-pattern-lint', rule: 'orphaned-branch', needle: 'orphaned-branch'}
]

# The language that owns a file extension ('' when untracked).
export def language-of-ext [ext: LangExt]: nothing -> LangName {
    $LANGS | where {|lang| $ext in $lang.exts } | get -o 0.lang | default ''
}

export def language-of [path: PathText]: nothing -> LangName {
    language-of-ext ($path | str lowercase | path parse | get -o extension | default '')
}

# The languages whose oracle a Bash command runs (often none).
export def oracle-of [cmd: CommandText]: nothing -> LangNames {
    $LANGS | where {|lang| $cmd =~ $lang.oracle } | get lang
}

# True when a stored error STARTS as a hook denial — of any rule, the retired
# ones included (the ones no hook carries today are not law denials).
export def denial-line? [err: ErrorText]: nothing -> OkFlag {
    $err =~ $DENIAL_HEAD
}

# The hook rule a stored error carries, or null when it is no denial of the
# three hooks.
export def denial-of [err: ErrorText]: nothing -> MaybeRuleRow {
    if not (denial-line? $err) { return null }
    $DENIAL_RULES | where {|r| $err | str contains $r.needle } | first
}

# The ISO week label (2026-W48) of an epoch-ms instant, read in `zone` (an
# offset like -03:00, or local).
export def week-of [tMs: EpochMs, zone: ZoneText]: nothing -> WeekLabel {
    $tMs * 1_000_000 | into datetime | date to-timezone $zone | format date '%G-W%V'
}

# The Monday of that week, as MM-DD (the ISO week date with weekday 1).
export def monday-of [tMs: EpochMs, zone: ZoneText]: nothing -> DayText {
    ($tMs * 1_000_000 | into datetime | date to-timezone $zone | format date '%G-W%V') + '-1' | into datetime --format '%G-W%V-%u' | format date '%m-%d'
}

# The last `n` ISO weeks, oldest first (the last one is the week of `nowMs`).
export def recent-weeks [nowMs: EpochMs, zone: ZoneText, n: Count]: nothing -> Weeks {
    0..<$n
    | each {|i|
        let tMs: EpochMs = ($nowMs - $i * 7 * 86400_000)
        ({week: (week-of $tMs $zone), monday: (monday-of $tMs $zone)})
    }
    | reverse
}

# The ledger's rows; a line without its six fields is no denial record.
export def ledger-rows [text: LedgerText]: nothing -> Ledgers {
    $text
    | lines
    | each {|l| $l | split row "\t" }
    | where {|f| ($f | length) == 6 }
    | each {|f| ({ts: $f.0, sid: $f.1, hook: $f.2, rule: $f.3, language: $f.4, target: $f.5}) }
}

# One marker as a SQLite test over the output column `o` (never a `%` or `_`,
# which LIKE would read as wildcards).
def marker-sql [marker: Marker]: nothing -> SqlText {
    let lit: SqlText = "'" + ($marker.text | str replace -a "'" "''") + "'"
    match $marker.kind {
        'has' => ('instr(o, ' + $lit + ') > 0')
        'bol' => ("(o like (" + $lit + " || '%') or instr(o, char(10) || " + $lit + ') > 0)')
        'eol' => ("(o like ('%' || " + $lit + ') or instr(o, ' + $lit + ' || char(10)) > 0)')
        'digit' => ("o glob ('*[0-9]' || " + $lit + " || '*')")
        _ => ('o glob ' + $lit)
    }
}

# The language leg's ONE scan: every Edit/Write/MultiEdit/Bash part since
# `sinceMs`, each with the oracle-failure flags computed where the output
# lives. The parts are materialized once so the output is extracted once.
export def parts-query [sinceMs: EpochMs]: nothing -> SqlText {
    let flags: SqlText = ($LANGS | each {|lang|
        let tests: SqlText = ($MARKERS | where lang == $lang.lang | each {|m| marker-sql $m } | str join ' or ')
        ('case when ' + $tests + ' then 1 else 0 end as fail_' + $lang.lang)
    } | str join ', ')
    let raw: SqlText = ("session_id as sid, time_created as t, json_extract(data,'$.tool') as tool, "
        + "coalesce(json_extract(data,'$.state.status'), '') as status, "
        + "coalesce(json_extract(data,'$.state.input.command'), '') as cmd, "
        + "lower(coalesce(json_extract(data,'$.state.input.file_path'), '')) as path, "
        + "substr(coalesce(json_extract(data,'$.state.error'), ''), 1, 400) as err, "
        + "(session_id like 'sess_subagent%') as sub, "
        + "coalesce(json_extract(data,'$.state.output'), '') as o ")
    ('with p as materialized (select ' + $raw + 'from part where time_created > ' + ($sinceMs | into string)
        + " and json_extract(data,'$.type') = 'tool' and json_extract(data,'$.tool') in ('Edit','Write','MultiEdit','Bash')) "
        + 'select sid, t, tool, status, cmd, path, err, sub, ' + $flags + ' from p')
}

# A (language, week) cell before anything is added to it.
def zero [lang: LangName, week: WeekLabel]: nothing -> Tally {
    {lang: $lang, week: $week, writes: 0, oracle_runs: 0, oracle_fails: 0, law_denials: 0}
}

# A stored error is a denial only before the ledger's first line, and only if
# it parses as one of the three hooks' rules.
def denial-applies [p: Part, firstLineMs: EpochMs]: nothing -> OkFlag {
    ($p.status == 'error') and ($p.t < $firstLineMs) and ((denial-of $p.err) != null)
}

# The language a denial belongs to: a Bash denial is the shell, and the shell is nu.
def denial-lang [p: Part]: nothing -> LangName {
    if $p.tool == 'Bash' { 'nu' } else { language-of $p.path }
}

# Everything ONE part adds, as tallies — [] when the part touches no cell.
def cells-of [p: Part, zone: ZoneText, firstLineMs: EpochMs]: nothing -> Tallies {
    let written: LangName = (if ($p.tool in $EDIT_TOOLS) and ($p.status == 'completed') { language-of $p.path } else { '' })
    let runs: LangNames = (if ($p.tool == 'Bash') and ($p.status == 'completed') { oracle-of $p.cmd } else { [] })
    let denied: LangName = (if (denial-applies $p $firstLineMs) { denial-lang $p } else { '' })
    if ($written | is-empty) and ($runs | is-empty) and ($denied | is-empty) {
        return []
    }
    let week: WeekLabel = (week-of $p.t $zone)
    let writes: Tallies = (if ($written | is-empty) { [] } else { [(zero $written $week | merge {writes: 1})] })
    let oracle: Tallies = ($runs | each {|lang|
        zero $lang $week | merge {oracle_runs: 1, oracle_fails: (if ($p | get $'fail_($lang)') == 1 { 1 } else { 0 })}
    })
    let denials: Tallies = (if ($denied | is-empty) { [] } else { [(zero $denied $week | merge {law_denials: 1})] })
    $writes | append $oracle | append $denials
}

# Everything the parts and the ledger add, one tally per (part, language).
# The ledger is authoritative from its first line on; before that instant the
# store's own denials stand in. A Bash denial is the shell, and the shell is nu.
export def tallies-of [parts: Parts, ledger: Ledgers, zone: ZoneText]: nothing -> Tallies {
    # no ledger yet: the sentinel is the last instant of year 9999, so every stored denial stands in
    let firstLineMs: EpochMs = (if ($ledger | is-empty) {
        253402300799999
    } else {
        $ledger.ts | each {|ts| epoch-ms $ts } | math min
    })
    $parts
    | each {|p| cells-of $p $zone $firstLineMs }
    | append ($ledger | each {|l|
        let lang: LangName = (if $l.language == 'shell' { 'nu' } else { language-of-ext $l.language })
        if ($lang | is-empty) { [] } else { [(zero $lang (week-of (epoch-ms $l.ts) $zone) | merge {law_denials: 1})] }
    })
    | flatten
}

# The totals per (language, week); a cell nothing touched is absent.
export def sum-tallies [tallies: Tallies]: nothing -> SummedRows {
    $tallies
    | group-by --to-table lang week
    | each {|g| ($g.items | math sum writes oracle_runs oracle_fails law_denials | insert lang $g.lang | insert week $g.week) }
}

# The undefined side of the ratio: 0.0 where nothing happened, null otherwise.
def zero-or-nothing [denials: Count]: nothing -> MaybeRatio {
    if $denials == 0 { 0.0 } else { null }
}

# Law denials per 1,000 writes: 0 where nothing happened, null where there
# were denials but no writes to divide by.
def per-1000 [denials: Count, writes: Count]: nothing -> MaybeRatio {
    if $writes == 0 { return (zero-or-nothing $denials) }
    ((($denials * 1000.0 / $writes) * 10.0 | math round) / 10.0)
}

# The language leg: every language x every week, zeros where nothing happened.
export def language-table [tallies: Tallies, weeks: Weeks]: nothing -> Cells {
    let sums: SummedRows = (sum-tallies $tallies)
    $LANGS
    | each {|lang|
        $weeks | each {|w|
            let s: Tally = ($sums | where {|r| ($r.lang == $lang.lang) and ($r.week == $w.week) } | first | default (zero $lang.lang $w.week))
            {
                week: $w.week
                monday: $w.monday
                lang: $lang.lang
                writes: $s.writes
                oracle_runs: $s.oracle_runs
                oracle_fails: $s.oracle_fails
                law_denials: $s.law_denials
                denials_per_1000_writes: (per-1000 $s.law_denials $s.writes)
            }
        }
    }
    | flatten
}

# ══ RUMBO LEG ════════════════════════════════════════════════════════════════
# Port of the working reference `replay-cancelled.nu` (2026-11-26).
#
# A turn DENOTES the time window (previous seal of its session, this seal];
# a signal DENOTES a predicate on a step prefix; a metric DENOTES how well one
# predicate separates the cancelled turns from the rest of the population.

# One tool call of a turn, slimmed from the part row.
export type Step = record<t: EpochMs, tool: ToolName, status: StatusName, path: PathText, cmd: CommandText>
export type Steps = list<Step>
export type StepRows = list<Step>

# A turn with its real steps: the window (previous seal, this seal].
export type Turn = record<sid: SidText, t0: EpochMs, t1: EpochMs, reason: ReasonName, steps: Steps>
export type Turns = list<Turn>

# One sealed line of the daemon log, as parse-seals hands it over.
export type SealRow = record<sid: SidText, ts: EpochMs, reason: ReasonName, tools: Count, thought: Count>
export type SealRows = list<SealRow>

# One real user message of a session (the synthetic reminders excluded).
export type RequestRow = record<sid: SidText, t: EpochMs, txt: RequestText>
export type RequestRows = list<RequestRow>

# One turn's features: measured facts plus the flags at three horizons.
# dur_min is null for a session's first seal: no previous seal, no duration.
export type Features = record<sid: SidText, reason: ReasonName, n: Count, dur_min: MaybeRatio, stalled_min: Ratio, files: Count, max_per_file: Count, errs: Count, edits: Count, request: RequestText, reedit_5: OkFlag, sprawl_5: OkFlag, redloop_5: OkFlag, errrate_5: OkFlag, readheavy_5: OkFlag, agent_5: OkFlag, late_5: OkFlag, any_5: OkFlag, reedit_10: OkFlag, sprawl_10: OkFlag, redloop_10: OkFlag, errrate_10: OkFlag, readheavy_10: OkFlag, agent_10: OkFlag, late_10: OkFlag, any_10: OkFlag, reedit_all: OkFlag, sprawl_all: OkFlag, redloop_all: OkFlag, errrate_all: OkFlag, readheavy_all: OkFlag, agent_all: OkFlag, late_all: OkFlag, nocheck_all: OkFlag, any_all: OkFlag>
export type FeaturesRows = list<Features>

# The discrimination of one signal at one horizon.
export type Metric = record<signal: SignalName, at: HorizonName, flagged: Count, cancelled_in_flagged: Count, precision_pct: Ratio, lift: Ratio, recall_pct: Ratio, coverage_pct: Ratio>
export type Metrics = list<Metric>

# The flag names, without horizon suffix.
export const SIGNALS: SignalNames = [reedit sprawl redloop errrate readheavy agent late nocheck]

# The horizons: the first 5 steps, the first 10, the whole turn.
export const HORIZONS: HorizonNames = ['5' '10' 'all']

# The read-shaped tools (looking without touching).
export const READ_TOOLS: ToolNames = [Read Glob Grep]

# The cancel-step buckets, each one the upper bound of its range.
export type Bucket = record<upto: Count, name: BucketName>
export type Buckets = list<Bucket>
export const BUCKETS: Buckets = [
    {upto: 5, name: 'a. <=5'}
    {upto: 10, name: 'b. 6-10'}
    {upto: 20, name: 'c. 11-20'}
    {upto: 50, name: 'd. 21-50'}
    {upto: 1000000000, name: 'e. >50'}
]

# The bucket a step count falls in (the first row whose bound covers it).
export def bucket-of [n: Count]: nothing -> BucketName {
    $BUCKETS | where upto >= $n | first | get name
}

# The sealed turns of the daemon log, oldest first (the log text in).
export def parse-seals [text: LogText]: nothing -> SealRows {
    $text | lines
    | where $it =~ 'live view sealed'
    | parse -r '^(?<ts>\S+) .*taskId=(?<sid>\S+) reason=(?<reason>\w+) thought=(?<thought>\d+) tools=(?<tools>\d+)'
    | upsert ts {|row| epoch-ms $row.ts }
    | upsert thought {|row| $row.thought | into int }
    | upsert tools {|row| $row.tools | into int }
    | select sid ts reason tools thought
    | sort-by sid ts
}

# The turns: each seal owns the window (previous seal of its session, this seal].
export def turns-of [seals: SealRows]: nothing -> Turns {
    $seals | group-by --to-table sid
    | each {|group|
        $group.items
        | sort-by ts
        | enumerate
        | each {|pair|
            let prev: EpochMsList = ($group.items | where ts < $pair.item.ts | get ts)
            {
                sid: $pair.item.sid
                t0: (if ($prev | length) > 0 { $prev | math max } else { 0 })
                t1: $pair.item.ts
                reason: $pair.item.reason
                steps: []
            }
        }
    }
    | flatten
}

# The slim tool steps of the given sessions (the SQL; the script runs it).
export def steps-query [sids: SidTexts]: nothing -> SqlText {
    let inList: SqlText = ('(' + ($sids | uniq | each {|sid| "'" + $sid + "'" } | str join ',') + ')')
    ("select session_id as sid, time_created as t,
        json_extract(data, '$.tool') as tool,
        json_extract(data, '$.state.status') as status,
        coalesce(json_extract(data, '$.state.input.file_path'), '') as path,
        substr(replace(coalesce(json_extract(data, '$.state.input.command'), json_extract(data, '$.state.input.description'), ''), char(10), ' '), 1, 110) as cmd
        from part
        where json_extract(data, '$.type') = 'tool' and
        session_id in " + $inList + "
        order by session_id, time_created")
}

# The real user messages (never the runtime's synthetic reminders) of the sessions.
export def requests-query [sids: SidTexts]: nothing -> SqlText {
    let inList: SqlText = ('(' + ($sids | uniq | each {|sid| "'" + $sid + "'" } | str join ',') + ')')
    ("select m.session_id as sid, m.time_created as t,
        substr(replace(json_extract(p.data, '$.text'), char(10), ' '), 1, 230) as txt
        from message m join part p on p.message_id = m.id
        where json_extract(m.data, '$.role') = 'user' and
        json_extract(p.data, '$.type') = 'text' and
        coalesce(json_extract(m.data, '$.synthetic'), 0) = 0 and
        m.session_id in " + $inList + "
        order by m.session_id, m.time_created")
}

# How many times each edited file was edited.
export def edits-per-file [steps: Steps]: nothing -> Counts {
    let edits: Steps = ($steps | where tool in $EDIT_TOOLS)
    if ($edits | length) == 0 {
        []
    } else {
        $edits | group-by --to-table path | update items {|group| $group.items | length } | get items
    }
}

# The largest value of a list, 0 when the list is empty.
export def max-or-0 [values: Counts]: nothing -> Count {
    if ($values | length) == 0 { 0 } else { $values | math max }
}

# The drift flags of one step prefix.
export type Flags = record<reedit: OkFlag, sprawl: OkFlag, redloop: OkFlag, errrate: OkFlag, readheavy: OkFlag, agent: OkFlag, late: OkFlag>

# The drift flags of a step prefix. A prefix shorter than the horizon simply
# yields what exists. `late` = explored a lot without editing anything yet.
export def flags-of [steps: Steps, horizon: HorizonName]: nothing -> Flags {
    let n: Count = ($steps | length)
    let perFile: Counts = (edits-per-file $steps)
    let errs: Count = ($steps | where status == error | length)
    let reads: Count = ($steps | where tool in $READ_TOOLS | length)
    let firstEdit: Indices = ($steps | enumerate | where item.tool in $EDIT_TOOLS | get index)
    let reeditAt: Count = (if $horizon == 'all' { 3 } else { 2 })
    {
        reedit: ((max-or-0 $perFile) >= $reeditAt)
        sprawl: (($perFile | length) >= 4)
        redloop: ($errs >= 2)
        errrate: (($n >= 4) and (($errs / $n) >= 0.25))
        readheavy: (($n >= 6) and (($reads / $n) >= 0.5))
        agent: (($steps | where tool == Agent | length) >= 1)
        late: ((($firstEdit | length) == 0) and ($n >= 8))
    }
}

# True when any flag of the record is set.
export def any-flag [flags: Flags]: nothing -> OkFlag {
    $flags | columns | any {|name| $flags | get $name }
}

# Did the turn run any verification (test/build/lint) after its first edit?
export def checked-after-edit [steps: Steps]: nothing -> OkFlag {
    let firstEdit: Indices = ($steps | enumerate | where item.tool in $EDIT_TOOLS | get index)
    if ($firstEdit | length) == 0 {
        true
    } else {
        let checks: Count = ($steps | skip ($firstEdit | first)
            | where {|step| ($step.tool == 'Bash') and ($step.cmd =~ '(?i)test|gradlew|lint|check|spec|pytest|npm run') }
            | length)
        $checks > 0
    }
}

# One turn's features: the measured facts and the flags at 5, 10 and all steps.
export def features-of [turn: Turn, requests: RequestRows]: nothing -> Features {
    let s: Steps = ($turn.steps | sort-by t)
    let n: Count = ($s | length)
    let perFile: Counts = (edits-per-file $s)
    let errs: Count = ($s | where status == error | length)
    let edits: Count = ($s | where tool in $EDIT_TOOLS | length)
    let asked: RequestRows = ($requests | where sid == $turn.sid and t >= ($turn.t0 - 60000) and t <= $turn.t1)
    let real: RequestRows = ($asked | where {|m| ($m.txt | str starts-with 'Memory context') == false })
    let f5: Flags = (flags-of ($s | first 5) '5')
    let f10: Flags = (flags-of ($s | first 10) '10')
    let fa: Flags = (flags-of $s 'all')
    {
        sid: $turn.sid
        reason: $turn.reason
        n: $n
        # a session's first seal has no previous seal (t0 = 0): its duration
        # would count from the epoch, so it is not a duration at all
        dur_min: (if $turn.t0 == 0 { null } else { ((($turn.t1 - $turn.t0) / 60000.0) | math round --precision 1) })
        stalled_min: (((($turn.t1 - ($s | last | get t)) / 60000.0)) | math round --precision 1)
        files: ($perFile | length)
        max_per_file: (max-or-0 $perFile)
        errs: $errs
        edits: $edits
        request: (if ($real | length) > 0 { $real | last | get txt } else { '' })
        reedit_5: $f5.reedit, sprawl_5: $f5.sprawl, redloop_5: $f5.redloop, errrate_5: $f5.errrate, readheavy_5: $f5.readheavy, agent_5: $f5.agent, late_5: $f5.late, any_5: (any-flag $f5)
        reedit_10: $f10.reedit, sprawl_10: $f10.sprawl, redloop_10: $f10.redloop, errrate_10: $f10.errrate, readheavy_10: $f10.readheavy, agent_10: $f10.agent, late_10: $f10.late, any_10: (any-flag $f10)
        reedit_all: $fa.reedit, sprawl_all: $fa.sprawl, redloop_all: $fa.redloop, errrate_all: $fa.errrate, readheavy_all: $fa.readheavy, agent_all: $fa.agent, late_all: $fa.late, nocheck_all: ((checked-after-edit $s) == false), any_all: (any-flag $fa)
    }
}

# How well one signal at one horizon separates cancelled from the rest.
# precision = cancelled share among the flagged · lift = precision / base rate
# recall = cancelled turns the flag catches · coverage = turns it fires on.
export def metric-of [rows: FeaturesRows, signal: SignalName, horizon: HorizonName, base: Threshold]: nothing -> Metric {
    let col: ColText = ($'($signal)_($horizon)')
    let hit: FeaturesRows = ($rows | where {|row| $row | get $col })
    let hitN: Count = ($hit | length)
    let killed: Count = ($hit | where reason == cancelled | length)
    let total: Count = ($rows | length)
    let baseN: Count = ($rows | where reason == cancelled | length)
    let precision: Ratio = (if $hitN > 0 { $killed / $hitN } else { 0.0 })
    {
        signal: $signal
        at: $horizon
        flagged: $hitN
        cancelled_in_flagged: $killed
        precision_pct: (($precision * 100) | math round --precision 1)
        lift: ((if ($precision > 0.0) and ($base > 0.0) { $precision / $base } else { 0.0 }) | math round --precision 2)
        recall_pct: ((if $baseN > 0 { ($killed / $baseN) * 100 } else { 0.0 }) | math round --precision 1)
        coverage_pct: ((if $total > 0 { ($hitN / $total) * 100 } else { 0.0 }) | math round --precision 1)
    }
}

# The table of every signal at every horizon, most discriminating first.
export def metric-table [rows: FeaturesRows, base: Threshold]: nothing -> Metrics {
    $SIGNALS | each {|signal|
        $HORIZONS
        | where {|horizon| ($signal != 'nocheck') or ($horizon == 'all') }
        | each {|horizon| metric-of $rows $signal $horizon $base }
    }
    | flatten
    | sort-by lift -r
}

# The mean of the numbers that are known (nulls skipped); null when none is.
def avg-known [values: MaybeRatios]: nothing -> MaybeRatio {
    let known: MaybeRatios = ($values | where {|v| $v != null })
    if ($known | is-empty) { null } else { $known | math avg | math round --precision 1 }
}

# The facts of each verdict population, side by side.
export type PopulationRow = record<reason: ReasonName, turns: Count, avg_steps: Ratio, avg_files: Ratio, avg_max_reedit: Ratio, avg_tool_errors: Ratio, avg_min: MaybeRatio, with_3plus_reedit: Count, no_check_after_edit: Count>
export type PopulationRows = list<PopulationRow>

export def population-table [rows: FeaturesRows]: nothing -> PopulationRows {
    $rows | group-by --to-table reason | update items {|group|
        {
            turns: ($group.items | length)
            avg_steps: ($group.items.n | math avg | math round --precision 1)
            avg_files: ($group.items.files | math avg | math round --precision 1)
            avg_max_reedit: ($group.items.max_per_file | math avg | math round --precision 2)
            avg_tool_errors: ($group.items.errs | math avg | math round --precision 2)
            avg_min: (avg-known $group.items.dur_min)
            with_3plus_reedit: ($group.items | where max_per_file >= 3 | length)
            no_check_after_edit: ($group.items | where nocheck_all | length)
        }
    }
    | each {|group| $group.items | insert reason $group.reason }
}

# One entry of the cancelled-turn sample: the facts, then the request.
export type SamplePair = record<index: IndexNo, item: Features>

export def sample-line [pair: SamplePair]: nothing -> TextBlock {
    let row: Features = $pair.item
    let tag: IndexNo = ($pair.index / 4 | math floor)
    let head: TextBlock = $"[($tag)] n=($row.n) files=($row.files) maxreedit=($row.max_per_file) errs=($row.errs) min=($row.dur_min | default '?') · ($row.sid | str substring 0..13)"
    $"($head)\n      ($row.request | str substring 0..170)"
}

# The cancel causes, most specific first: the first row whose predicate
# holds names the turn. Mechanical on purpose — a wedge is not a drift.
export type CauseRow = record<name: CauseName, when: CausePredicate>
export type CauseRows = list<CauseRow>

export def causes []: nothing -> CauseRows {
    [
        {name: 'a. wedge: stalled over 10 min before the cancel', when: {|row: Features| $row.stalled_min > 10.0 }}
        {name: 'b. quick stop: 5 steps or less', when: {|row: Features| $row.n <= 5 }}
        {name: 'c. long run: more than 50 steps', when: {|row: Features| $row.n > 50 }}
        {name: 'd. middle: 6 to 50 steps', when: {|row: Features| true }}
    ]
}

# The cause of one cancelled turn.
export def cause-of [row: Features]: nothing -> CauseName {
    let rows: CauseRows = (causes)
    $rows | where {|cause| do $cause.when $row } | first | get name
}

# The cancelled turns grouped by cause, with the steps each cause wasted.
export type CauseSummaryRow = record<turns: Count, avg_steps: Ratio, steps_wasted: Count, share_of_wasted_steps: Ratio, with_2plus_errors: Count, cause: CauseName>
export type CauseSummaryRows = list<CauseSummaryRow>

export def cause-table [rows: FeaturesRows]: nothing -> CauseSummaryRows {
    let killedRows: FeaturesRows = ($rows | where reason == cancelled)
    if ($killedRows | is-empty) { return [] }
    let wasted: Count = ($killedRows.n | math sum)
    $killedRows
    | upsert cause {|row| cause-of $row }
    | group-by --to-table cause
    | update items {|group|
        {
            turns: ($group.items | length)
            avg_steps: ($group.items.n | math avg | math round --precision 1)
            steps_wasted: ($group.items.n | math sum)
            share_of_wasted_steps: (((($group.items.n | math sum) / $wasted) * 100) | math round --precision 1)
            with_2plus_errors: ($group.items | where errs >= 2 | length)
        }
    }
    | rename cause items
    | update items {|group| $group.items | insert cause $group.cause }
    | get items
    | flatten
}

# Every sealed turn with its real steps and its features (only the turns
# that matched at least one step; dur_min is null where no duration exists).
export def replay-rows [seals: SealRows, steps: StepRows, requests: RequestRows]: nothing -> FeaturesRows {
    turns-of $seals
    | each {|turn|
        $turn
        | update steps {|t| $steps | where sid == $t.sid and t > $t.t0 and t <= $t.t1 }
    }
    | where {|turn| ($turn.steps | length) > 0 }
    | each {|turn| features-of $turn $requests }
}

# The share of a cancelled turn's base rate, 0.0 when nothing matched.
export def base-rate [killed: Count, matched: Count]: nothing -> Ratio {
    if $matched == 0 { 0.0 } else { $killed / $matched }
}

# Table A: where the cancel lands (the step count of the cancelled turns).
export type LandingRow = record<bucket: BucketName, cancelled: Count, share_pct: Ratio>
export type LandingRows = list<LandingRow>

export def cancel-landing [rows: FeaturesRows, killedN: Count]: nothing -> LandingRows {
    $rows | where reason == cancelled
    | upsert bucket {|row| bucket-of $row.n }
    | group-by --to-table bucket | update items {|group| $group.items | length } | rename bucket cancelled
    | upsert share_pct {|row| ((($row.cancelled / $killedN) * 100) | math round --precision 1) }
    | sort-by bucket
}
