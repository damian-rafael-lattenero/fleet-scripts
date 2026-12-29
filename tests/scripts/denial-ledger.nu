# denial-ledger.nu — the three denying hooks append ONE ledger line per deny
# (ts, session, hook, rule, language, target), and the deny never depends on
# the ledger: with the log path unwritable the hook still exits 2 with the
# same stderr. The hooks run for real — the payload on stdin, the ledger
# redirected with --log — so nothing touches ~/.zcode.
# covers: /Users/lattenero/Scripts/scripts/hooks/nu-law.nu
# covers: /Users/lattenero/Scripts/scripts/hooks/nushell-law.nu
# kind: e2e
use std/assert
use /Users/lattenero/Scripts/nushell-fp/mods/proc.nu fold-stderr

# The hooks fire for real below; keep their trace out of the owner's live log.
$env.ZCODE_TRACE = '0'

type SelfPath = path
type HubPath = path
type TmpDir = path
type HookPath = path
type LogPath = path
type SessionId = string
type FixturePath = string
type HookName = string
type NameText = string
type RuleName = string
type Language = string
type TargetText = string
type MessageText = string
type ToolName = string
type BodyText = string
type CommandText = string
type LongText = string
type Line = string
type Lines = list<Line>
type Fields = list<string>
type Count = int
type ScriptText = string
type ShellRun = record<exit_code: int, stdout: string, stderr: string>

# boundary: hook stdin payloads are JSON built by this test and parsed by the hook.
type HookPayload = any

# boundary: the allow's stdout is JSON; updatedInput.command is read from it.
type AllowAnswer = any

const SELF: SelfPath = (path self)
const SID: SessionId = 'ses_ledger_test'
const FILE: FixturePath = '/tmp/ledger-case/sample.nu'

let HUB: HubPath = ($SELF | path expand | path dirname | path dirname | path dirname)

# The Edit payloads below target a real file: the whole-file law reads the
# current source before judging an Edit, so a missing fixture would fail as
# unreadable instead of exercising the intended rule.
try { mkdir ($FILE | path dirname) } catch { }
'print 0' | save -f $FILE

# One denial a hook must make: what goes in, and what must come out.
type Case = record<name: NameText, hook: HookName, payload: HookPayload, rule: RuleName, language: Language, target: TargetText, says: MessageText>
type Cases = list<Case>

# One call a hook must let through.
type Clean = record<name: NameText, hook: HookName, payload: HookPayload>
type Cleans = list<Clean>

# One fired hook: the verdict, the reason and the allow's stdout (the
# inline-transform's updatedInput rides it).
type Fired = record<exit_code: int, stderr: string, stdout: string>

# An Edit/Write payload for a .nu file. The Edit replaces the fixture's body,
# so the prospective whole file is exactly the offending fragment.
def write-payload [tool: ToolName, text: BodyText]: nothing -> HookPayload {
    {tool_name: $tool, session_id: $SID, tool_input: {file_path: $FILE, old_string: 'print 0', new_string: $text, content: $text}}
}

# A Bash payload for the shell hook.
def bash-payload [command: CommandText]: nothing -> HookPayload {
    {tool_name: 'Bash', session_id: $SID, tool_input: {command: $command}}
}

# Fire one hook for real: the payload on stdin, the ledger redirected.
def fire [hook: HookPath, payload: HookPayload, log: LogPath]: nothing -> Fired {
    let res: ShellRun = (do { $payload | to json -r | ^$nu.current-exe --stdin $hook --log $log } | complete)
    {exit_code: $res.exit_code, stderr: (fold-stderr $res), stdout: $res.stdout}
}

# The ledger's lines; an absent ledger is an empty one.
def ledger-lines [log: LogPath]: nothing -> Lines {
    if ($log | path exists) {
        open --raw $log | lines | where {|l| not ($l | is-empty) }
    } else {
        []
    }
}

# The fields of the ledger's last line.
def last-fields [log: LogPath]: nothing -> Fields {
    ledger-lines $log | last | split column "\t" | first | values
}

# The offending fragments, SPLIT so this test file never carries one whole
# (the live hooks judge a .nu file like any other).
let longZ: LongText = ('z' | fill --width 200 --character 'z')
let longCommand: LongText = ('fleet deploy-brain ' + $longZ)

