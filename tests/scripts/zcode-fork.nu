# zcode-fork.nu — structural proof of a launcher that can close, swap and
# open: it parses, keeps the hub's relative uses only, and --print/--check
# answer from the live state without touching the app. The path is resolved
# from THIS file, so the proof holds in a worktree as well as in the hub.
# kind: e2e
use std/assert

type SelfPath = path
type HubPath = path
type ScriptPath = string
type SourceText = string
type Text = string
type ExitCode = int
type ProbeRun = record<exit_code: ExitCode, stdout: Text, stderr: Text>
type PathText = string
type Flag = bool
type VersionText = string
type ActionText = string
type BundleRoots = list<PathText>
type Pick = record<installed_path: PathText, installed_is_fork: Flag, installed_version: VersionText, built_path: PathText, built_is_fork: Flag, built_version: VersionText, running_bundles: BundleRoots, action: ActionText>

const SELF: SelfPath = (path self)
let HUB: HubPath = ($SELF | path expand | path dirname | path dirname | path dirname)
let SCRIPT: ScriptPath = ($HUB | path join 'scripts' 'zcode-fork.nu' | into string)

assert ($SCRIPT | path exists) "the script is in the hub"
assert (nu-check $SCRIPT) "the script parses"

let src: SourceText = (open --raw $SCRIPT)
# README rule: a script inside the hub imports its lib RELATIVELY; an absolute
# `use` here would mean the hub is cloning itself.
assert equal ($src | lines | where {|l| $l =~ '^use /' } | length) 0 "no absolute use"
assert str contains $src "use ./restart-zcode.nu" "reuses the fleet close ladder"
assert str contains $src "use ../lib/retry.nu" "bounded event wait"

# --print is the honest dry run: exit 0 + one JSON state record, no effects.
let probe: ProbeRun = (do { ^$nu.current-exe $SCRIPT --print } | complete)
assert equal $probe.exit_code 0 $"zcode-fork --print failed: ($probe.stderr)"
let pick: Pick = ($probe.stdout | from json)
let running: Flag = ($pick.installed_path in $pick.running_bundles)
let forkRunning: ActionText = (if $running { "already-running" } else { "open" })
let noFork: ActionText = (if $pick.built_is_fork { "reinstall" } else { "no-build" })
let expected: ActionText = (if $pick.installed_is_fork { $forkRunning } else { $noFork })
assert equal $pick.action $expected $"action ($pick.action) disagrees with the state"
assert ($pick.action in ["already-running" "open" "reinstall" "no-build"]) $"unknown action ($pick.action)"
assert ($pick.installed_version =~ '^\d+\.\d+') $"not a version: ($pick.installed_version)"

# --check reports the same state and exits 1 exactly when /Applications is not
# the fork (the state where this verb has repair work to do).
let check: ProbeRun = (do { ^$nu.current-exe $SCRIPT --check } | complete)
let wantCode: ExitCode = (if $pick.installed_is_fork { 0 } else { 1 })
assert equal $check.exit_code $wantCode $"check exit ($check.exit_code) disagrees with installed_is_fork ($pick.installed_is_fork)"

print "zcode-fork structural ok — print and check proven, app untouched"
