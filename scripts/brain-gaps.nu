#!/opt/homebrew/bin/nu
# brain-gaps.nu — the corpus gap ledger's face: the latest corpus-doctor run's
# ACTIONABLE proposals as one table, without a Telegram round-trip. The weekly
# doctor (scripts/brain-doctor.nu) judge-classifies the usage log's graded
# failures and self-archives latest-doctor.json in the repo; this verb reads
# that artifact and never spends a judge call.
#
# READ-ONLY, by the doctor's own law: it proposes, the owner (or an agent
# session) writes. `fleet brain-doctor --apply N` forces one proposal — the
# index N here is that same 1-based case number.
#
#   fleet brain-gaps            the actionable rows, ranked: corpus_gap first
#   fleet brain-gaps --json     the same rows as a record (the phone's leg)
#
# aliases: strict
use ../lib/brain-gaps.nu *

export type ArtifactPath = path
export type GapRows = list<GapRow>
export type FailedCount = int
export type GradedCount = int

# boundary: another repo's latest-doctor.json is untrusted JSON; only failedTotal, gradedTotal, windowDays and the cases are read, and the rows are parsed once by the lib.
export type DoctorReport = any

const ARTIFACT: ArtifactPath = "/Users/lattenero/Projects/agent-brain/evals/artifacts/latest-doctor.json"

def main [--json]: nothing -> nothing {
    if not ($ARTIFACT | path exists) {
        print -e $"brain-gaps: no ($ARTIFACT) — run `fleet brain-doctor` first"
        exit 2
    }
    let report: DoctorReport = (open $ARTIFACT)
    let rows: GapRows = (actionable-rows $report)
    if $json {
        print ($rows | to json)
        return
    }
    let failed: FailedCount = ($report.failedTotal? | default 0)
    let graded: GradedCount = ($report.gradedTotal? | default 0)
    print $"corpus gaps — ($failed) failures / ($graded) graded in the ($report.windowDays? | default 7)d window"
    if ($rows | is-empty) {
        print "no actionable proposal — every diagnosed failure was unanswerable or unclassified"
        return
    }
    $rows | table -w 110
    print ""
    print "apply one: `fleet brain-doctor --apply <n>` (1-based, the n column; the live run renumbers, so check first)"
}
