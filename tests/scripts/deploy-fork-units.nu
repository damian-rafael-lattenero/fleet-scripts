# deploy-fork-units.nu — the wrapper's pure half: the child's argument list
# and the banner suffix the mode selects. The build itself (and the app close)
# stays in deploy-all's e2e wave; nothing here spawns a process.
# covers: /Users/lattenero/Scripts/scripts/deploy-fork.nu
# kind: unit
use std/assert
use ../../scripts/deploy-fork.nu [flags-of mode-of]

type FastFlag = bool
type BuildFlags = list<string>
type ModeText = string

# 1. a full deploy passes --quit only; --fast adds --fast AFTER it, so the
# build still closes the app in both modes.
let full: BuildFlags = (flags-of false)
assert equal $full ['--quit']
let fast: BuildFlags = (flags-of true)
assert equal $fast ['--quit' '--fast'] 'quit comes first, fast second'
assert equal ($fast | length) 2 'each flag is its own argument, never one joined string'
assert equal ($fast | all {|f| not ($f | str contains ' ') }) true 'no flag carries a space'

# 2. the banner names the same mode the flags select.
let fullMode: ModeText = (mode-of false)
let fastMode: ModeText = (mode-of true)
assert equal $fullMode '' 'the full deploy says nothing extra'
assert equal $fastMode ' --fast' 'the fast banner carries the flag, leading space included'

print 'scripts/deploy-fork ok — the flag list and the banner mode'
