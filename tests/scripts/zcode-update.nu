# zcode-update.nu --report-only end to end: the pins panel and the floating
# tools panel print, the closing line states the update-is-its-own-change law,
# and NO brew command runs — the two upgrade banners are the proof they did.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'zcode-update.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --report-only } | complete
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the panel must not error: ($run.stderr)"
assert equal $run.exit_code 0 'a read-only report exits 0'
let lines: Lines = ($run.stdout | lines)
assert (($lines | first) | str contains 'pins — they move ONLY with a tested fork/bot upgrade') 'the pins panel speaks first'
assert (not ($run.stdout | str contains '🔄')) '--report-only runs no brew update and no brew upgrade'
assert ($run.stdout | str contains 'floating — brew upgrade just refreshed these') 'the floating panel prints'
assert ($run.stdout | str contains 'electron (fork desktop)') 'the pins table carries the fork pin'
assert ($run.stdout | str contains 'gradle (bot wrapper)') 'the pins table carries the bot pin'
assert ($run.stdout | str contains 'nu-nightly') 'the floating table carries a live tool'
assert ($run.stdout | str contains '✅ done — updates are their own change: verify the apps BEFORE the next deploy') 'the closing law line'
print 'scripts/zcode-update ok — pins + floating panels, no brew command, closing law line'