let cases: Cases = [
    {
        name: 'typing: hyphenated variable', hook: 'nu-law.nu'
        payload: (write-payload 'Edit' 'let my-var = 1')
        rule: 'hyphenated-variable', language: 'nu', target: $FILE
        says: 'hyphenated variables are INVALID'
    }
    {
        name: 'typing: any sleep', hook: 'nu-law.nu'
        payload: (write-payload 'Edit' ('sl' + 'eep 20sec'))
        rule: 'any-sleep', language: 'nu', target: $FILE
        says: 'sleep is FORBIDDEN'
    }
    {
        name: 'typing: def without IO signature', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('de' + 'f g [] { 2 }'))
        rule: 'def-without-signature', language: 'nu', target: $FILE
        says: 'defs WITHOUT an IO signature'
    }
    {
        name: 'typing: untyped params', hook: 'nu-law.nu'
        payload: (write-payload 'Edit' ('de' + 'f h [a b]: nothing -> nothing { }'))
        rule: 'untyped-params', language: 'nu', target: $FILE
        says: 'params WITHOUT a type'
    }
    {
        name: 'lint: else-if chain', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('if $a { 1 } el' + 'se if $b { 2 } el' + 'se if $c { 3 } else { 4 }'))
        rule: 'dispatch-chain', language: 'nu', target: $FILE
        says: 'dispatch-chain'
    }
    {
        name: 'lint: orphaned branch', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('if $a { 1 }' + (char nl) + '    or print 2'))
        rule: 'orphaned-branch', language: 'nu', target: $FILE
        says: 'anti-pattern orphaned-branch'
    }
    {
        name: 'lint: paren-wrapped let', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('print (' + 'let x = 1) + 2'))
        rule: 'paren-let', language: 'nu', target: $FILE
        says: 'paren-wrapped let'
    }
    {
        name: 'law: any sleep', hook: 'nushell-law.nu'
        payload: (bash-payload ('sl' + 'eep 15sec; print 1'))
        rule: 'any-sleep', language: 'shell', target: ('sl' + 'eep 15sec; print 1')
        says: 'sleep is FORBIDDEN'
    }
    {
        name: 'law: paren-wrapped let', hook: 'nushell-law.nu'
        payload: (bash-payload ('echo (le' + 't x = 1) + 2'))
        rule: 'paren-let', language: 'shell', target: ('echo (le' + 't x = 1) + 2')
        says: 'Paren-wrapped `let` law'
    }
    {
        name: 'law: long command', hook: 'nushell-law.nu'
        payload: (bash-payload $longCommand)
        rule: 'long-command', language: 'shell', target: ''
        says: '2-minute law'
    }
    {
        name: 'law: bash escape', hook: 'nushell-law.nu'
        payload: (bash-payload "bash -c 'echo hi'")
        rule: 'bash-escape', language: 'shell', target: "bash -c 'echo hi'"
        says: 'nu-only law'
    }
    {
        name: 'law: bad sleep unit', hook: 'nushell-law.nu'
        payload: (bash-payload ('sl' + 'eep 5s; print 1'))
        rule: 'bad-sleep-unit', language: 'shell', target: ('sl' + 'eep 5s; print 1')
        says: 'is NOT a duration unit'
    }
    {
        name: 'law: two inline lets', hook: 'nushell-law.nu'
        payload: (bash-payload 'let a = 1; let b = 2; print ($a + $b)')
        rule: 'two-lets', language: 'shell', target: 'let a = 1; let b = 2; print ($a + $b)'
        says: 'SECOND binding'
    }
    {
        name: 'law: bash redirect', hook: 'nushell-law.nu'
        payload: (bash-payload 'git status 2>/dev/null')
        rule: 'bash-redirect', language: 'shell', target: 'git status 2>/dev/null'
        says: 'Bash redirects do not exist here'
    }
    {
        name: 'law: literal dollar', hook: 'nushell-law.nu'
        payload: (bash-payload 'echo "$HOME/x"')
        rule: 'literal-dollar', language: 'shell', target: 'echo "$HOME/x"'
        says: 'keeps the dollar LITERAL'
    }
    {
        name: 'law: bash export', hook: 'nushell-law.nu'
        payload: (bash-payload 'export FOO=1')
        rule: 'bash-export', language: 'shell', target: 'export FOO=1'
        says: 'the environment is'
    }
    {
        name: 'law: bash exit code', hook: 'nushell-law.nu'
        payload: (bash-payload 'echo $?')
        rule: 'bash-exit-code', language: 'shell', target: 'echo $?'
        says: 'LAST_EXIT_CODE'
    }
    {
        name: 'law: sort -u', hook: 'nushell-law.nu'
        payload: (bash-payload 'ls | sort -u')
        rule: 'sort-uniq', language: 'shell', target: 'ls | sort -u'
        says: 'nushell dedupes'
    }
    {
        name: 'law: mkdir -p', hook: 'nushell-law.nu'
        payload: (bash-payload 'mkdir -p a/b')
        rule: 'mkdir-parents', language: 'shell', target: 'mkdir -p a/b'
        says: 'parents implicitly'
    }
    {
        name: 'law: for-do-done', hook: 'nushell-law.nu'
        payload: (bash-payload 'for x in 1 2 3; do echo $x; done')
        rule: 'for-do-done', language: 'shell', target: 'for x in 1 2 3; do echo $x; done'
        says: 'nushell is `for x in'
    }
    {
        name: 'law: then-fi', hook: 'nushell-law.nu'
        payload: (bash-payload 'if true; then echo y; fi')
        rule: 'then-fi', language: 'shell', target: 'if true; then echo y; fi'
        says: 'blocks, no keywords'
    }
    {
        name: 'law: bracket test', hook: 'nushell-law.nu'
        payload: (bash-payload "grep '[ -f x' file")
        rule: 'test-bracket', language: 'shell', target: "grep '[ -f x' file"
        says: 'nushell asks the value'
    }
    {
        name: 'law: caret builtin', hook: 'nushell-law.nu'
        payload: (bash-payload '^str trim')
        rule: 'caret-builtin', language: 'shell', target: '^str trim'
        says: 'EXTERNAL binaries only'
    }
    {
        name: 'law: a declared long verb', hook: 'nushell-law.nu'
        payload: (bash-payload 'fleet deploy-brain')
        rule: 'long-command', language: 'shell', target: 'fleet deploy-brain'
        says: '2-minute law'
    }
    {
        name: 'law: a declared long script', hook: 'nushell-law.nu'
        payload: (bash-payload 'nu /Users/lattenero/Scripts/scripts/deploy-fork.nu')
        rule: 'long-command', language: 'shell', target: 'nu /Users/lattenero/Scripts/scripts/deploy-fork.nu'
        says: '2-minute law'
    }
    {
        name: 'law: a foreign long external', hook: 'nushell-law.nu'
        payload: (bash-payload 'gradle build')
        rule: 'long-command', language: 'shell', target: 'gradle build'
        says: '2-minute law'
    }
    {
        name: 'alias: a bare record', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'let result: record = {a: 1}')
        rule: 'record-without-alias', language: 'nu', target: $FILE
        says: 'Alias law'
    }
    {
        name: 'alias: an inline record', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'let result: record<a: int> = {a: 1}')
        rule: 'record-without-alias', language: 'nu', target: $FILE
        says: 'Alias law'
    }
    {
        name: 'alias: strict scalar', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('# aliases: strict' + (char nl) + 'let x: string = "a"'))
        rule: 'scalar-without-alias', language: 'nu', target: $FILE
        says: 'raw type annotations'
    }
    {
        name: 'lint: nested if', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('if true {' + (char nl) + '  if true { print 1 }' + (char nl) + '}'))
        rule: 'nested-if', language: 'nu', target: $FILE
        says: 'nested-if'
    }
    {
        name: 'weak: an any annotation', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'let result: any = callFun()')
        rule: 'weak-type', language: 'nu', target: $FILE
        says: 'No weak types'
    }
    {
        name: 'weak: an unbounded alias', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'type X = any')
        rule: 'weak-type', language: 'nu', target: $FILE
        says: 'No weak types'
    }
    {
        name: 'weak: a bare list', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'let xs: list = []')
        rule: 'weak-type', language: 'nu', target: $FILE
        says: 'No weak types'
    }
    {
        name: 'alias: an unshaped alias', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'type X = record')
        rule: 'record-without-alias', language: 'nu', target: $FILE
        says: 'Alias law'
    }
    {
        name: 'alias: a nested record type', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'type Event = record<data: record<a: int>>')
        rule: 'nested-record', language: 'nu', target: $FILE
        says: 'Nested record type'
    }
    {
        name: 'law: a one-second sleep denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('sl' + 'eep 1sec'))
        rule: 'any-sleep', language: 'shell', target: ('sl' + 'eep 1sec')
        says: 'sleep is FORBIDDEN'
    }
    {
        name: 'law: a while loop denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('whi' + 'le ($x < 3) { print $x }'))
        rule: 'while-loop', language: 'shell', target: ('whi' + 'le ($x < 3) { print $x }')
        says: 'loop` are FORBIDDEN'
    }
    {
        name: 'law: a loop block denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('lo' + 'op { print 1 }'))
        rule: 'while-loop', language: 'shell', target: ('lo' + 'op { print 1 }')
        says: 'loop` are FORBIDDEN'
    }
    {
        name: 'nu file: a while loop denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('whi' + 'le ($x < 3) {' + (char nl) + '  print $x' + (char nl) + '}'))
        rule: 'while-loop', language: 'nu', target: $FILE
        says: 'while/loop/until is FORBIDDEN'
    }
    {
        name: 'foreign: python sleep denies', hook: 'nu-law.nu'
        payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.py', new_string: '', content: ('import time' + (char nl) + 'time.sleep(1)')}}
        rule: 'any-sleep', language: 'py', target: '/tmp/ledger-case/sample.py'
        says: 'sleep is FORBIDDEN in py'
    }
    {
        name: 'foreign: kotlin sleep denies', hook: 'nu-law.nu'
        payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/Sample.kt', new_string: '', content: 'fun f() { Thread.sleep(10) }'}}
        rule: 'any-sleep', language: 'kt', target: '/tmp/ledger-case/Sample.kt'
        says: 'sleep is FORBIDDEN in kt'
    }
    {
        name: 'law: until denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('unt' + 'il ($x) { print 1 }'))
        rule: 'while-loop', language: 'shell', target: ('unt' + 'il ($x) { print 1 }')
        says: 'loop` are FORBIDDEN'
    }
    {
        name: 'law: a file poll denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('unt' + 'il { ''/tmp/x'' | path exists } { print 1 }'))
        rule: 'file-poll', language: 'shell', target: ('unt' + 'il { ''/tmp/x'' | path exists } { print 1 }')
        says: 'a file creation is an EVENT'
    }
    {
        name: 'nu file: a file poll denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('unt' + 'il { ''/tmp/x'' | path exists } {' + (char nl) + '  print 1' + (char nl) + '}'))
        rule: 'file-poll', language: 'nu', target: $FILE
        says: 'a file creation is an EVENT'
    }
    {
        name: 'foreign: python file poll denies', hook: 'nu-law.nu'
        payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.py', new_string: '', content: ('for _ in range(3): p = os.path.exists(x)')}}
        rule: 'file-poll', language: 'py', target: '/tmp/ledger-case/sample.py'
        says: 'a file creation is an EVENT'
    }
    {
        name: 'logging: an unlogged nu step denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('^git status'))
        rule: 'unlogged-step', language: 'nu', target: $FILE
        says: 'an effectful step with no log'
    }
    {
        name: 'logging: a long wait denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('log-step "wait"' + (char nl) + ('job recv --time' + 'out 90sec')))
        rule: 'long-wait', language: 'nu', target: $FILE
        says: 'a silent minute'
    }
    {
        name: 'logging: a foreign unlogged step denies', hook: 'nu-law.nu'
        payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.py', new_string: '', content: 'p = requests.get(x)'}}
        rule: 'unlogged-step', language: 'py', target: '/tmp/ledger-case/sample.py'
        says: 'an effectful step with no log'
    }
    {
        name: '0.118: env_change lowercase pwd key', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('$env.config.hooks.env_' + 'change.pwd = [{|| null}]'))
        rule: 'env-change-pwd-case', language: 'nu', target: $FILE
        says: 'env_change key case'
    }
    {
        name: '0.118: descending range in for', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('for x in 7' + '..2 { print $x }'))
        rule: 'descending-range-countdown', language: 'nu', target: $FILE
        says: 'ranges count UP only'
    }
    {
        name: '0.118: descending range in pipeline', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('9' + '..3 | each {|i| print $i }'))
        rule: 'descending-range-countdown', language: 'nu', target: $FILE
        says: 'ranges count UP only'
    }
    {
        name: '0.118: unseeded prompt var read', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('$env.PROMPT_' + 'INDICATOR'))
        rule: 'prompt-var-unseeded', language: 'nu', target: $FILE
        says: 'prompt variables are no longer seeded'
    }
    {
        name: '0.118: destructuring with real nested if still caught', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('let {$a} = {a: 1}' + (char nl) + 'if true { if $a > 0 { print 1 } }'))
        rule: 'nested-if', language: 'nu', target: $FILE
        says: 'nested-if'
    }
    {
        name: '0.118: alias law applies to pattern annotation', hook: 'nu-law.nu'
        payload: (write-payload 'Write' 'let {$x}: record<x: int> = {x: 1}')
        rule: 'record-without-alias', language: 'nu', target: $FILE
        says: 'Alias law'
    }
    {
        name: 'law: uncollected external cat into save -f same file', hook: 'nushell-law.nu'
        payload: (bash-payload ('^cat /tmp/ledger-a.txt | drop 1 | ' + 'save -f /tmp/ledger-a.txt'))
        rule: 'stream-self-truncate', language: 'shell', target: ('^cat /tmp/ledger-a.txt | drop 1 | ' + 'save -f /tmp/ledger-a.txt')
        says: 'streaming self-truncation'
    }
    {
        name: '0.118: into-sqlite writer blocked on open CVE', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('$rows | into ' + 'sqlite db'))
        rule: 'sqlite-key-cve', language: 'nu', target: $FILE
        says: 'Open SQLite SQL injection CVEs'
    }
    {
        name: '0.118: bare csv without intent denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('from ' + 'csv'))
        rule: 'csv-string-fields', language: 'nu', target: $FILE
        says: 'CSV/TSV fields default to strings'
    }
    {
        name: '0.118: wrong-case env name denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('$env.' + 'pwd'))
        rule: 'env-name-case', language: 'nu', target: $FILE
        says: 'environment names are case-sensitive'
    }
    {
        name: '0.118: %Z zone abbreviation denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('date now | format ' + 'date "%Z"'))
        rule: 'date-format-zone-abbr', language: 'nu', target: $FILE
        says: 'zone abbreviation format'
    }
    {
        name: '0.118: integer into datetime ns default denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('1744992000 | into ' + 'datetime'))
        rule: 'into-datetime-ns-default', language: 'nu', target: $FILE
        says: 'integer into datetime needs'
    }
    {
        name: '0.118: nu-check bare examples word denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('nu-check ' + 'examples mod.nu'))
        rule: 'nucheck-examples-exec', language: 'nu', target: $FILE
        says: 'bare-word examples argument trap'
    }
    {
        name: '0.118: stepped range membership denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('2 in 1' + '..6..2'))
        rule: 'range-step-interval', language: 'nu', target: $FILE
        says: 'stepped range is not an interval'
    }
    {
        name: '0.118: disabling cell-path-types denies', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('cell-path' + '-types=false'))
        rule: 'cell-path-types-disabled', language: 'nu', target: $FILE
        says: 'cell-path-types opt-out'
    }
    {
        name: '0.118: variable pattern default denies pre-write', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('let {$port = ' + '$x} = {port: 1}'))
        rule: 'pattern-default-non-const', language: 'nu', target: $FILE
        says: 'pattern default must be a parse-time constant'
    }
    {
        name: '0.118: pattern in def param denies pre-write', hook: 'nu-law.nu'
        payload: (write-payload 'Write' ('de' + 'f f [{$a}: Pt]: nothing -> nothing { $a }'))
        rule: 'def-param-pattern', language: 'nu', target: $FILE
        says: 'command parameters cannot be patterns'
    }
    {
        name: '0.118 bash: into-sqlite writer blocked', hook: 'nushell-law.nu'
        payload: (bash-payload ('into ' + 'sqlite /tmp/x.db'))
        rule: 'sqlite-key-cve', language: 'shell', target: ('into ' + 'sqlite /tmp/x.db')
        says: 'Open SQLite SQL injection CVEs'
    }
    {
        name: '0.118 bash: countdown range denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('for x in 8' + '..2 { print $x }'))
        rule: 'descending-range-countdown', language: 'shell', target: ('for x in 8' + '..2 { print $x }')
        says: 'ranges count UP only'
    }
    {
        name: '0.118 bash: open csv without intent denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('open data.' + 'csv | get qty'))
        rule: 'csv-string-fields', language: 'shell', target: ('open data.' + 'csv | get qty')
        says: 'CSV/TSV fields default to strings'
    }
    {
        name: '0.118 bash: %Z date format denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('date now | format ' + 'date "%Z"'))
        rule: 'date-format-zone-abbr', language: 'shell', target: ('date now | format ' + 'date "%Z"')
        says: 'zone abbreviation format'
    }
    {
        name: '0.118 bash: integer into datetime denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('1744992000 | into ' + 'datetime'))
        rule: 'into-datetime-ns-default', language: 'shell', target: ('1744992000 | into ' + 'datetime')
        says: 'integer into datetime needs'
    }
    {
        name: '0.118 bash: lowercase env home denies', hook: 'nushell-law.nu'
        payload: (bash-payload ('$env.' + 'home'))
        rule: 'env-name-case', language: 'shell', target: ('$env.' + 'home')
        says: 'environment names are case-sensitive'
    }
]

