# rag-guard / design-guard transport laws: typed hits, a real timeout, and
# fail-silent degradation. The live corpus is proved separately; these tests
# never depend on it or on a key.
# covers: /Users/lattenero/Scripts/lib/brain-query.nu
use std/assert

const SELF: path = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join "lib/brain-query.nu")

type Fired = record<exit_code: int, stdout: string, stderr: string>

def fire [hook: path, payload: record]: nothing -> Fired {
    let res: record = (do { $payload | to json -r | ^$nu.current-exe --stdin $hook } | complete)
    {exit_code: $res.exit_code, stdout: $res.stdout, stderr: $res.stderr}
}

def main []: nothing -> nothing {
    assert (is-law "/Users/lattenero/Projects/fp-kb/notes/concurrency-reactive.md")
    assert (is-law "/Users/lattenero/Projects/nushell-kb/notes/typing-law.md")
    assert (is-law "/Users/lattenero/Projects/kotlin-kb/notes/canon-map.md")
    assert (is-law "/Users/lattenero/Projects/haskell-kb/notes/canon-map.md")
    assert (is-law "/Users/lattenero/Projects/theory-kb/notes/category.md")
    assert (is-law "/Users/lattenero/Projects/zcode-bot-kotlin/docs/runbook.md")
    assert (is-law "/Users/lattenero/Projects/kap/docs/modules/kap-resilience.md")
    assert (not (is-law "/Users/lattenero/Projects/agent-brain/README.md"))
    assert (not (is-law "/Users/lattenero/Projects/kap/src/main.kt"))
    assert (not (is-law "/Users/lattenero/Projects/nushell-kb/official/README.md"))

    let hits: list<LawHit> = [
        {uri: "/fp-kb/notes/event-bound-waits.md", title: "Waits", heading: "waits", content: "completion event"}
        {uri: "/nushell-kb/notes/typing-law.md", title: "Typing", heading: "types", content: "typed params"}
    ]
    let formatted: string = (format-laws $hits)
    assert ($formatted | str contains "/fp-kb/notes/event-bound-waits.md")
    assert ($formatted | str contains "completion event")
    assert ((format-titles $hits) | str contains "Waits")
    let firstHit: LawHit = ($hits | first)
    let dedupedTitles: string = (format-titles [$firstHit $firstHit])
    let dedupedLaws: string = (format-laws [$firstHit $firstHit])
    assert equal ($dedupedTitles | lines | length) 1
    assert equal ($dedupedLaws | split row "↳" | length) 2

    # A refused connection is a deterministic empty answer, with no timeout hang.
    let started: datetime = (date now)
    let none: list<LawHit> = (query-brain "anything" 2 100ms "http://127.0.0.1:1/rag/query")
    assert ($none | is-empty)
    assert ((((date now) - $started) / 1sec) < 1.0)

    let payload: record = {
        tool_name: "Write"
        tool_input: {
            file_path: "/Users/lattenero/Projects/agent-brain/core/src/main/kotlin/dev/lattenero/brain/rag/Probe.kt"
            content: "manual wait loop polling shared state"
        }
    }
    let traceRoot: string = (mktemp -d)
    with-env { RAG_BRAIN_URL: "http://127.0.0.1:1/rag/query", ZCODE_TRACE_ROOT: $traceRoot, ZCODE_TRACE: "1" } {
        let rag: Fired = (fire "/Users/lattenero/.zcode/hooks/rag-guard.nu" $payload)
        assert equal $rag.exit_code 0
        assert equal $rag.stdout ""
        let design: Fired = (fire "/Users/lattenero/.zcode/hooks/design-guard.nu" {
            hook_event_name: "UserPromptSubmit"
            prompt: "design the new retry schedule and circuit breaker module"
        })
        assert equal $design.exit_code 0
        assert ($design.stdout | str contains "🪜 DENOTATIONAL LADDER")
    }
    # The same two hooks leave a trace behind: the prompt anchor, the Ladder
    # that was really served, and rag-guard's honest silence (brain down).
    let events: list<string> = (glob ($traceRoot | path join 'sessions' '**' '*.json'))
    let bodies: list<string> = ($events | each {|file| open --raw $file })
    assert (($bodies | any {|b| $b | str contains '"kind":"prompt"'})) 'the prompt anchor is traced'
    assert (($bodies | any {|b| ($b | str contains '"hook":"design-guard"') and ($b | str contains 'DENOTATIONAL LADDER')})) 'the Ladder injection is traced with its text'
    assert (($bodies | any {|b| $b | str contains '"hook":"rag-guard"'})) 'rag-guard records silence or throttle'
    rm -rf $traceRoot
    print "rag-guard transport laws: all passed"
}
