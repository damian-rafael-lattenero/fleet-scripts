# test_mod.nu — the one-import door: mod.nu must export every module without
# a name collision (a duplicate export dies at parse time, so this file
# parsing IS the pin).
use std/assert
use ../mod.nu *

# one representative value per remaining family, straight through the single
# import — each in its TRUE signature (the tests are the laws)
assert equal (some 1) {tag: "some", value: 1}
assert equal ((none) | option-match {|x| $x} {|| 0}) 0
assert equal (human-num 1500) '1.5K'
assert equal (run-capped 30sec {|| {exit_code: 0, stdout: 'ok', stderr: ''}}).stdout 'ok'

print "test_mod ok"
