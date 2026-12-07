# tests/lib/session-memory.nu — the SessionStart memory core: the answer
# state ladder, the typed row parse and the one honest line per state.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/session-memory.nu *

# The state ladder: broken > garbage > empty > rows.
assert equal (answer-state 1 null) 'broken'
assert equal (answer-state 0 null) 'garbage'
assert equal (answer-state 0 'not json at all') 'garbage'
assert equal (answer-state 0 []) 'empty'
assert equal (answer-state 0 [[kind content]; [note hello]]) 'rows'

# The rows parse once, with defaults for a missing field.
let rows: MemoryRows = (parse-rows [[kind content]; [note hello]])
assert equal ($rows | length) 1
assert equal $rows.0.kind 'note'
assert equal $rows.0.content 'hello'
let sparse: MemoryRows = (parse-rows [[other]; [x]])
assert equal $sparse.0.kind 'unknown'
assert equal $sparse.0.content ''
assert equal (parse-rows null | length) 0 'a non-list answer has no rows'

# The render: one honest line per degraded state, rows otherwise.
assert equal (render-memory 'broken' []) 'brain degraded (CLI non-zero exit): recent memory unavailable this session.'
assert equal (render-memory 'garbage' []) 'brain degraded (unparseable answer): recent memory unavailable this session.'
assert equal (render-memory 'empty' []) 'brain has no recent memories.'
assert equal (render-memory 'rows' [{kind: 'note', content: 'hello'} {kind: 'fact', content: 'two'}]) "- [note] hello\n- [fact] two"

print 'session-memory ok — state ladder, typed rows and render hold'
