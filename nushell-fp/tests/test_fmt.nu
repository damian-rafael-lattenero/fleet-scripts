# test_fmt.nu — the number law ladder for mods/fmt.nu.
# kind: unit
use std/assert
use ../mods/fmt.nu *

# raw rung
assert equal (human-num 0) "0"
assert equal (human-num 42) "42"
assert equal (human-num 999) "999"
# K rung
assert equal (human-num 1000) "1K"
assert equal (human-num 1234) "1.23K"
assert equal (human-num 300000) "300K"
assert equal (human-num 999999) "1000K"
# M rung fires AT the boundary — never 1000K once we reach the million
assert equal (human-num 1000000) "1M"
assert equal (human-num 3183196) "3.18M"
assert equal (human-num 300000000) "300M"
# trailing zeros trimmed
assert equal (human-num 2000000) "2M"
assert equal (human-num 2100000) "2.1M"

# hard-wrap: the unbreakable-token chunker (spaces, never newlines)
assert equal (hard-wrap "short token" 35) "short token"
assert equal (hard-wrap "com.zaxxer.hikari.pool.HikariPool.createTimeoutException" 35) "com.zaxxer.hikari.pool.HikariPool.c reateTimeoutException"
assert equal (hard-wrap "at com.zaxxer.hikari.pool.HikariPool.createTimeoutException(HikariPool.java:714)" 35) "at com.zaxxer.hikari.pool.HikariPool.c reateTimeoutException(HikariPool.ja va:714)"
assert equal (hard-wrap "ab" 1) "a b"
assert equal (hard-wrap "" 35) ""

print "test_fmt ok"
