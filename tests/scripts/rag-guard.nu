# rag-guard / design-guard transport laws: typed hits, a real timeout, and
# fail-silent degradation. The live corpus is proved separately; these tests
# never depend on it or on a key.
# covers: /Users/lattenero/Scripts/lib/brain-query.nu
# kind: unit
# kind: e2e
use std/assert

type SelfPath = path
type Fired = record<exit_code: int, stdout: string, stderr: string>
type HookPath = path
type Text = string
type LawHitRow = record<uri: string, title: string, heading: string, content: string>
type LawHits = list<LawHitRow>
type Instant = datetime
type TmpDir = path
type EventPaths = list<path>
type Bodies = list<Text>
type ToolInput = record<file_path: string, content: string>
type WritePayload = record<tool_name: string, tool_input: ToolInput>
type PromptPayload = record<hook_event_name: string, prompt: string>
type AnyHookPayload = oneof<WritePayload, PromptPayload>

const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join "lib/brain-query.nu")

def fire [hook: HookPath, payload: AnyHookPayload]: nothing -> Fired {
    let res: Fired = (do { $payload | to json -r | ^$nu.current-exe --stdin $hook } | complete)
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

    let hits: LawHits = [
        {uri: "/fp-kb/notes/event-bound-waits.md", title: "Waits", heading: "waits", content: "completion event"}
        {uri: "/nushell-kb/notes/typing-law.md", title: "Typing", heading: "types", content: "typed params"}
    ]
    let formatted: Text = (format-laws $hits)
    assert ($formatted | str contains "/fp-kb/notes/event-bound-waits.md")
    assert ($formatted | str contains "completion event")
    assert ((format-titles $hits) | str contains "Waits")
    let firstHit: LawHitRow = ($hits | first)
    let dedupedTitles: Text = (format-titles [$firstHit $firstHit])
    let dedupedLaws: Text = (format-laws [$firstHit $firstHit])
    assert equal ($dedupedTitles | lines | length) 1
    assert equal ($dedupedLaws | split row "↳" | length) 2

    # A refused connection is a deterministic empty answer, with no timeout hang.
    let started: Instant = (date now)
    let none: LawHits = (query-brain "anything" 2 100ms "http://127.0.0.1:1/rag/query")
    assert ($none | is-empty)
    assert ((((date now) - $started) / 1sec) < 1.0)

    let payload: WritePayload = {
        tool_name: "Write"
        tool_input: {
            file_path: "/Users/lattenero/Projects/agent-brain/core/src/main/kotlin/dev/lattenero/brain/rag/Probe.kt"
            content: "manual wait loop polling shared state"
        }
    }
    let traceRoot: TmpDir = (mktemp -d)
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
    let events: EventPaths = (glob ($traceRoot | path join 'sessions' '**' '*.json'))
    let bodies: Bodies = ($events | each {|file| open --raw $file })
    assert (($bodies | any {|b| $b | str contains '"kind":"prompt"'})) 'the prompt anchor is traced'
    assert (($bodies | any {|b| ($b | str contains '"hook":"design-guard"') and ($b | str contains 'DENOTATIONAL LADDER')})) 'the Ladder injection is traced with its text'
    assert (($bodies | any {|b| $b | str contains '"hook":"rag-guard"'})) 'rag-guard records silence or throttle'
    rm -rf $traceRoot
    print "rag-guard transport laws: all passed"
}
