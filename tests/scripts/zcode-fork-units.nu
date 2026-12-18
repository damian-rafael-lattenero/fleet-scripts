# zcode-fork-units.nu — the launcher's pure core: the action table, the ps
# parser for the MAIN ZCode pids, and the lsof text-segment answer to the
# bundle root. Nothing here reads the live machine.
# covers: /Users/lattenero/Scripts/scripts/zcode-fork.nu
# kind: unit
use std/assert
use ../../scripts/zcode-fork.nu [action-of main-pids-from bundle-root-from]

type PsText = string
type PidList = list<int>
type LsofText = string
type ActionText = string

# 1. the action table: installed fork + running fork → already-running;
# installed fork alone → open; a built fork only → reinstall; else no-build.
# A running official process never turns an installed official into a fork.
assert equal "already-running" (action-of true true true) "the installed fork is the running process"
assert equal "already-running" (action-of true false true) "runningFork alone still needs the installed fork"
assert equal "open" (action-of true false false) "installed fork not running → open"
assert equal "reinstall" (action-of false true false) "official installed with a built fork → reinstall"
assert equal "reinstall" (action-of false true true) "a running official is not the fork; reinstall"
assert equal "no-build" (action-of false false false) "official installed and nothing built → no-build"
assert equal "no-build" (action-of false false true) "no built fork means no action even if a process is up"

# 2. padded ps output: only the exact comm ZCode becomes a main pid; helpers
# and CLI runners never match.
let ps: PsText = "  6245 ZCode\n 6260 /Applications/ZCode.app/Contents/Frameworks/ZCode Helper.app/Contents/MacOS/ZCode Helper\n  700 zcode-cli\n  800 Ghostty\n 9583 ZCode\n"
let pids: PidList = (main-pids-from $ps)
assert equal $pids [6245 9583] "the padded main pids parse whole"
assert equal (main-pids-from "   \nnot a pid line\n") [] "noise yields no main pids"

# 3. lsof -Fn text segment: the n-line ending /ZCode.app/Contents/MacOS/ZCode
# is the real bundle; a helper or an empty answer is the empty root.
let lsof: LsofText = "p68368\nf1\nn/Applications/ZCode.app/Contents/MacOS/ZCode\nf2\nn/System/Library/Frameworks/AppKit.framework/AppKit\n"
assert equal "/Applications/ZCode.app" (bundle-root-from $lsof) "the app bundle root"
let volume: LsofText = "p42\nf1\nn/Volumes/ZCode 4.2.1-arm64/ZCode.app/Contents/MacOS/ZCode\n"
assert equal "/Volumes/ZCode 4.2.1-arm64/ZCode.app" (bundle-root-from $volume) "a mounted volume bundle root"
let helper: LsofText = "p43\nf1\nn/Applications/ZCode.app/Contents/Resources/tools/ripgrep/rg\n"
assert equal "" (bundle-root-from $helper) "a bundle helper is not the app root"
assert equal "" (bundle-root-from "") "an empty answer is the empty root"

print "scripts/zcode-fork units ok — action table, main pids, bundle root"
