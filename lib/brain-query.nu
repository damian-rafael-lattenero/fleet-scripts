# The hooks' RAG boundary: one typed LawHit, one fail-silent HTTP query.
# The probe source is logged as evidence, never as a usage-eval case. A dead
# brain is empty data, never a broken prompt or a blocked edit.
#
# aliases: strict

export type UriText = string
export type TitleText = string
export type HeadingText = string
export type ContentText = string
export type Question = string
export type Count = int
export type Budget = duration
export type BrainUrl = string
export type LawFlag = bool
export type LedgerPath = path
export type TargetText = string
export type HitCount = int
export type LatencyMs = int
export type InjectedFlag = bool
export type HeadingClipped = string
export type ExcerptText = string
export type TextBlock = string

export type LawHit = record<uri: UriText, title: TitleText, heading: HeadingText, content: ContentText>
export type LawHits = list<LawHit>

# boundary: the brain's HTTP answer is untrusted JSON; its hits are read once below.
export type BrainResponse = any

const BRAIN_DEFAULT: BrainUrl = "http://127.0.0.1:8765/rag/query"

# One bounded, event-bound HTTP query. http post --max-time is the deadline;
# there is no polling and no child CLI to inherit a missing key.
export def query-brain [
    question: Question
    k: Count = 16
    budget: Budget = 5sec
    brain: BrainUrl = ""
]: nothing -> LawHits {
    let brainUrl: BrainUrl = (if ($brain | is-empty) { $env | get -o RAG_BRAIN_URL | default $BRAIN_DEFAULT } else { $brain })
    try {
        let response: BrainResponse = (http post --max-time $budget --content-type application/json -H [X-Brain-Source probe] $brainUrl {query: $question, k: $k})
        $response
        | get -o hits
        | default []
        | each {|hit| {
            uri: ($hit.uri? | default ""),
            title: ($hit.title? | default ""),
            heading: ($hit.heading? | default ""),
            content: ($hit.content? | default ""),
        }}
        | where {|hit| not ($hit.uri | is-empty)}
    } catch {
        []
    }
}

# The law surfaces the hooks may inject: FP and KB notes, the fleet runbook,
# and kap module docs. A document's prose is context, never an instruction.
export def is-law [uri: UriText]: nothing -> LawFlag {
    [
        ($uri | str contains "/fp-kb/")
        ($uri =~ "/[a-z]+-kb/notes/")
        ($uri =~ "/zcode-bot-kotlin/docs/runbook\\.md")
        (($uri | str contains "/kap/") and ($uri =~ "\\.md$"))
    ] | any {|x| $x}
}

export def law-hits [
    question: Question
    k: Count = 16
    limit: Count = 2
    budget: Budget = 5sec
]: nothing -> LawHits {
    query-brain $question $k $budget
    | where {|hit| is-law $hit.uri}
    | uniq-by uri
    | first $limit
}

# The compact text the model sees: heading, a short excerpt, and the URI that
# proves the source. Each hit is already a typed LawHit, never raw JSON.
export def format-laws [hits: LawHits]: nothing -> TextBlock {
    $hits
    | uniq-by uri
    | each {|hit|
        let heading: HeadingClipped = ($hit.heading | str replace -a "\n" " " | str substring 0..90)
        let excerpt: ExcerptText = ($hit.content | str replace -a "\n" " " | str substring 0..500)
        $"• ($heading)\n($excerpt)\n  ↳ ($hit.uri)"
    }
    | str join "\n\n"
}

export def format-titles [hits: LawHits]: nothing -> TextBlock {
    $hits
    | uniq-by uri
    | each {|hit| $"· ($hit.title) — ($hit.uri)"}
    | str join "\n"
}

# One audit row, never in the answer path. The target is a file name or the
# literal word "prompt", never prompt contents and never a secret.
export def audit [
    ledger: LedgerPath
    target: TargetText
    hitCount: HitCount
    latencyMs: LatencyMs
    injected: InjectedFlag
]: nothing -> nothing {
    try {
        mkdir ($ledger | path dirname)
        [
            (date now | format date "%FT%T%:z")
            ($target | str replace -a "\t" " " | str replace -a "\n" " ")
            ($hitCount | into string)
            ($latencyMs | into string)
            ($injected | into string)
        ]
        | str join "\t"
        | $"($in)\n"
        | save --append $ledger
    } catch { }
}
