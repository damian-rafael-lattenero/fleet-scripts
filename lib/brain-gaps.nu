# lib/brain-gaps.nu — the gap ledger's pure core: the corpus doctor's report
# record -> the ACTIONABLE rows, ranked by cause (corpus_gap first), each
# keeping the doctor's own 1-based case number (`brain-doctor --apply` takes
# exactly that n; a live re-run renumbers, so the caller checks first).
# `unanswerable` and `unclassified` stay in the doctor's report — they are
# findings, not gaps to fill.

export const ACTIONABLE: list<string> = ["corpus_gap", "law_gap", "phrasing_mismatch", "stale_chunk"]
export const RANK: record = {corpus_gap: 0, law_gap: 1, phrasing_mismatch: 2, stale_chunk: 3}

# One actionable row per doctor case: n, cause, query, target, proposal.
export type GapRow = record<n: int, cause: string, query: string, target: string, proposal: string>

export def actionable-rows [report: record]: nothing -> list<GapRow> {
    let cases: list<record> = ($report.cases? | default [])
    $cases
    | enumerate
    | where {|row| ($row.item.cause? | default "") in $ACTIONABLE }
    | each {|row|
        {
            n: ($row.index + 1)
            cause: $row.item.cause
            rank: ($RANK | get $row.item.cause)
            query: $row.item.query
            target: ($row.item.targetUri? | default "")
            proposal: ($row.item.proposal? | default $row.item.evidence? | default "")
        }
    }
    | sort-by rank n
    | reject rank
    | select n cause query target proposal
}
