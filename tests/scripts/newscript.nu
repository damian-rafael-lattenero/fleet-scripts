# newscript.nu — the scaffold stamps the house shape into --into, the stamped
# file parses, and a second stamp refuses: the verb never overwrites.
use std/assert

let tmp: path = ($"($env.TMPDIR? | default /tmp)/newscript-(random uuid)")
mkdir $tmp
let SELF: string = ($env.FILE_PWD | path dirname | path dirname | path join 'scripts' 'newscript.nu')

# 1. the stamp: file lands, parses, carries a typed main.
let out: record = (do { ^nu $SELF demo-verb --into $tmp } | complete)
assert equal $out.exit_code 0 'the stamp succeeds'
let stamped: path = ($tmp | path join 'demo-verb.nu')
assert equal ($stamped | path type) 'file' 'the file lands at <into>/<name>.nu'
assert equal (nu-check $stamped) true 'the stamped script parses'
assert (($stamped | open --raw) | str contains 'def main') 'the stamped script carries a main'

# 2. never overwrites: the second stamp refuses.
let again: record = (do { ^nu $SELF demo-verb --into $tmp } | complete)
assert equal $again.exit_code 1 'a second stamp refuses (exit 1)'

# 3. the verb name is kebab-case only.
let bad: record = (do { ^nu $SELF "Demo Verb" --into $tmp } | complete)
assert equal $bad.exit_code 1 'a non-kebab name refuses'

^rm -rf $tmp
print 'scripts/newscript ok'
