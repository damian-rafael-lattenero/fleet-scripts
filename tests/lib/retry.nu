# tests/lib/retry.nu — the retry arm: a true probe answers on the first call,
# a false one ends at the deadline, and a probe that flips answers true.
#
# aliases: strict
# kind: unit
# kind: e2e
use std/assert
use ../../lib/retry.nu *

export type Stamp = datetime
export type TempFilePath = path
export type FlipFlag = bool

# 1. first-call success is free.
let t0: Stamp = (date now)
assert (retry-probe 2 {|| true }) 'a true probe answers immediately'
assert (((date now) - $t0) < 1sec) 'no backoff is paid on success'

# 2. never true: the deadline answers false.
assert (not (retry-probe 1 {|| false })) 'an expired budget answers false'

# 3. a probe that flips: the failure event drives the next attempt.
let counter: TempFilePath = (mktemp)
"" | save --force $counter
let flipped: FlipFlag = (retry-probe 3 {||
    "x\n" | save --append $counter
    (open --raw $counter | lines | length) >= 2
})
assert $flipped 'the probe answered true on a retry'
rm -f $counter

print 'retry ok — immediate, deadline and flipped answers hold'
