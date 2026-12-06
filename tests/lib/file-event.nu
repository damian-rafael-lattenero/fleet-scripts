# tests/lib/file-event.nu — the creation-event wait: immediate when the file
# exists, true when the creation arrives inside the budget, false when the
# deadline expires. No probe loop: the fixture creates the file from a job.
# kind: unit
use std/assert
use ../../lib/file-event.nu *

# 1. already there: true without watching.
let dir1: path = (mktemp -d)
let present: path = ($dir1 | path join 'started')
touch $present
assert (await-created $present 100ms) 'an existing file answers immediately'

# 2. created later: the watch event answers true before the deadline.
let dir2: path = (mktemp -d)
let later: path = ($dir2 | path join 'started')
job spawn --auto-kill { sleep 250ms; touch $later } | ignore
assert (await-created $later 3sec) 'the creation event answers true'

# 3. never created: the deadline answers false.
let dir3: path = (mktemp -d)
let absent: path = ($dir3 | path join 'never')
assert (not (await-created $absent 300ms)) 'an expired budget answers false'
assert (not (await-created '/tmp/definitely-no-such-dir-xyz/started' 300ms)) 'a missing directory answers false, never a false start'

rm -rf $dir1 $dir2 $dir3
print 'file-event ok — immediate, event, and deadline answers hold'
