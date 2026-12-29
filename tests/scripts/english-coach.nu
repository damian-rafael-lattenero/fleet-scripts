#!/opt/homebrew/bin/nu
# english-coach.nu test — the coaching hook's pure gate, against the
# registered hook path. The e2e leg of the hooks family lives in
# machine-scripts.nu; this file carries the unit kind the coverage law
# requires for a script with a main.
# kind: unit
# covers: /Users/lattenero/Scripts/scripts/hooks/english-coach.nu
use std/assert
use /Users/lattenero/Scripts/lib/log.nu log-step
use /Users/lattenero/Scripts/scripts/hooks/english-coach.nu *

log-step 'english-coach test: the substance gate cases'

assert equal (substantive? 'add the hook now') true 'a normal prompt is substantive'
assert equal (substantive? '   hook   ') true 'a whitespace-padded prompt is substantive'
assert equal (substantive? '') false 'an empty prompt is not a prompt'
assert equal (substantive? '   ') false 'a blank prompt is not a prompt'
assert equal (substantive? '🤖') true 'an emoji-only prompt still reaches the model'

print 'english-coach test ok — the substance gate holds (5 cases)'
