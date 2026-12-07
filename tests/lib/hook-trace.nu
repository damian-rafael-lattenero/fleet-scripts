# hook-trace unit: the pure core of the trace boundary — the persistent text
# cap, the session key that names a trace directory, and the 120 s prompt-reuse
# rule. Tests/scripts/trace.nu proves the files end to end; these are the
# invariants that hold without touching the trace root.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/hook-trace.nu [clip session-key reuse-of TracePromptState]

type Text = string
type Cap = int
type Key = string
type PromptId = string
type Sid = string
type EpochMs = int
type AgeMs = int
type PromptText = string

# ── clip: the persistent text cap, never an ellipsis ─────────────────────
assert equal (clip 'abcde' 5) 'abcde' 'exactly at the cap is untouched'
assert equal (clip 'abcdef' 5) 'abcde' 'one over the cap drops only the tail'
assert equal (clip 'abc' 10) 'abc' 'under the cap is untouched'
assert equal (clip '' 0) '' 'an empty text never grows'
assert equal (clip 'abcdef' 0) '' 'a zero cap keeps nothing'

# ── session-key: deterministic, 16 chars, and the no-session basis ───────
let one: Key = (session-key 'sess_alpha')
let two: Key = (session-key 'sess_alpha')
let other: Key = (session-key 'sess_beta')
assert equal $one $two 'the same sid always names the same directory'
assert equal ($other != $one) true 'two sids never share a trace directory'
assert equal ($one | str length) 16 'the key is a 16-char digest prefix'
assert equal (session-key '') (session-key 'no-session') 'an absent sid falls back to the no-session basis'
assert equal (($one | str contains 'sess_alpha')) false 'the raw sid never rides the key'

# ── reuse-of: the turn's later hooks reuse its prompt id ─────────────────
let nowMs: EpochMs = ((date now | into int) // 1_000_000)
let recent: AgeMs = 60_000
let stale: AgeMs = 121_000

assert equal (reuse-of null 'any prompt') '' 'no prior state means a new turn'
let fresh: TracePromptState = {atMs: ($nowMs - $recent), promptId: 'p-fresh', sid: 'sess_a', prompt: 'same prompt'}
assert equal (reuse-of $fresh 'same prompt') 'p-fresh' 'the same prompt inside the window reuses its id'
assert equal (reuse-of $fresh 'a different prompt') '' 'a changed prompt starts a new turn'
assert equal (reuse-of $fresh 'same prompt ') '' 'the reuse compares the exact trimmed text'
let old: TracePromptState = {atMs: ($nowMs - $stale), promptId: 'p-old', sid: 'sess_a', prompt: 'same prompt'}
assert equal (reuse-of $old 'same prompt') '' 'the 120 s window is a hard edge, not an approximation'
let boundary: TracePromptState = {atMs: ($nowMs - 120_000), promptId: 'p-edge', sid: 'sess_a', prompt: 'same prompt'}
assert equal (reuse-of $boundary 'same prompt') '' 'at the edge the window is already closed'

print 'hook-trace core ok — clip, session-key and the 120 s reuse window hold'