let clean: Cleans = [
    {name: 'typing: a clean edit', hook: 'nu-law.nu', payload: (write-payload 'Edit' 'print "clean"')}
    {name: 'typing: not a .nu file', hook: 'nu-law.nu', payload: {tool_name: 'Edit', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.md', new_string: 'let my-var = 1'}}}
    {name: 'lint: a clean write', hook: 'nu-law.nu', payload: (write-payload 'Write' 'print "clean"')}
    {name: 'law: a clean command', hook: 'nushell-law.nu', payload: (bash-payload 'print "clean"')}
    {name: 'law: one let is legal', hook: 'nushell-law.nu', payload: (bash-payload 'let r = (ls | complete); print $r.exit_code')}
    {name: 'law: caret on an external is legal', hook: 'nushell-law.nu', payload: (bash-payload 'git -C /tmp status --short')}
    {name: 'law: sh -c mid-command is the containers business', hook: 'nushell-law.nu', payload: (bash-payload "docker exec -i agent-brain-pg sh -c 'echo hi'")}
    {name: 'law: a nu redirect is legal', hook: 'nushell-law.nu', payload: (bash-payload 'print hi e>| /dev/null')}
    {name: 'law: env interpolation is legal', hook: 'nushell-law.nu', payload: (bash-payload 'print $"($env.HOME)/x"')}
    {name: 'law: a dollar amount is legal', hook: 'nushell-law.nu', payload: (bash-payload 'print "costs $5"')}
    {name: 'law: a quoted mention is legal', hook: 'nushell-law.nu', payload: (bash-payload ('print ''a sleep and a while ago'''))}
    {name: 'habit: a clean python file', hook: 'nu-law.nu', payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.py', new_string: '', content: ('def f():' + (char nl) + '    return 1')}}}
    {name: 'habit: a one-shot existence check is legal', hook: 'nu-law.nu', payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.py', new_string: '', content: 'p = os.path.exists(x)'}}}
    {name: 'logging: a logged nu step is legal', hook: 'nu-law.nu', payload: (write-payload 'Write' ('log-step "step"' + (char nl) + '^git status'))}
    {name: 'logging: a logged foreign step is legal', hook: 'nu-law.nu', payload: {tool_name: 'Write', session_id: $SID, tool_input: {file_path: '/tmp/ledger-case/sample.py', new_string: '', content: ('log.info("step")' + (char nl) + 'p = requests.get(x)')}}}
    {name: 'law: the tab launch is the escape', hook: 'nushell-law.nu', payload: (bash-payload 'fleet tab deploy "fleet deploy-all"')}
    {name: 'law: a dry-run stays in-session', hook: 'nushell-law.nu', payload: (bash-payload 'fleet deploy-all --dry-run')}
    {name: 'law: naming a long script is not running it', hook: 'nushell-law.nu', payload: (bash-payload 'rg deploy-all.nu')}
    {name: 'alias: a composed record is legal', hook: 'nu-law.nu', payload: (write-payload 'Write' ('type Data = record<a: int>' + (char nl) + 'type Event = record<data: Data>' + (char nl) + 'let e: Event = {data: {a: 1}}'))}
    {name: 'alias: a documented boundary is legal', hook: 'nu-law.nu', payload: (write-payload 'Write' ('# boundary: stdin JSON' + (char nl) + 'type JsonValue = any' + (char nl) + 'let raw: JsonValue = {a: 1}'))}
    {name: 'pattern: untyped record destructuring', hook: 'nu-law.nu', payload: (write-payload 'Write' 'let {$a, $b} = {a: 1, b: 2}; print $a')}
    {name: 'pattern: typed pattern annotation clean', hook: 'nu-law.nu', payload: (write-payload 'Write' ('type Pt = record<x: int>' + (char nl) + 'let {$x}: Pt = {x: 1}' + (char nl) + 'print $x'))}
    {name: 'pattern: closure destructuring no false nested if', hook: 'nu-law.nu', payload: (write-payload 'Write' '[{a: 1} {a: 2}] | each {|{$a}| print $a }')}
    {name: 'range: ascending range is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' '1..5 | each {|i| print $i }')}
    {name: 'range: slice with descending bound is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' '[a b c d e] | slice 3..1')}
    {name: 'prompt: assignment is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' '$env.PROMPT_COMMAND = "hi"')}
    {name: 'prompt: optional read is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' '$env.PROMPT_COMMAND?')}
    {name: 'law: collected external cat into save -f same file is clean', hook: 'nushell-law.nu', payload: (bash-payload ('^cat /tmp/ledger-a.txt | collect | ' + 'save -f /tmp/ledger-a.txt'))}
    {name: 'law: external cat into different save file is clean', hook: 'nushell-law.nu', payload: (bash-payload ('^cat /tmp/ledger-a.txt | ' + 'save -f /tmp/ledger-b.txt'))}
    {name: '0.118: csv with --infer is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' 'from csv --infer | get 0.a')}
    {name: '0.118: datetime with --unit ms is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' '1744992000 | into datetime --unit ms')}
    {name: '0.118: offset format %:z is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' 'date now | format date "%:z"')}
    {name: '0.118: nu-check ./examples is clean', hook: 'nu-law.nu', payload: (write-payload 'Write' 'nu-check ./examples')}
    {name: '0.118: bash list spread of stepped range is clean', hook: 'nushell-law.nu', payload: (bash-payload 'print (2 in [...(1..6..2)])')}
    {name: '0.118: bash prose countdown mention is clean', hook: 'nushell-law.nu', payload: (bash-payload ('print "range 7' + '..2 is empty now"'))}
    {name: '0.118: bash csv --infer is clean', hook: 'nushell-law.nu', payload: (bash-payload 'open data.csv --infer')}
]

