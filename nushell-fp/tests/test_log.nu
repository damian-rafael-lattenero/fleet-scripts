# test_log.nu — the receipt voice for mods/log.nu.
# kind: e2e
use std/assert
use ../mods/log.nu *

type TempPath = path

# one call: the line lands on the file with a trailing newline
let tmp: TempPath = (mktemp -t logtestXXXXXX)
emit-to $tmp "first line"
assert equal (open --raw $tmp) "first line\n"

# appends accumulate — the receipt survives the terminal
emit-to $tmp "second line"
assert equal (open --raw $tmp) "first line\nsecond line\n"

^rm $tmp
print "test_log ok"
