# newscript.nu — the scaffold stamps the house shape into --into, the stamped
# file parses, and a second stamp refuses: the verb never overwrites.
# kind: e2e
use std/assert

type TmpDir = path
type ScriptPath = string
type StampedFile = path
type Run = record<exit_code: int, stdout: string, stderr: string>

let tmp: TmpDir = ($"($env.TMPDIR? | default /tmp)/newscript-(random uuid)")
mkdir $tmp
let SELF: ScriptPath = ($env.FILE_PWD | path dirname | path dirname | path join 'scripts' 'newscript.nu')

# 1. the stamp: file lands, parses, carries a typed main.
let out: Run = (do { ^nu $SELF demo-verb --into $tmp } | complete)
assert equal $out.exit_code 0 'the stamp succeeds'
let stamped: StampedFile = ($tmp | path join 'demo-verb.nu')
assert equal ($stamped | path type) 'file' 'the file lands at <into>/<name>.nu'
assert equal (nu-check $stamped) true 'the stamped script parses'
assert (($stamped | open --raw) | str contains 'def main') 'the stamped script carries a main'

# 2. never overwrites: the second stamp refuses.
let again: Run = (do { ^nu $SELF demo-verb --into $tmp } | complete)
assert equal $again.exit_code 1 'a second stamp refuses (exit 1)'

# 3. the verb name is kebab-case only.
let bad: Run = (do { ^nu $SELF "Demo Verb" --into $tmp } | complete)
assert equal $bad.exit_code 1 'a non-kebab name refuses'

# 4. the reuse gate: a name sharing a hub verb part refuses without --distinct;
#    --distinct stamps it anyway; nothing is written when the gate refuses.
let closeRun: Run = (do { ^nu $SELF deploy-x --into $tmp } | complete)
assert equal $closeRun.exit_code 1 'a near-verb name refuses without --distinct'
assert ($closeRun.stderr | str contains 'close existing verbs') 'the refusal names the close verbs'
assert ($closeRun.stderr | str contains 'deploy-bot') 'an existing deploy verb is listed'
assert equal (($tmp | path join 'deploy-x.nu') | path exists) false 'nothing is written when the gate refuses'
let distinctRun: Run = (do { ^nu $SELF deploy-x --distinct --into $tmp } | complete)
assert equal $distinctRun.exit_code 0 '--distinct lets the new verb through'
assert equal (($tmp | path join 'deploy-x.nu') | path exists) true 'the distinct verb lands'

^rm -rf $tmp
print 'scripts/newscript ok'
