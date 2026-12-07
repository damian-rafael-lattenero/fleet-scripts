# lib/brain-eval.nu — the pure core of brain-eval.nu: the evidence
# projection per surface, the score string, the failed-case row and the
# grading (recall@k, case-insensitive, xfail flips the verdict). The script
# keeps the curl/CLI calls and the log voice.
#
# aliases: strict

export type KindName = string
export type QueryText = string
export type ExpectText = string
export type XfailFlag = bool
export type OkFlag = bool
export type ScoreText = string
export type TopText = string
export type EvidenceText = string
export type Evidence = list<EvidenceText>
export type LowerText = string

# One eval case and one graded result row.
export type EvalCase = record<kind: KindName, q: QueryText, expect: ExpectText, xfail: XfailFlag>
export type CaseResult = record<q: QueryText, surface: KindName, ok: OkFlag, xfail: XfailFlag, score: ScoreText, top: TopText>
export type CaseResults = list<CaseResult>

# boundary: brain-eval's HTTP JSON is untrusted; each surface's list is read once below.
export type EvalPayload = any

# corpus rows answer titles, memory rows answer content; a missing list is
# an empty one (a zero-hit surface is an honest FAIL row, never a crash).
export def case-evidence [kind: KindName, parsed: EvalPayload]: nothing -> Evidence {
    if $kind == "corpus" {
        $parsed | get -o hits | default [] | each {|h| $h.title }
    } else {
        $parsed | get -o memories | default [] | each {|m| $m.content }
    }
}

# The score string: corpus top hit rounded to 3 decimals, memory "-"; a
# zero-hit corpus is "-" too.
export def case-score [kind: KindName, parsed: EvalPayload]: nothing -> ScoreText {
    if $kind != "corpus" { return "-" }
    let hits: EvalPayload = ($parsed | get -o hits | default [])
    if ($hits | is-empty) { "-" } else { ($hits | first | get score? | default 0 | math round --precision 3 | into string) }
}

# The transport-failure row: an unreachable surface is a FAIL, not a crash.
export def failed-case [c: EvalCase]: nothing -> CaseResult {
    {q: $c.q, surface: $c.kind, ok: false, xfail: false, score: "-", top: "FAILED"}
}

# recall@k: the expectation may sit in ANY returned row, case-insensitively
# (Nushell vs nushell — measured own bug). xfail rows pass when they fail.
# The expectation is a QUOTE, not a pattern: literal containment — regex
# metacharacters in prose ((ok/err), a+b) must match themselves, and an
# invalid pattern must never be able to flip a verdict (measured 29/11).
export def grade-case [c: EvalCase, evidence: Evidence, score: ScoreText]: nothing -> CaseResult {
    let expect_lower: LowerText = ($c.expect | str lowercase)
    let ok: OkFlag = ($evidence | any {|e| ($e | str lowercase | str contains $expect_lower) })
    let verdict: OkFlag = (if $c.xfail { not $ok } else { $ok })
    let top: TopText = (if ($evidence | is-empty) { "no hits" } else { ($evidence | first | str substring 0..59) })
    {q: $c.q, surface: $c.kind, ok: $verdict, xfail: $c.xfail, score: $score, top: $top}
}
