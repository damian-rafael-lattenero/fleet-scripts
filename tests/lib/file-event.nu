# tests/lib/file-event.nu — the creation-event wait: immediate when the file
# exists, true when the creation arrives inside the budget, false when the
# deadline expires. No probe loop: the fixture creates the file from a job.
#
# aliases: strict
# kind: unit
# kind: e2e
use std/assert
use ../../lib/file-event.nu *

export type TempDir = path
export type WatchedPath = path
export type ProgramText = string

# 1. already there: true without watching.
let dir1: TempDir = (mktemp -d)
let present: WatchedPath = ($dir1 | path join 'started')
touch $present
assert (await-created $present 100ms) 'an existing file answers immediately'

# 2. created later: the watch event answers true before the deadline. The
# writer job is chained on a second file event, never on a duration: the test
# touches the trigger, the job sees it and creates the watched file.
let dir2: TempDir = (mktemp -d)
let later: WatchedPath = ($dir2 | path join 'started')
let trigger: WatchedPath = ($dir2 | path join 'fire')
job spawn --auto-kill { await-created $trigger 10sec | ignore; touch $later } | ignore
touch $trigger
assert (await-created $later 10sec) 'the creation event answers true'

# 3. never created: the deadline answers false.
let dir3: TempDir = (mktemp -d)
let absent: WatchedPath = ($dir3 | path join 'never')
assert (not (await-created $absent 300ms)) 'an expired budget answers false'
assert (not (await-created '/tmp/definitely-no-such-dir-xyz/started' 300ms)) 'a missing directory answers false, never a false start'

# 4. the backoff schedule is a pure value: it doubles, and the last step is
# the remainder, so the sum is the cap exactly.
let steps: Budgets = (backoff-steps 30sec 10min)
assert equal ($steps | each {|d| $d | into int }) [30000000000 60000000000 60000000000 60000000000 60000000000 60000000000 60000000000 60000000000 60000000000 60000000000 30000000000] '30s then the 60s ceiling, remainder last'
assert equal ($steps | reduce --fold 0sec {|d, acc| $acc + $d }) 10min 'the schedule never exceeds the cap'
assert equal ((backoff-steps 30sec 20min) | length) 21 'a larger cap only extends the schedule'

# 5. the backoff wait answers on the first attempt when the marker exists,
# and false when the cap expires with no event.
let dir4: TempDir = (mktemp -d)
let marker: WatchedPath = ($dir4 | path join 'run.status')
'0 65' | save -f $marker
assert (await-created-by-backoff $marker 50ms 200ms) 'an existing marker answers the first attempt'
let never: WatchedPath = ($dir4 | path join 'never')
assert (not (await-created-by-backoff $never 50ms 150ms)) 'the cap is the failure branch'

# 6. broadcast: two PROCESSES wait on the same marker and both answer from ONE
# creation — a watch is a per-process kernel subscription, so the file notifies
# every subscriber; the marker itself is the event id (its name is the topic).
# Two processes, not two jobs: await-created's watcher signals the process main
# mailbox, so nesting it inside a job (where recv reads the job's mailbox) is
# out of its jurisdiction.
let dir5: TempDir = (mktemp -d)
let shared: WatchedPath = ($dir5 | path join 'run.status')
let waiter: WatchedPath = ($dir5 | path join 'waiter.nu')
let program: ProgramText = ([
    'use /Users/lattenero/Scripts/lib/file-event.nu *'
    'if (await-created $env.MARKER 10sec) { "seen" | save -f $env.RESULT }'
] | str join (char nl))
$program | save -f $waiter
let sawA: WatchedPath = ($dir5 | path join 'a.saw')
let sawB: WatchedPath = ($dir5 | path join 'b.saw')
$env.MARKER = ($shared | into string)
$env.RESULT = ($sawA | into string)
job spawn --auto-kill { ^$nu.current-exe $waiter } | ignore
$env.RESULT = ($sawB | into string)
job spawn --auto-kill { ^$nu.current-exe $waiter } | ignore
'0 1' | save -f $shared
assert (await-created $sawA 10sec) 'waiter A saw the creation'
assert (await-created $sawB 10sec) 'waiter B saw the same creation'

rm -rf $dir1 $dir2 $dir3 $dir4 $dir5
print 'file-event ok — immediate, event, deadline, backoff and broadcast answers hold'
