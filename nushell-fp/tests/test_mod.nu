# test_mod.nu — the one-import door: mod.nu must export every module without
# a name collision (a duplicate export dies at parse time, so this file
# parsing IS the pin).
# kind: unit
# kind: e2e
use std/assert
use ../mod.nu *

# representatives of the remaining families, straight through the import
assert equal (human-num 1500) '1.5K'
assert equal (run-capped 30sec {|| {exit_code: 0, stdout: 'ok', stderr: ''}}).stdout 'ok'

print "test_mod ok"
