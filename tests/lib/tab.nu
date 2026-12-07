# tests/lib/tab.nu — the pure core of `fleet tab`: the label grammar, the run's
# paths, the AppleScript text, the control-code filter, the tail and the four
# run states. Nothing here opens a tab or touches ~/.fleet.
# covers: /Users/lattenero/Scripts/scripts/tab-run.nu
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/tab.nu *

export type Labels = list<string>
export type EnvKeys = list<string>
export type ControlChar = string

# ── the label grammar: the gate to the filesystem AND the AppleScript ─────
let good: Labels = ['deploy', 'a', 'deploy-all', 'z9-x', '0']
for l in $good {
    let r: LabelVerdict = (parse-label $l)
    assert $r.ok $"($l) must parse"
    assert equal $r.value $l $"($l) must round-trip"
}
let bad: Labels = ['Deploy', '-x', 'a b', '', 'a_b', 'ñandu', 'a.b']
for l in $bad {
    assert (not (parse-label $l).ok) $"($l) must be refused"
}
let long65: LabelText = ('a' | fill --width 65 --character 'a')
assert (not (parse-label $long65).ok) 'a 65-char label must be refused'

# ── paths: one directory per label, five fixed files ─────────────────────
let p: RunPaths = (paths-for 'demo')
assert equal $p.dir ($BASE | path join 'demo')
assert equal ($p.log | path dirname) $p.dir 'every file lives in the run directory'
assert equal ($p.log | path basename) 'run.log'
assert equal ($p.status | path basename) 'run.status'
assert equal ($p.cmd | path basename) 'command.txt'
assert equal ($p.pid | path basename) 'run.pid'
assert equal ($p.started | path basename) 'run.started'
assert equal ($p.env | path basename) 'run.env'

# ── env-record: strings only, session bookkeeping dropped ────────────────
let mapped: EnvPairs = (env-record {PATH: '/bin', PWD: '/tmp', SHLVL: '2', NESTED: {a: 1}, KEY: 'secret'})
assert equal (($mapped | where key == 'PATH' | get 0.value)) '/bin'
assert equal (($mapped | where key == 'KEY' | get 0.value)) 'secret'
let mappedKeys: EnvKeys = ($mapped | get key)
assert (not ('PWD' in $mappedKeys)) 'PWD must be dropped: the tab owns it'
assert (not ('SHLVL' in $mappedKeys)) 'SHLVL must be dropped'
assert (not ('NESTED' in $mappedKeys)) 'non-string values must be dropped'
let listed: EnvPairs = (env-record {PATH: ['/a' '/b'], KEY: 'k'})
assert equal (($listed | where key == 'PATH' | get 0.value)) '/a:/b' 'a list PATH must be joined for the file'
assert equal (($listed | where key == 'KEY' | get 0.value)) 'k'

# ── apple-quote: the backslash first, then the quote ─────────────────────
assert equal (apple-quote 'a"b\c') 'a\"b\\c'
assert equal (apple-quote 'plain') 'plain'

# ── the surface script: cwd and input quoted, the label in the title, and the
#    user's command NEVER embedded (it stays in command.txt) ─────────────
let s: ScriptText = (apple-script 'demo' '/tmp/x "y"' 'nu runner --label demo')
assert ($s | str contains 'tell application "Ghostty"')
assert ($s | str contains 'set initial working directory of cfg to "/tmp/x \"y\""')
assert ($s | str contains 'set initial input of cfg to "nu runner --label demo" & linefeed')
assert ($s | str contains 'perform action "set_tab_title:demo"')
assert ($s | str contains 'if (count windows) is 0 then') 'a missing window must be handled'
assert (not ($s | str contains 'deploy-all')) 'the run command must not enter the AppleScript'

# ── the close script: collect the hits first, then close ─────────────────
let c: ScriptText = (close-script 'demo')
assert ($c | str contains 'if name of t is "demo"')
assert ($c | str contains 'repeat with t in hits') 'closing must iterate the snapshot'

# ── strip-control: CSI, OSC and C0 go; newline and tab stay ─────────────
let esc: ControlChar = (char --unicode '1b')
let bel: ControlChar = (char bel)
assert equal (strip-control $"a($esc)[31mb($esc)[0mc") 'abc'
assert equal (strip-control $"a($esc)]0;title($bel)b") 'ab'
assert equal (strip-control "a\nb\tc") "a\nb\tc"
assert equal (strip-control "a\rb") 'ab'

# ── tail-lines: n <= 0 empty, n beyond the list whole ───────────────────
assert equal (tail-lines ['a' 'b' 'c'] 2) ['b' 'c']
assert equal (tail-lines ['a'] 5) ['a']
assert equal (tail-lines ['a'] 0) []

# ── the four states, in precedence order ────────────────────────────────
let exited: RunState = (status-of '0 12' 99 false true)
assert equal $exited.state 'exited'
assert equal $exited.code 0
assert equal $exited.secs 12
let running: RunState = (status-of '' 42 true true)
assert equal $running.state 'running'
assert equal $running.pid 42
assert equal (status-of '' 42 false true).state 'lost'
assert equal (status-of '' 0 false false).state 'none'
assert equal (state-line $exited) 'exited 0 in 12s'
assert equal (state-line (status-of '' 0 false false)) 'none — this label never ran'

print 'lib/tab ok — label grammar, paths, AppleScript, control filter, four states'
