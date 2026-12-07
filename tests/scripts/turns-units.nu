# turns-units.nu — the verb's pure argv projection: the default slice opens at
# local midnight, an explicit --since passes through, and the optional filters
# ride in a fixed order with --json last. The tool itself is exercised by
# turns.nu's e2e test; nothing here spawns node.
# covers: /Users/lattenero/Scripts/scripts/turns.nu
# kind: unit
use std/assert
use ../../scripts/turns.nu [since-arg tool-args]

type SinceText = string
type UntilText = string
type SessionText = string
type JsonFlag = bool
type Clock = datetime
type ToolArgs = list<string>

# 1. the slice start: an explicit --since is taken verbatim; the empty one is
# local midnight of the injected clock (the test never reads the real clock).
let fixed: Clock = ('2026-12-06T13:45:00' | into datetime)
let explicit: SinceText = (since-arg '2026-11-29T20:00' $fixed)
assert equal $explicit '2026-11-29T20:00' 'an explicit since passes through untouched'
let midnight: SinceText = (since-arg '' $fixed)
assert equal $midnight '2026-12-06T00:00' 'the default slice starts at local midnight'

# 2. the argv: --since always, then --until, then --session, then --json —
# the adjacent flag/value pairs the tool parses.
let bare: ToolArgs = (tool-args '2026-12-06T00:00' '' '' false)
assert equal $bare ['--since' '2026-12-06T00:00'] 'no filter, no json: only the since pair'
let until: ToolArgs = (tool-args 's' '2026-12-07T00:00' '' false)
assert equal $until ['--since' 's' '--until' '2026-12-07T00:00'] 'until follows since'
let session: ToolArgs = (tool-args 's' '' 'improving_kap' false)
assert equal $session ['--since' 's' '--session' 'improving_kap'] 'session follows the optional until'
let full: ToolArgs = (tool-args 's' 'u' 'abc' true)
assert equal $full ['--since' 's' '--until' 'u' '--session' 'abc' '--json'] 'json closes the argv'
let justJson: ToolArgs = (tool-args 's' '' '' true)
assert equal $justJson ['--since' 's' '--json'] 'an empty filter adds no flag'

print 'scripts/turns ok — the default slice and the tool argv order'