let tmp: TmpDir = ($"($env.TMPDIR? | default /tmp)/denial-ledger-(random uuid)")
mkdir $tmp
let ledger: LogPath = ($tmp | path join 'denials.tsv')
# a regular file where the ledger's parent directory should be: mkdir fails
'not a directory' | save --force ($tmp | path join 'blocked')

for case in $cases {
    let hook: HookPath = ($HUB | path join 'scripts' 'hooks' $case.hook)
    let before: Count = (ledger-lines $ledger | length)
    let run: Fired = (fire $hook $case.payload $ledger)
    assert equal $run.exit_code 2 $"($case.name): the hook must deny"
    assert ($run.stderr | str contains $case.says) $"($case.name): the deny must still say why"
    assert equal ((ledger-lines $ledger | length)) ($before + 1) $"($case.name): exactly ONE ledger line per deny"

    let f: Fields = (last-fields $ledger)
    assert equal ($f | length) 6 $"($case.name): ts, session, hook, rule, language, target"
    assert equal ($f | get 0 | into datetime | describe) 'datetime' $"($case.name): the ts must be an ISO timestamp"
    assert equal ($f | get 1) $SID $"($case.name): the session id rides the payload"
    assert equal ($f | get 2) ($case.hook | path parse | get stem) $"($case.name): the hook's own name"
    assert equal ($f | get 3) $case.rule $"($case.name): the rule name"
    assert equal ($f | get 4) $case.language $"($case.name): the language by extension, or shell"
    if ($case.target | is-empty) {
        # a long command is cut at 120 characters, and its tab and newline never break the row
        assert equal ($f | get 5 | str length) 120 $"($case.name): the target is cut at 120 characters"
        assert ($f | get 5 | str starts-with 'fleet deploy-brain ') $"($case.name): the target is the command's head"
    } else {
        assert equal ($f | get 5) $case.target $"($case.name): the target is the file path, or the command"
    }
    assert equal ($f | get 5 | str contains "\t") false $"($case.name): no tab inside a field"

    # the deny never depends on the ledger
    let blocked: Fired = (fire $hook $case.payload ($tmp | path join 'blocked' 'denials.tsv'))
    assert equal $blocked.exit_code 2 $"($case.name): an unwritable ledger must not lift the deny"
    assert equal $blocked.stderr $run.stderr $"($case.name): an unwritable ledger must not change the reason"
    assert equal ((ledger-lines $ledger | length)) ($before + 1) $"($case.name): an unwritable ledger writes nothing"
}

