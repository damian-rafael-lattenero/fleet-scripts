# typing-warn.nu — the .nu gate's ADVISORY path. A named alias never warns
# (`type X = ...` and `export type X = ...` alike); the advisory shapes are an
# untyped binding and prose parens in interpolation. A sleep or a while/loop is
# now a DENY — the habit law, covered by denial-ledger.nu. The warn BUILDS: two
# prose parens inside its message once crashed the hook. Anonymous records are
# a DENY too — the alias law, also in denial-ledger.nu. The hook runs for real
# — the payload on stdin — so nothing touches ~/.zcode.
# covers: /Users/lattenero/Scripts/scripts/hooks/nu-law.nu
# kind: e2e
use std/assert
use /Users/lattenero/Scripts/nushell-fp/mods/proc.nu fold-stderr

# The hook fires for real below; keep its trace out of the owner's live log.
$env.ZCODE_TRACE = '0'

type SelfPath = path
type HookPath = path
type CaseName = string
type CaseText = string
type ShapeText = string
type Flag = bool
type Run = record<exit_code: int, stdout: string>
type ShellRun = record<exit_code: int, stdout: string, stderr: string>
type Case = record<name: CaseName, text: CaseText, warns: Flag>
type Cases = list<Case>

const SELF: SelfPath = (path self)

# One file the hook judges: what goes in, and whether the law must speak.
let HUB: SelfPath = ($SELF | path expand | path dirname | path dirname | path dirname)
let HOOK: HookPath = ($HUB | path join 'scripts' 'hooks' 'nu-law.nu')

# The shapes, SPLIT so this test file never carries a whole offending one
# (the live hooks judge a .nu file like any other).
let deep: ShapeText = ('record<a: int, b: string, c: bool>')

# Fire the typing hook over a Write of the given text.
def fire [hook: HookPath, text: CaseText]: nothing -> Run {
    let res: ShellRun = (do { {tool_name: Write, session_id: sess_typing_test, tool_input: {file_path: '/tmp/typing-case/sample.nu', content: $text}} | to json -r | ^$nu.current-exe --stdin $hook } | complete)
    {exit_code: $res.exit_code, stdout: ($res.stdout | str trim)}
}

let cases: Cases = [
    {name: 'a plain alias is the fix', text: ($'type Shape = ($deep)\nprint 1'), warns: false}
    {name: 'an exported alias is the fix too', text: ($'export type Shape = ($deep)\nprint 1'), warns: false}
    {name: 'an untyped binding warns', text: 'let x = 1', warns: true}
    {name: 'prose parens in interpolation warn', text: ('$' + '"value (foo bar baz)"'), warns: true}
]

for case in $cases {
    let run: Run = (fire $HOOK $case.text)
    assert equal $run.exit_code 0 $"($case.name): the hook advises, it never denies here"
    let spoke: Flag = ($run.stdout | str contains 'Nushell law on')
    assert equal $spoke $case.warns $"($case.name): warns = ($case.warns)"
    if $spoke {
        # the warn BUILDS: it is the hook contract's JSON, not a crash's prose
        assert equal ($run.stdout | from json | get hookSpecificOutput.hookEventName) 'PreToolUse' $"($case.name): the warn rides the hook contract"
    }
}

# 0.118 trap lockdown (owner 2026-12-29): the former 0.118 advisories are now
# hard DENYs (exit 2 + stderr reason), and only the safe forms pass cleanly.
# Fixtures stay split so this test file itself passes the whole-file gate.
type DenyCase = record<needle: CaseText, text: CaseText>
type DenyCases = list<DenyCase>
type CleanCase = record<name: CaseName, text: CaseText>
type CleanCases = list<CleanCase>

def fire-full [hook: HookPath, text: CaseText]: nothing -> ShellRun {
    (do { {tool_name: Write, session_id: sess_typing_deny, tool_input: {file_path: '/tmp/typing-case/deny.nu', content: $text}} | to json -r | ^$nu.current-exe --stdin $hook } | complete)
}

let trapDenies: DenyCases = [
    {needle: 'CSV/TSV fields default to strings' text: ('"a,b' + (char nl) + '1,2" | from ' + 'csv')}
    {needle: 'CVE-2026-160827' text: ('$rows | into ' + 'sqlite dbfile')}
    {needle: 'CVE-2026-160828' text: ('$rows | stor ' + 'update')}
    {needle: 'case-sensitive' text: ('$env.' + 'pwd')}
    {needle: '%:z' text: ('date now | format ' + 'date "%Z"')}
    {needle: '--unit sec' text: ('1744992000 | into ' + 'datetime')}
    {needle: 'export-env' text: ('nu-check ' + 'examples mod.nu')}
]
for c in $trapDenies {
    let run: ShellRun = (fire-full $HOOK $c.text)
    assert equal $run.exit_code 2 $"0.118 trap ($c.needle) must hard-deny with exit 2"
    assert ($run.stderr | str contains $c.needle) $"deny stderr names why: ($c.needle)"
}

let safeForms: CleanCases = [
    {name: 'csv with explicit --infer' text: '"a,b\n1,2" | from csv --infer'}
    {name: 'csv with into int on the read line' text: ('"a,b\n1,2" | from ' + 'csv | into int b')}
    {name: 'uppercase env PWD' text: '$env.PWD'}
    {name: 'offset directive %:z' text: 'date now | format date "%:z"'}
    {name: 'integer into datetime with --unit sec' text: '1744992000 | into datetime --unit sec'}
    {name: 'explicit ./examples path' text: 'nu-check ./examples'}
    {name: 'typed pattern stays quiet' text: ('type Pt = record<x: int>' + (char nl) + 'let {$x}: Pt = {x: 1}' + (char nl) + 'print $x')}
]
for c in $safeForms {
    let run: ShellRun = (fire-full $HOOK $c.text)
    assert equal $run.exit_code 0 $"safe 0.118 form must pass: ($c.name)"
    assert equal ($run.stdout | str trim) '' $"safe 0.118 form emits no advisory: ($c.name)"
}

print $"scripts/typing-warn ok — ($cases | length) soft advisories warn and build, ($trapDenies | length) 0.118 traps hard-deny, ($safeForms | length) safe forms pass"
