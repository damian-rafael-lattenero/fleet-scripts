# test_brain_gaps.nu — the pure-core proofs for lib/brain-gaps.nu: the
# actionable filter (unanswerable/unclassified stay out), the cause ranking
# (corpus_gap first), the doctor's own 1-based numbering preserved, and the
# empty and missing shapes answering honestly.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/brain-gaps.nu *

# 1. filter + ranking: an unanswerable and an unclassified case stay out; a
#    stale_chunk listed BEFORE a corpus_gap ranks AFTER it; n keeps the
#    doctor's index (3 is the corpus_gap in this report).
let report: DoctorReport = {
    windowDays: 7
    gradedTotal: 10
    failedTotal: 5
    cases: [
        {query: "unanswerable q", cause: "unanswerable", proposal: "x"}
        {query: "stale q", cause: "stale_chunk", targetUri: "a.md", proposal: "refresh a"}
        {query: "gap q", cause: "corpus_gap", proposal: "write the note"}
        {query: "odd q", cause: "unclassified", proposal: "x"}
    ]
}
let rows: GapRows = (actionable-rows $report)
assert equal ($rows | length) 2
assert equal $rows.0.n 3
assert equal $rows.0.cause "corpus_gap"
assert equal $rows.0.query "gap q"
assert equal $rows.1.n 2
assert equal $rows.1.cause "stale_chunk"
assert equal $rows.1.target "a.md"

# 2. a case with no proposal falls back to its evidence; no target is "".
let fallback: DoctorReport = {cases: [{query: "e q", cause: "law_gap", evidence: "judge failed: x"}]}
assert equal (actionable-rows $fallback).0.proposal "judge failed: x"
assert equal (actionable-rows $fallback).0.target ""

# 3. empty and shape-less reports answer empty, never crash.
assert equal (actionable-rows {cases: []}) []
assert equal (actionable-rows {}) []
