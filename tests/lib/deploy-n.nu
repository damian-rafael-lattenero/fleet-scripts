# deploy-n.nu — the pure-core proofs of lib/deploy-n.nu: the catalog, the
# selection state (toggle, wrap-around move), the key table, the frame and
# the picked verbs. The screen and the children belong to the script.
#
# aliases: strict
# kind: unit
# covers: /Users/lattenero/Scripts/scripts/deploy-n.nu
use std/assert
use ../../lib/deploy-n.nu *

export type Names = list<AppName>
export type Texts = list<LineText>

# 1. the catalog: four rows in screen order, each naming the hub wrapper.
let names: Names = ($APPS | get name)
assert equal $names [zcode brain bot whatsdigest]
let catalog_verbs: Names = ($APPS | get verb)
assert equal $catalog_verbs [deploy-fork deploy-brain deploy-bot deploy-whatsapp]
assert equal ($APPS | length) 4

# 2. the initial state: one Pick per app, catalog order, every box off, the
#    cursor on the first row.
let start: State = (initial $APPS)
assert equal $start.cursor 0
assert equal ($start.picks | length) 4
assert equal ($start.picks | get app | get name) $names
assert equal ($start.picks | where {|pick| $pick.on} | length) 0

# 3. toggle: exactly the cursor row flips, and flipping twice returns the
#    whole state to where it was.
let second: State = (move $start 1)
let flipped: State = (toggle $second)
assert equal ($flipped.picks | where {|pick| $pick.on} | get app | get name) [brain]
assert equal (toggle $flipped) $second

# 4. move: the cursor wraps at both ends and never leaves the pick list.
assert equal (move $start 4 | get cursor) 0
assert equal (move $start (-1) | get cursor) 3
assert equal (move (move $start 3) 1 | get cursor) 0

# 5. the key table: the accepted keys, ctrl-c, and everything else.
assert equal (action-of ' ' []) 'toggle'
assert equal (action-of 'up' []) 'up'
assert equal (action-of 'down' []) 'down'
assert equal (action-of 'enter' []) 'commit'
assert equal (action-of 'esc' []) 'cancel'
assert equal (action-of 'q' []) 'cancel'
assert equal (action-of 'c' ['keymodifiers(control)']) 'cancel'
assert equal (action-of 'x' []) 'ignore'
assert equal (action-of 'c' []) 'ignore'

# 6. apply: the action is the only transition; commit, cancel and an unknown
#    key leave the state untouched (the caller decides what they MEAN).
assert equal (apply (move $start 1) 'toggle' | get picks | where {|pick| $pick.on} | get app | get name) [brain]
assert equal (apply $second 'commit') $second
assert equal (apply $second 'cancel') $second
assert equal (apply $second 'ignore') $second
assert equal (apply (move $start 1) 'up' | get cursor) 0
assert equal (apply (move $start 1) 'down' | get cursor) 2

# 7. the plan: chosen rows keep catalog order (never click order), and the
#    footer spells the wrapper names out.
let zcode_on: State = (toggle $start)
let plan: State = (toggle (move $zcode_on 2))
assert equal (chosen $plan | get name) [zcode bot]
assert equal (picked-verbs $plan) [deploy-fork deploy-bot]
assert equal (chosen $start | length) 0
assert equal (picked-verbs $start) []

# 8. the frame: help, a blank, four rows with cursor and box, a blank, and
#    the plan — the cursor is the only thing that moves.
let lines: Texts = (frame $plan)
assert equal ($lines | length) 8
assert str contains $lines.0 'space toggles'
assert str contains $lines.0 'enter deploys'
assert equal $lines.1 ''
assert equal $lines.2 '  [x] zcode'
assert equal $lines.3 '  [ ] brain'
assert equal $lines.4 '> [x] bot'
assert equal $lines.5 '  [ ] whatsdigest'
assert equal $lines.6 ''
assert equal $lines.7 'picked: deploy-fork deploy-bot'
let idle: Texts = (frame $start)
assert equal $idle.2 '> [ ] zcode'
assert equal $idle.7 'picked: nothing'

# 9. the receipt shapes: one green sentence, and one sentence per failure.
assert equal (summary 3 []) '✅ deploy-n done — 3 deploys green'
let failures: Failures = [{name: 'bot', verb: 'deploy-bot', code: 3}]
assert equal (summary 3 $failures) '🛑 deploy-n: 1 of 3 failed'
assert equal (failure-line {name: 'bot', verb: 'deploy-bot', code: 3}) '❌ bot deploy-bot exit code 3'

print 'lib/deploy-n ok'