for case in $clean {
    let before: Count = (ledger-lines $ledger | length)
    let run: Fired = (fire ($HUB | path join 'scripts' 'hooks' $case.hook) $case.payload $ledger)
    assert equal $run.exit_code 0 $"($case.name): the hook must let it through"
    assert equal ((ledger-lines $ledger | length)) $before $"($case.name): an allow writes no ledger line"
}

# The habit law (owner 2026-12-08) removed the warn class: every sleep and
# every while/loop denies, at any duration, and the deny never depends on the
# ledger — the blocked-ledger leg above proves it for every case.

# The inline-transform and execution-policy laws: the hook rewrites ONLY a
# command that is exactly one double-quoted payload. An omitted execution mode
# starts foreground with a 10-second handoff, explicit false stays foreground,
# explicit true detaches immediately, and a declared-long run is denied even in
# the background.
let hook: HookPath = ($HUB | path join 'scripts' 'hooks' 'nushell-law.nu')
let single: Fired = (fire $hook (bash-payload 'nu --commands "print (1 + 1)"') $ledger)
assert equal $single.exit_code 0 'a single payload transforms under an allow'
let out: AllowAnswer = ($single.stdout | from json)
let cmd: CommandText = ($out | get hookSpecificOutput.updatedInput.command)
assert equal ($out | get hookSpecificOutput.updatedInput.run_in_background) false 'the single payload starts in the foreground with the 10-second handoff'
let script: ScriptText = ($cmd | str substring 3..)
assert (($script | path type) == 'file') 'the rewritten command points at a real script'
assert ($script | str ends-with '.nu') 'the rewritten command runs a .nu script'
assert equal (open --raw $script) 'print (1 + 1)' 'the script IS the payload, nothing sliced away'
let compound: Fired = (fire $hook (bash-payload 'nu -c "print 1"; print "two"') $ledger)
assert equal $compound.exit_code 0 'a compound command is allowed, not denied'
let compoundOut: AllowAnswer = ($compound.stdout | from json)
assert equal ($compoundOut | get hookSpecificOutput.updatedInput.command) 'nu -c "print 1"; print "two"' 'a compound command is NOT rewritten'
assert equal ($compoundOut | get hookSpecificOutput.updatedInput.run_in_background) false 'a compound command also starts with the 10-second handoff'
let again: Fired = (fire $hook (bash-payload 'nu --commands "print (1 + 1)"') $ledger)
let cmd2: CommandText = (($again.stdout | from json) | get hookSpecificOutput.updatedInput.command)
assert ($cmd2 != $cmd) 'two calls never share one temp script'

