# json-lines.nu — the shared JSON-lines parse: objects survive, garbage and
# blank lines die. 0.117's `from json` is LENIENT (a non-JSON line answers the
# string itself), so the record filter is the whole honesty of this function.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/json-lines.nu *

export type Newline = string

# Text is built by joining literal lines: single-quoted nushell strings do not
# interpret \n, and that trap would make the fixture one giant garbage line.
let nl: Newline = (char nl)

# 1. one object per line, in order, as records.
let two: JsonRecords = (record-lines (['{"a":1}' '{"a":2}'] | str join $nl))
assert equal ($two | length) 2
assert equal ($two | get 0.a) 1
assert equal ($two | get 1.a) 2

# 2. garbage and blanks are dropped, never surfaced as strings.
let mixed: JsonRecords = (record-lines (['{"a":1}' 'not json' '' '   ' '{"a":2}'] | str join $nl))
assert equal ($mixed | length) 2
assert equal ($mixed | each {|r| $r.a}) [1 2] "the survivors are the two objects"

# 3. a bare JSON array or scalar is not a record line (the ledger wants objects).
assert equal (record-lines '[1,2,3]') []
assert equal (record-lines '42') []

# 4. empty input answers [].
assert equal (record-lines '') []

# ── json-or-null: the shape-checked parse — wrong shape or non-JSON → null ──
assert equal ('{"a":1}' | json-or-null "record") {a: 1}
assert equal ('not json at all' | json-or-null "record") null
assert equal ('"just a string"' | json-or-null "record") null
assert equal ('[1,2]' | json-or-null "list") [1 2]
assert equal ('[1,2]' | json-or-null "record") null
assert equal ('{"a":1}' | json-or-null "list") null
assert equal ('' | json-or-null "list") null
# an array of uniform records describes as table<...> — a "list" payload
# takes both prefixes (measured 29/11 on the brain's memory recent)
assert equal ('[{"a":1},{"a":2}]' | json-or-null "list") [{a: 1} {a: 2}]
assert equal ('[{"a":1}]' | json-or-null "record") null

print "lib/json-lines ok"
