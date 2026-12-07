# lib/brain-gaps.nu — the gap ledger's pure core: the corpus doctor's report
# record -> the ACTIONABLE rows, ranked by cause (corpus_gap first), each
# keeping the doctor's own 1-based case number (`brain-doctor --apply` takes
# exactly that n; a live re-run renumbers, so the caller checks first).
# `unanswerable` and `unclassified` stay in the doctor's report — they are
# findings, not gaps to fill.
#
# aliases: strict

export type CauseName = string
export type Causes = list<CauseName>
export type CaseNumber = int
export type QueryText = string
export type RefText = string
export type ProposalText = string

# The actionable causes, in the order the ledger ranks them.
export const ACTIONABLE: Causes = ["corpus_gap", "law_gap", "phrasing_mismatch", "stale_chunk"]

# The rank of each actionable cause: corpus_gap first.
export type Rank = int
export type RankMap = record<corpus_gap: Rank, law_gap: Rank, phrasing_mismatch: Rank, stale_chunk: Rank>
export const RANK: RankMap = {corpus_gap: 0, law_gap: 1, phrasing_mismatch: 2, stale_chunk: 3}

# One actionable row per doctor case: n, cause, query, target, proposal.
export type GapRow = record<n: CaseNumber, cause: CauseName, query: QueryText, target: RefText, proposal: ProposalText>
export type GapRows = list<GapRow>

# boundary: the brain-doctor report is untrusted JSON; every case field is read once below.
export type DoctorReport = any

export def actionable-rows [report: DoctorReport]: nothing -> GapRows {
    $report.cases? | default [] | enumerate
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
