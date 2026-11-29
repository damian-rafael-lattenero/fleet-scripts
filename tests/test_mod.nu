# test_mod.nu — the one-import door: mod.nu must export every module without
# a name collision (a duplicate export dies at parse time, so this file
# parsing IS the pin).
use std/assert
use ../mod.nu *

# one representative value per family, straight through the single import —
# each in its TRUE signature (the tests are the laws)
assert equal ({a: {b: 1}} | get-in [a b] 0) 1
assert equal (do (do (curry2 {|a: int, b: int| $a + $b}) 1) 2) 3
assert equal ([{n: 1} {n: 2}] | fold-map {|r| $r.n} (monoid-sum)) 3
assert equal (attempt {|| 'ok' }) (ok 'ok')

print "test_mod ok"
