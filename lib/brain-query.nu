# The hooks' RAG boundary: one typed LawHit, one fail-silent HTTP query.
# The probe source is logged as evidence, never as a usage-eval case. A dead
# brain is empty data, never a broken prompt or a blocked edit.

export type LawHit = record<uri: string, title: string, heading: string, content: string>

const BRAIN_DEFAULT: string = "http://127.0.0.1:8765/rag/query"

# One bounded, event-bound HTTP query. http post --max-time is the deadline;
# there is no polling and no child CLI to inherit a missing key.
export def query-brain [
    question: string
    k: int = 16
    budget: duration = 5sec
    brain: string = ""
]: nothing -> list<LawHit> {
    let brainUrl: string = (if ($brain | is-empty) { $env | get -o RAG_BRAIN_URL | default $BRAIN_DEFAULT } else { $brain })
    try {
        let response: record = (http post --max-time $budget --content-type application/json -H [X-Brain-Source probe] $brainUrl {query: $question, k: $k})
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
export def is-law [uri: string]: nothing -> bool {
    [
        ($uri | str contains "/fp-kb/")
        ($uri =~ "/[a-z]+-kb/notes/")
        ($uri =~ "/zcode-bot-kotlin/docs/runbook\\.md")
        (($uri | str contains "/kap/") and ($uri =~ "\\.md$"))
    ] | any {|x| $x}
}

export def law-hits [
    question: string
    k: int = 16
    limit: int = 2
    budget: duration = 5sec
]: nothing -> list<LawHit> {
    query-brain $question $k $budget
    | where {|hit| is-law $hit.uri}
    | uniq-by uri
    | first $limit
}

# The compact text the model sees: heading, a short excerpt, and the URI that
# proves the source. Each hit is already a typed LawHit, never raw JSON.
export def format-laws [hits: list<LawHit>]: nothing -> string {
    $hits
    | uniq-by uri
    | each {|hit|
        let heading: string = ($hit.heading | str replace -a "\n" " " | str substring 0..90)
        let excerpt: string = ($hit.content | str replace -a "\n" " " | str substring 0..500)
        $"• ($heading)\n($excerpt)\n  ↳ ($hit.uri)"
    }
    | str join "\n\n"
}

export def format-titles [hits: list<LawHit>]: nothing -> string {
    $hits
    | uniq-by uri
    | each {|hit| $"· ($hit.title) — ($hit.uri)"}
    | str join "\n"
}

# One audit row, never in the answer path. The target is a file name or the
# literal word "prompt", never prompt contents and never a secret.
export def audit [
    ledger: path
    target: string
    hitCount: int
    latencyMs: int
    injected: bool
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
