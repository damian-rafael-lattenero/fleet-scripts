# deploy-fork-units.nu — the wrapper's pure half: the child's argument list
# and the banner suffix the mode selects. The build itself (and the app close)
# stays in deploy-all's e2e wave; nothing here spawns a process.
# covers: /Users/lattenero/Scripts/scripts/deploy-fork.nu
# kind: unit
use std/assert
use ../../scripts/deploy-fork.nu [flags-of mode-of]

type CompleteFlag = bool
type BuildFlags = list<string>
type ModeText = string

# 1. the default deploy passes --quit only (build-install is fast by default);
#    --complete adds --complete AFTER it, so the build still closes the app in
#    both modes.
let fast: BuildFlags = (flags-of false)
assert equal $fast ['--quit'] 'the default keeps the fast build'
let complete: BuildFlags = (flags-of true)
assert equal $complete ['--quit' '--complete'] 'quit comes first, complete second'
assert equal ($complete | length) 2 'each flag is its own argument, never one joined string'
assert equal ($complete | all {|f| not ($f | str contains ' ') }) true 'no flag carries a space'

# 2. the banner names the same mode the flags select.
let fastMode: ModeText = (mode-of false)
let completeMode: ModeText = (mode-of true)
assert equal $fastMode ' --fast (default, app dir only)' 'the default banner names the fast path'
assert equal $completeMode ' --complete (full dmg+zip)' 'the complete banner carries the flag'

print 'scripts/deploy-fork ok — the flag list and the banner mode'
