# structural.nu — the proofs of the structural helper itself: the exemption
# patterns, the `# covers:` parser, and the three findings it can raise. Its
# fixtures are written to a temp dir, so the test is self-contained.
#
# aliases: strict
# kind: unit
# kind: e2e
use std/assert
use ../../lib/structural.nu *

export type TempDir = path
export type ScriptPath = path
export type Newline = string

let tmp: TempDir = ($"($env.TMPDIR? | default /tmp)/structural-(random uuid)")
mkdir $tmp
let nl: Newline = (char nl)

# 1. a clean script is clean (the shebang resolves through PATH).
let good: ScriptPath = ($tmp | path join 'good.nu')
(['#!/usr/bin/env nu' 'print 1'] | str join $nl) | save -f $good
assert equal (findings [$good]) []

# 2. a parse error is reported as such.
let broken: ScriptPath = ($tmp | path join 'broken.nu')
'def ( {' | save -f $broken
assert equal ((findings [$broken] | get 0.reason)) 'parse'

# 3. a stale pre-hub import is caught (the module is gone, so the parse leg
#    fires too — both reasons are honest).
let stale: ScriptPath = ($tmp | path join 'stale.nu')
(['use /Users/lattenero/Projects/nushell-fp/mods/log.nu *' 'print 1'] | str join $nl) | save -f $stale
assert (((findings [$stale]) | get reason) | any {|r| $r == 'stale-import'})

# 4. a shebang naming a missing interpreter is caught.
let nointerp: ScriptPath = ($tmp | path join 'nointerp.nu')
(['#!/nope/nu' 'print 1'] | str join $nl) | save -f $nointerp
assert (((findings [$nointerp]) | get reason) | any {|r| $r == 'shebang'})

# 5. a 0-byte file is a finding-free survivor, not a crash (measured 29/11:
#    lines | first on an empty file answered null and died on the annotation).
let empty: ScriptPath = ($tmp | path join 'empty.nu')
'' | save -f $empty
assert equal (findings [$empty]) []

^rm -rf $tmp
print "lib/structural ok"
