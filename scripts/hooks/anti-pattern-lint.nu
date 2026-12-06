#!/opt/homebrew/bin/nu
# anti-pattern-lint.nu — PreToolUse(Edit|Write) on .nu files: the MECHANICAL
# half of the giant-linter vision (owner 21/11: detect anti-patterns AT
# writing time, and the rag-guard retrieval serves the matching laws BEFORE
# writing — the two halves of one linter over the same law corpus).
#
# The two-layer split (the rag-guard hook is the OTHER half):
#   - rag-guard  = retrieval: the matching laws reach the model BEFORE writing
#   - THIS hook  = deterministic greps: the mechanically-detectable
#                  anti-patterns are DENIED here, with the law citation
#
# Lint runs on the text being WRITTEN (Edit: new_string; Write: content) —
# the existing file's old patterns are not this write's fault. Laws lints:
#   1. orphaned branch: a line starting with else/or/and (parse error family)
#   2. dispatch chain: 3+ `} else if` arms → the mode-table recipe
#   3. `last 1` → returns a list; the value form is `| last`
#   4. `str downcase` → deprecated, `str lowercase`
#   5. `(let ...)` → parse error (mirrors the Bash-side law)
# Deny = exit 2 + stderr citing the anti-patterns-law entry. Never silent.

const DENIALS: path = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: the lint's denies and warnings are decisions; the prompt
# timeline carries the rule id and the exact teaching text.
const SELF: path = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')
# the deadline law's one home (absolute: hooks live-link out of
# ~/.zcode/hooks, a relative use resolves against the deployed path)
use /Users/lattenero/Scripts/nushell-fp/mods/async.nu run-capped
# The AST leg's deadline (the event-bound law): a wedged node must never
# block a write past this bound — the regex fallback covers the AST-down case.
const AST_BUDGET: duration = 5sec

# The denial ledger: ONE tab-separated line per deny (ts, session, hook, rule,
# language, target), written right before the deny. It never moves the
# verdict: a failed write is dropped and the deny goes out unchanged.
def log-denial [log: path, sid: string, hook: string, rule: string, language: string, target: string]: nothing -> nothing {
    try {
        mkdir ($log | path dirname)
        [(date now | format date '%FT%T%:z') $sid $hook $rule $language ($target | str replace -a "\t" ' ' | str replace -a "\n" ' ' | str replace -a "\r" ' ' | str substring 0..119)]
        | str join "\t"
        | $"($in)\n"
        | save --append $log
    } catch { }
}

# Only these rules run; each carries its law citation + the Semgrep-style
# severity (HIGH denies the write, MEDIUM/LOW warn and let it through).
const RULES: list<record> = [
    {
        id: "orphaned-branch"
        severity: "HIGH"
        pattern: '(?m)^\s*(else\b|or\b|and\b)'
        msg: "anti-pattern orphaned-branch (law entry 1+2): a line starting with else/or/and parses as a COMMAND. Glue it: `} else {` — or restructure into the mode table."
    }
    {
        id: "dispatch-chain"
        severity: "HIGH"
        pattern: '\}\s*else if\b'
        minHits: 2
        msg: "anti-pattern dispatch-chain (law entry 1): 3+ arms is a dispatch chain — the chain must DIE, not relocate. Classify the flags once into a mode record (the priority-ordered predicate table picks the winner) and dispatch via a table of closures. Reference: ~/Scripts/brain.nu pick-mode + dispatch-table."
    }
    {
        id: "paren-let"
        severity: "HIGH"
        pattern: '\(\s*let\b'
        msg: "paren-wrapped let: `let` is a statement — `(let x = ...)` is always a parse error. Keep let top-level; the second binding means a .nu script file."
    }
    {
        id: "last-one"
        severity: "MEDIUM"
        pattern: '\|\s*last\s+1\b'
        msg: "nu trap `last 1`: it returns a LIST, not the element. The value form is `| last`."
    }
    {
        id: "downcase"
        severity: "LOW"
        pattern: 'str downcase'
        msg: "deprecated `str downcase` — use `str lowercase`."
    }
]

