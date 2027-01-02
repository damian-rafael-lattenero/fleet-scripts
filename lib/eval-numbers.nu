# eval-numbers.nu core — the plan's three numbers as eval-ledger rows (U22).
# The edge queries the sources (session store, daemon log, denial ledger),
# computes through lib/brain-baseline.nu's pure cores, and POSTs each row to
# the brain's /eval/record — the ledger keeps ONE writer, the brain. Everything
# here answers from its arguments alone.
#
# aliases: strict

use ./brain-baseline.nu [MaybeRatio]

export type LangName = string
export type LangNames = list<LangName>
export type WeekText = string
export type DayText = string
export type Count = int
export type Ratio = float
export type GateRatio = float
export type SuiteName = string
export type MetricKind = string
export type AxisName = string
export type ModelName = string
export type ProviderName = string
export type OkFlag = bool
export type DefinitionText = string
export type RumboReason = string

# denials_per_1000_writes is MaybeRatio because brain-baseline.per-1000 returns
# null when denials > 0 with 0 writes. Typing it float crashed the 2026-12-29
# nightly: cells: CellRows checked the WHOLE unfiltered grid (every week/lang),
# so one 0-write cell with denials in W53 failed cant_convert before the week
# filter ever ran.

# The week's language facts ride in the detail so the ledger keeps the definitions.
export type LangDetail = record<week: WeekText, monday: DayText, lang: LangName, writes: Count, oracle_runs: Count, oracle_fails: Count, law_denials: Count, denials_per_1000_writes: MaybeRatio, definition: DefinitionText>

# The rumbo population's facts.
export type RumboDetail = record<matched: Count, cancelled: Count, success: Count, cancels_per_100: Ratio, wasted_steps_pct: Ratio, definition: DefinitionText>
export type MetricDetail = oneof<LangDetail, RumboDetail>

# One eval-ledger row: the StoredRun shape /eval/record takes. runId is
# omitted so the brain generates it; the metric has no model — the fields are
# honest placeholders the ledger's NOT NULL columns demand.
export type MetricRun = record<suite: SuiteName, kind: MetricKind, axis: AxisName, model: ModelName, provider: ProviderName, passed: Count, total: Count, gate: GateRatio, ok: OkFlag, detail: MetricDetail>
export type MetricRuns = list<MetricRun>

# One cell of the language-week grid (lib/brain-baseline.nu's Cell).
export type CellRow = record<week: WeekText, monday: DayText, lang: LangName, writes: Count, oracle_runs: Count, oracle_fails: Count, law_denials: Count, denials_per_1000_writes: MaybeRatio>
export type CellRows = list<CellRow>

# One sealed turn, as the rumbo population reads it.
export type RumboRow = record<n: Count, reason: RumboReason>
export type RumboRows = list<RumboRow>

# The languages the plan tracks (TypeScript stays out — plan §1; Go joined
# 2027-01-02 after its go-recall baseline went green).
export const TRACKED: LangNames = [nu kt hs go]

# The plan's number: ≤ 5% first-try oracle failure (plan §7).
export const FIRST_PASS_GATE: GateRatio = 0.95

# The first-pass rows: one per tracked language whose week had oracle runs.
# passed = clean oracle runs; ok = the share clears the 5% gate. A language
# with no oracle runs is skipped — nothing to measure is not zero. The week's
# language facts ride in detail so the ledger keeps the definitions.
export def first-pass-rows [cells: CellRows, week: WeekText]: nothing -> MetricRuns {
    $cells
    | where {|c| ($c.lang in $TRACKED) and ($c.week == $week) and ($c.oracle_runs > 0) }
    | each {|c|
        let total: Count = $c.oracle_runs
        let passed: Count = ($total - $c.oracle_fails)
        {
            suite: $"first-pass-($c.lang)"
            kind: 'metric'
            axis: 'fleet'
            model: 'n/a'
            provider: 'fleet-scripts'
            passed: $passed
            total: $total
            gate: $FIRST_PASS_GATE
            ok: (($passed / $total) >= $FIRST_PASS_GATE)
            detail: {
                week: $week
                monday: $c.monday
                lang: $c.lang
                writes: $c.writes
                oracle_runs: $total
                oracle_fails: $c.oracle_fails
                law_denials: $c.law_denials
                denials_per_1000_writes: $c.denials_per_1000_writes
                definition: 'first-pass = oracle runs without a failure marker / all oracle runs, one ISO week; the failure markers ride lib/brain-baseline.nu MARKERS'
            }
        }
    }
}

# The rumbo row: the cancel replay's population. passed = the turns that were
# NOT cancelled, total = the turns matched to real steps — so total - passed
# reads as the cancels. gate 0.0: the plan says "a la baja"; the target number
# is the owner's call, until then the row is informational (ok = true).
export def rumbo-row [rows: RumboRows]: nothing -> MetricRun {
    let matched: Count = ($rows | length)
    let killed: RumboRows = ($rows | where reason == cancelled)
    let cancelled: Count = ($killed | length)
    let allSteps: Count = (if $matched == 0 { 0 } else { $rows | get n | math sum })
    let wasted: Count = (if $cancelled == 0 { 0 } else { $killed | get n | math sum })
    let per100: Ratio = (if $matched == 0 {
        0.0
    } else {
        ((($cancelled * 100.0 / $matched) * 10.0 | math round) / 10.0)
    })
    let wastedPct: Ratio = (if $allSteps == 0 {
        0.0
    } else {
        ((($wasted * 100.0 / $allSteps) * 10.0 | math round) / 10.0)
    })
    {
        suite: 'rumbo'
        kind: 'metric'
        axis: 'fleet'
        model: 'n/a'
        provider: 'fleet-scripts'
        passed: ($matched - $cancelled)
        total: $matched
        gate: 0.0
        ok: true
        detail: {
            matched: $matched
            cancelled: $cancelled
            success: ($matched - $cancelled)
            cancels_per_100: $per100
            wasted_steps_pct: $wastedPct
            definition: 'cancels per 100 sealed turns matched to real steps; wasted_steps_pct = the share of all tool steps spent inside cancelled turns; the plan says "a la baja" — the target number is the owner call'
        }
    }
}
