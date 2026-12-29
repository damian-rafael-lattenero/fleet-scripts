# nushell-law unit: the Bash gate's priority table as data — each row fires on
# its own bash habit, the first matching row wins, the tab/dry-run escapes and
# a search-by-name stay legal, the habit rows deny any sleep and any while/loop,
# the long-run detector covers scripts and foreign builds, and the inline
# transform refuses anything that is not exactly one quoted payload.
#
# aliases: strict
# kind: unit
use std/assert

type SelfPath = path
type Cmd = string
type Hit = string
type SleepHit = string
type TestFlag = bool
type TestPath = path
type Rule = record<name: string, when: closure, says: string>
type RuleTable = list<Rule>
type InlineResult = record<act: bool, script: oneof<string, nothing>>

const SELF: SelfPath = (path self)

def first-hit [rules: RuleTable, cmd: Cmd]: nothing -> Hit {
    $rules | where {|r| try { do $r.when $cmd } catch { false } } | first | get -o name | default ''
}

def core-suite []: nothing -> nothing {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'nushell-law.nu')
    let denies: RuleTable = (deny-rules)

    # ── execution mode: foreground for 10 s, then background is the default ──
    assert equal (background-plan null) {background: false, rewrite: true} 'an omitted mode starts foreground for the 10-second handoff'
    assert equal (background-plan true) {background: true, rewrite: false} 'an explicit background request stays detached immediately'
    assert equal (background-plan false) {background: false, rewrite: false} 'a short command may explicitly stay foreground'
    assert equal ((apply-policy {tool_input: {command: 'print "short"', run_in_background: false}} (background-plan false) {act: false, script: null} | get timeout)) 10000 'a foreground command may wait only 10 seconds'
    assert equal ((apply-policy {tool_input: {command: 'print "short"', run_in_background: false, timeout: 120000}} (background-plan false) {act: false, script: null} | get timeout)) 10000 'an explicit longer timeout is capped at 10 seconds'
    assert equal ((apply-policy {tool_input: {command: 'print "short"'}} (background-plan null) {act: false, script: null} | get run_in_background)) false 'the omitted mode starts in the foreground'
    assert equal ((apply-policy {tool_input: {command: 'print "short"'}} (background-plan null) {act: false, script: null} | get timeout)) 10000 'the default mode auto-backgrounds after 10 seconds'
    assert ((($denies | where name == 'long-command' | first | get says) | str contains 'run.status')) 'the long-run denial names the file-creation event'
    assert ((($denies | where name == 'long-command' | first | get says) | str contains 'background `fleet tab await')) 'the long-run denial names the background subscription'
    assert ((($denies | where name == 'long-command' | first | get says) | str contains 'continue other work or end the turn')) 'the long-run denial frees the prompt instead of polling'

    # ── the deny rows: one habit each, the message names the nu form ────
    assert equal (first-hit $denies 'bash -c "echo hi"') 'bash-escape' 'a bash escape is the first row'
    assert equal (first-hit $denies 'zsh -c "echo hi"') 'bash-escape' 'zsh escapes too'
    assert equal (first-hit $denies 'docker exec -i db sh -c "echo hi"') '' 'sh mid-command is the containers business'
    let badUnit: Cmd = ('sl' + 'eep 15s')
    let longSleep: Cmd = ('sl' + 'eep 15sec')
    let shortSleep: Cmd = ('sl' + 'eep 9sec')
    assert equal (first-hit $denies $badUnit) 'bad-sleep-unit' 'a bare s is not a duration unit'
    assert equal (first-hit $denies $longSleep) 'any-sleep' 'any real sleep is the habit-law denial'
    assert equal (first-hit $denies $shortSleep) 'any-sleep' 'a short sleep denies too — no race-gap exception'
    let escapedSleep: Cmd = ('bash -c "' + 'sl' + 'eep 15sec"')
    assert equal (first-hit $denies $escapedSleep) 'bash-escape' 'the first row outranks the sleep row'
    assert equal (first-hit $denies 'gradle build') 'long-command' 'a foreign long build leaves the tool'
    assert equal (first-hit $denies 'fleet tab deploy "fleet deploy-all"') '' 'the tab launch is the escape'
    assert equal (first-hit $denies 'fleet deploy-all --dry-run') '' 'a dry-run may stay in-session'
    assert equal (first-hit $denies 'fleet tab deploy "gradle build"') '' 'a tab launch carries any foreign build'
    assert equal (first-hit $denies 'rg deploy-all.nu') '' 'naming a long script is a search, not a run'
    let parenLet: Cmd = ('print (' + 'let x = 1) + 2')
    assert equal (first-hit $denies $parenLet) 'paren-let' 'a paren-wrapped let is always a parse error'
    assert equal (first-hit $denies 'let a = 1; let b = 2') 'two-lets' 'a second inline binding must become a script'
    assert equal (first-hit $denies 'let a = 1') '' 'one inline let is legal'
    assert equal (first-hit $denies 'git status 2>/dev/null') 'bash-redirect' 'a bash redirect is denied'
    assert equal (first-hit $denies 'print hi e>| /dev/null') '' 'the nu discard is legal'
    assert equal (first-hit $denies 'print "$HOME/x"') 'literal-dollar' 'a bash-looking interpolation is denied'
    assert equal (first-hit $denies 'print $"($env.HOME)/x"') '' 'the nu interpolation is legal'
    assert equal (first-hit $denies 'print "costs $5"') '' 'a dollar amount is not interpolation'
    assert equal (first-hit $denies 'export FOO=1') 'bash-export' 'the bash export is denied'
    assert equal (first-hit $denies 'echo $?') 'bash-exit-code' 'the bash exit variable is denied'
    assert equal (first-hit $denies 'ls | sort -u') 'sort-uniq' 'sort -u is denied'
    assert equal (first-hit $denies 'mkdir -p a/b') 'mkdir-parents' 'mkdir -p is denied'
    assert equal (first-hit $denies 'for x in 1 2 3; do echo $x; done') 'for-do-done' 'the bash for-loop is denied'
    assert equal (first-hit $denies 'if true; then echo y; fi') 'then-fi' 'the bash if-block is denied'
    assert equal (first-hit $denies "grep '[ -f x' file") 'test-bracket' 'the bracket test is denied'
    assert equal (first-hit $denies '^str trim') 'caret-builtin' 'the caret never marks a builtin'
    assert equal (first-hit $denies '^git status') '' 'the caret marks an external'

    # ── 0.118 external self-truncation: uncollected external cat into save -f of same file ──
    assert equal (first-hit $denies ('^cat /tmp/a.txt | lines | drop 1 | ' + 'save -f /tmp/a.txt')) 'stream-self-truncate' 'uncollected external cat into save -f of same path denies'
    assert equal (first-hit $denies ('cat /tmp/a.txt | ' + 'save --raw -f /tmp/a.txt')) 'stream-self-truncate' 'bare cat without caret into save -f also denies'
    assert equal (first-hit $denies ('^cat /tmp/a.txt | lines | drop 1 | collect | ' + 'save -f /tmp/a.txt')) '' 'collect before save materializes first and is legal'
    assert equal (first-hit $denies ('^cat /tmp/a.txt | lines | ' + 'save -f /tmp/b.txt')) '' 'writing a different file is legal'
    assert equal (first-hit $denies ('^cat /tmp/a.txt | lines | ' + 'save /tmp/a.txt')) '' 'save without -f overwrite flag is not this denial'
    assert equal (first-hit $denies 'print "clean"') '' 'plain nu passes every row'

    # ── 0.118 hard lockdown (owner 2026-12-29): every 0.118 trap row denies in Bash too ──
    assert equal (first-hit $denies ('$env.config.hooks.env_' + 'change.pwd = []')) 'env-change-pwd-case' 'bash env_change lowercase pwd denies'
    assert equal (first-hit $denies '$env.config.hooks.env_change.PWD = []') '' 'bash env_change PWD uppercase is clean'
    assert equal (first-hit $denies ('for x in 7' + '..2 { print $x }')) 'descending-range-countdown' 'bash countdown range at stage/in position denies'
    assert equal (first-hit $denies 'for x in 1..5 | reverse { print $x }') '' 'bash ascending reversed countdown is clean'
    assert equal (first-hit $denies ('print "range 7' + '..2 was a countdown"')) '' 'bash prose mention of a countdown is not a range command'
    assert equal (first-hit $denies '[a b c] | slice 2..0') '' 'bash slice with descending bound is clean'
    assert equal (first-hit $denies ('$env.PROMPT_' + 'COMMAND')) 'prompt-var-unseeded' 'bash unseeded prompt read denies'
    assert equal (first-hit $denies ('into ' + 'sqlite /tmp/x.db')) 'sqlite-key-cve' 'bash into-sqlite writer denies on open CVE'
    assert equal (first-hit $denies ('stor ' + 'update t')) 'sqlite-key-cve' 'bash stor-update writer denies on open CVE'
    assert equal (first-hit $denies ('from ' + 'csv')) 'csv-string-fields' 'bash bare csv parse denies'
    assert equal (first-hit $denies 'from csv --infer') '' 'bash csv with --infer is clean'
    assert equal (first-hit $denies ('--no' + '-infer')) 'csv-no-infer-flag' 'bash deprecated no-infer flag denies'
    assert equal (first-hit $denies ('$env.' + 'home')) 'env-name-case' 'bash lowercase env home denies'
    assert equal (first-hit $denies '$env.HOME') '' 'bash uppercase env HOME is clean'
    assert equal (first-hit $denies ('date now | format ' + 'date "%Z"')) 'date-format-zone-abbr' 'bash %Z format denies'
    assert equal (first-hit $denies 'date now | format date "%:Q"') '' 'bash %:Q zone name format is clean'
    assert equal (first-hit $denies ('1744992000 | into ' + 'datetime')) 'into-datetime-ns-default' 'bash integer into datetime without unit denies'
    assert equal (first-hit $denies '1744992000 | into datetime --unit sec') '' 'bash integer into datetime with --unit is clean'
    assert equal (first-hit $denies ('nu-check ' + 'examples')) 'nucheck-examples-exec' 'bash nu-check bare examples word denies'
    assert equal (first-hit $denies 'nu-check ./examples') '' 'bash nu-check explicit ./examples path is clean'
    assert equal (first-hit $denies ('2 in 1' + '..6..2')) 'range-step-interval' 'bash stepped range membership denies'
    assert equal (first-hit $denies 'print (2 in [...(1..6..2)])') '' 'bash spread stepped list membership is clean'
    assert equal (first-hit $denies ('cell-path' + '-types=false')) 'cell-path-types-disabled' 'bash cell-path-types opt-out denies'
    assert equal (first-hit $denies ('let {$port = ' + '$x} = {port: 1}')) 'pattern-default-non-const' 'bash variable pattern default denies'
    assert equal (first-hit $denies ('let {$port = ' + '8080} = {port: 1}')) '' 'bash literal pattern default is clean'
    assert equal (first-hit $denies ('de' + 'f f [{$a}] { $a }')) 'def-param-pattern' 'bash pattern in def params denies'
    assert equal (first-hit $denies 'let {$a} = {a: 1}; print $a') '' 'bash destructuring in let is clean'

    # ── the habit rows: every sleep and every while/loop denies ────────
    assert equal (first-hit $denies ('sl' + 'eep 1sec')) 'any-sleep' 'a one-second sleep denies'
    assert equal (first-hit $denies ('sl' + 'eep 9.5sec')) 'any-sleep' 'a sub-ten sleep denies too'
    assert equal (first-hit $denies ('whi' + 'le ($x < 3) { print $x }')) 'while-loop' 'a while loop denies'
    assert equal (first-hit $denies ('lo' + 'op { print 1 }')) 'while-loop' 'a loop block denies'
    assert equal (first-hit $denies 'print "a sleep and a while ago"') '' 'a quoted mention is legal'

    # ── long-reason: foreign builds and declared scripts ───────────────
    assert ((long-reason 'gradle build') | is-not-empty) 'a gradle build is declared long by pattern'
    assert ((long-reason './gradlew :kap-kotest:compileTestKotlin --rerun-tasks') | is-not-empty) 'a module-scoped compile task is declared long (the 23-minute case)'
    assert ((long-reason './gradlew --rerun-tasks :app:test') | is-not-empty) 'a flag before the task does not hide it'
    assert equal (long-reason './gradlew --version') '' 'a version probe stays in-session'
    assert equal (long-reason 'git commit -m "gradle build"') '' 'a quoted mention is a message, not a run'
    assert ((long-reason 'cd /tmp; ./gradlew build') | is-not-empty) 'a run after a separator is still a head'
    assert ((long-reason 'docker compose up') | is-not-empty) 'a compose up is declared long by pattern'
    assert equal (long-reason 'rg deploy-all.nu') '' 'a search by name is not a run'
    assert equal (long-reason 'print 1') '' 'an ordinary command has no reason'
    assert equal (long-reason 'nu /tmp/does-not-exist.nu') '' 'a missing script declares nothing'

    # ── transform-inline: only exactly one quoted payload is rewritten ─
    let plain: InlineResult = (transform-inline 'print 1')
    assert equal $plain.act false 'a command without a payload is untouched'
    let compound: InlineResult = (transform-inline 'nu -c "print 1"; print "two"')
    assert equal $compound.act false 'a compound command is not rewritten'
    let single: InlineResult = (transform-inline 'nu --commands "print (1 + 1)"')
    assert equal $single.act true 'one quoted payload is rewritten'
    let script: TestPath = ($single.script | into string)
    assert (($script | path exists)) 'the rewritten command points at a script'
    assert equal (open --raw $script) 'print (1 + 1)' 'the script is the payload, nothing sliced'
    rm $script
}

core-suite
print 'nushell-law core ok — deny rows, habit rows, long-run reason and the inline transform hold'