let shortDefault: Fired = (fire $hook (bash-payload 'print "short"') $ledger)
assert equal $shortDefault.exit_code 0 'a short command with no mode is allowed'
let defaultOut: AllowAnswer = ($shortDefault.stdout | from json)
assert equal ($defaultOut | get hookSpecificOutput.updatedInput.run_in_background) false 'the default starts in the foreground'
assert equal ($defaultOut | get hookSpecificOutput.updatedInput.timeout) 10000 'the default auto-backgrounds after 10 seconds'
let shortForeground: Fired = (fire $hook {tool_name: 'Bash', session_id: $SID, tool_input: {command: 'print "short"', run_in_background: false, timeout: 120000}} $ledger)
assert equal $shortForeground.exit_code 0 'an explicitly foreground short command is allowed'
let foregroundOut: AllowAnswer = ($shortForeground.stdout | from json)
assert equal ($foregroundOut | get hookSpecificOutput.updatedInput.run_in_background) false 'explicit foreground stays foreground'
assert equal ($foregroundOut | get hookSpecificOutput.updatedInput.timeout) 10000 'foreground execution waits at most 10 seconds before background'
let shortBackground: Fired = (fire $hook {tool_name: 'Bash', session_id: $SID, tool_input: {command: 'print "short"', run_in_background: true}} $ledger)
assert equal $shortBackground.exit_code 0 'an explicitly background short command is allowed'
assert equal ($shortBackground.stdout | str trim) '' 'explicit background needs no rewrite'
let longBackground: Fired = (fire $hook {tool_name: 'Bash', session_id: $SID, tool_input: {command: 'gradle build', run_in_background: true}} $ledger)
assert equal $longBackground.exit_code 2 'background never legalizes a declared-long in-session run'
assert ($longBackground.stderr | str contains 'run.status') 'the detached retry names its completion file'

print $"scripts/denial-ledger ok — ($cases | length) denials logged and still enforced, ($clean | length) allows unlogged; the 10-second handoff and explicit modes hold"
