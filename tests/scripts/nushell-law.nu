# nushell-law unit: the Bash gate's priority table as data — each row fires on
# its own bash habit, the first matching row wins, the tab/dry-run escapes and
# a search-by-name stay legal, the warn table teaches without blocking, the
# long-run detector covers scripts and foreign builds, and the inline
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
    let warns: RuleTable = (warn-rules)

    # ── the deny rows: one habit each, the message names the nu form ────
    assert equal (first-hit $denies 'bash -c "echo hi"') 'bash-escape' 'a bash escape is the first row'
    assert equal (first-hit $denies 'zsh -c "echo hi"') 'bash-escape' 'zsh escapes too'
    assert equal (first-hit $denies 'docker exec -i db sh -c "echo hi"') '' 'sh mid-command is the containers business'
    let badUnit: Cmd = ('sl' + 'eep 15s')
    let longSleep: Cmd = ('sl' + 'eep 15sec')
    let shortSleep: Cmd = ('sl' + 'eep 9sec')
    assert equal (first-hit $denies $badUnit) 'bad-sleep-unit' 'a bare s is not a duration unit'
    assert equal (first-hit $denies $longSleep) 'blind-sleep' 'a real long sleep is the reactive-law denial'
    assert equal (first-hit $denies $shortSleep) '' 'a short measured sleep stays legal'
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
    assert equal (first-hit $denies 'print "clean"') '' 'plain nu passes every row'

    # ── the warn row: a sleep followed by work teaches, never blocks ────
    let syncSleep: Cmd = ('sl' + 'eep 2sec; print done')
    let gapSleep: Cmd = ('sl' + 'eep 2sec')
    let newlineSleep: Cmd = (('sl' + 'eep 2sec') + (char nl) + 'print done')
    assert equal (first-hit $warns $syncSleep) 'sleep-sync' 'a sleep followed by work is a busy-wait'
    assert equal (first-hit $warns $gapSleep) '' 'a bare short sleep is the legal race gap'
    assert equal (first-hit $warns $newlineSleep) 'sleep-sync' 'a newline does not hide the busy-wait'
    assert equal (first-hit $warns 'print done') '' 'work without a sleep is silent'

    # ── long-sleep: the 10 s floor, scaled units ───────────────────────
    let underTen: Cmd = ('sl' + 'eep 9.5sec')
    let ten: Cmd = ('sl' + 'eep 10sec')
    let twoMin: Cmd = ('sl' + 'eep 2min')
    let oneHour: Cmd = ('sl' + 'eep 1h')
    assert equal (long-sleep $underTen) '' 'under ten seconds is legal'
    assert equal (long-sleep $ten) '10sec' 'ten seconds is the floor'
    assert equal (long-sleep $twoMin) '2min' 'minutes are scaled'
    assert equal (long-sleep $oneHour) '1h' 'hours are scaled'

    # ── long-reason: foreign builds and declared scripts ───────────────
    assert ((long-reason 'gradle build') | is-not-empty) 'a gradle build is declared long by pattern'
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
print 'nushell-law core ok — deny rows, warn row, long-run reason and the inline transform hold'