def main [--log: path = $DENIALS]: string -> nothing {
    let payload: record = ($in | from json)
    let tool: string = ($payload | get -o tool_name | default '')
    if not ($tool in ["Edit" "Write"]) { exit 0 }
    let input: record = ($payload | get -o tool_input | default {})
    let path: string = ($input | get -o file_path | default '')
    if not ($path | str lowercase | str ends-with '.nu') { exit 0 }
    # Edit lints the INCOMING text (new_string); Write lints the whole content.
    let text: string = (if $tool == "Edit" {
        $input | get -o new_string | default ''
    } else {
        $input | get -o content | default ''
    })
    if ($text | is-empty) { exit 0 }
    let sid: string = ($payload | get -o session_id | default '')
    let lang: string = ($path | str lowercase | path parse | get extension)

    # THE AST LAYER (the 22/11 plan's upgrade — tree-sitter-nu via
    # web-tree-sitter, zero native deps): the else-if chain detected at
    # SYNTAX level. A ctrl_if whose `else if` is an ERROR child IS the
    # chain — even ONE is the violation (the mode-table law never waits
    # for three arms; the regex rule below keeps minHits 2 as the
    # fallback when node/wasm are missing). Fragment-safe: a partial Edit
    # payload parses as ERROR nodes everywhere, but only a real else-if
    # produces the ctrl_if+ERROR signature.
    # node rides the MISE SHIM at an ABSOLUTE path: the hook's env is the
    # app's, whose PATH may not carry the shims (the 22/11 drill — the AST
    # layer silently skipped with `which node` empty)
    let nodeBin: string = (if ('/Users/lattenero/.local/share/mise/shims/node' | path exists) {
        '/Users/lattenero/.local/share/mise/shims/node'
    } else if (which node | is-not-empty) {
        'node'
    } else { '' })
    if not ($nodeBin | is-empty) {
        let astFile: string = ($"/tmp/nu-ast-($nu.pid).nu")
        $text | save -f $astFile
        # The AST leg under a REAL deadline (the event-bound law): the child
        # job blocks on node and mails the complete record under a per-call
        # tag; on expiry the job is killed and the regex fallback below
        # covers the AST-down case (a wedged node used to block every .nu
        # write past any bound — measured 29/11).
        let tag: int = (random int 1..100000)
        let id: int = (job spawn --description 'anti-pattern-lint ast' {
            do { ^$nodeBin $"($env.HOME)/.zcode/hooks/ast/ast-nu.mjs" $astFile } | complete | job send 0 --tag $tag
        })
        let ast: record = (try { job recv --tag $tag --timeout $AST_BUDGET } catch {
            job kill $id
            { exit_code: 124, stdout: '', stderr: 'deadline exceeded' }
        })
        ^rm -f $astFile
        let astChains: list<any> = (if $ast.exit_code == 0 {
            do { $ast.stdout | from json } | get -o chains | default []
        } else { [] })
        if not ($astChains | is-empty) {
            let lines: string = ($astChains | each {|c| $"  line ($c.line): ($c.text)" } | str join (char nl))
            log-denial $log $sid 'anti-pattern-lint' 'dispatch-chain' $lang $path
            let text: string = $"⛔ anti-pattern dispatch-chain · AST · law entry 1 — the else-if chain is REAL SYNTAX, the chain must DIE not relocate. Classify once into a mode record + dispatch via a table of closures, the brain.nu pick-mode pattern:\n($lines)"
            trace-event $sid 'anti-pattern-lint' 'deny' $path --tool $tool --failed --text $text
            print -e $text
            exit 2
        }
    }

    # HIGH severity denies (exit 2, the model fixes before the write lands);
    # MEDIUM/LOW warn on stderr and let the write through (visible in the
    # transcript). HIGH rules sort first (alphabetical asc: HIGH < LOW <
    # MEDIUM) so the deny wins immediately. minHits gates the count rules
    # (one else-if = 2 legit arms; two = the chain).
    mut warnings: list<string> = []
    for rule in ($RULES | sort-by severity) {
        let hits: int = ($text | parse -r $rule.pattern | length)
        if $hits >= ($rule.minHits? | default 1) {
            let count: string = ($hits | into string)
            let line: string = $"anti-pattern-lint · ($rule.id) · ($rule.severity) · ($count) hit\(s\) — ($rule.msg)"
            if $rule.severity == "HIGH" {
                log-denial $log $sid 'anti-pattern-lint' $rule.id $lang $path
                let text: string = $"⛔ ($line)"
                trace-event $sid 'anti-pattern-lint' 'deny' $path --tool $tool --failed --text $text
                print -e $text
                exit 2
            } else {
                $warnings = ($warnings | append $line)
            }
        }
    }
    if not ($warnings | is-empty) {
        let warningText: string = ($warnings | str join (char nl))
        trace-event $sid 'anti-pattern-lint' 'warn' $path --tool $tool --chars ($warningText | str length) --text $warningText
    }
    for w in $warnings { print -e $"⚠️ ($w)" }
    exit 0
}
