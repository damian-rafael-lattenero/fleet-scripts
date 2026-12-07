# zcode-original.nu — structural proof of a script that LAUNCHES an app, so the
# test never opens one: it parses, it keeps the hub's single relative `use`,
# and --print answers with a tagged candidate (or the honest refusal) without
# touching the app. The path is resolved from THIS file (the house idiom), so
# the proof holds in a worktree as well as in the hub.
# kind: e2e
use std/assert

type SelfPath = path
type HubPath = path
type ScriptPath = string
type SourceText = string
type Probe = record<exit_code: int, stdout: string, stderr: string>
# boundary: zcode-original --print stdout is untrusted process output; parsed into Pick immediately.
type Pick = record<kind: string, version: string, path: string>

const SELF: SelfPath = (path self)
let HUB: HubPath = ($SELF | path expand | path dirname | path dirname | path dirname)
let SCRIPT: ScriptPath = ($HUB | path join 'scripts' 'zcode-original.nu' | into string)

assert ($SCRIPT | path exists) "the script is in the hub"
assert (nu-check $SCRIPT) "the script parses"

let src: SourceText = (open --raw $SCRIPT)
# README rule: a script inside the hub imports its lib RELATIVELY; an absolute
# `use` here would mean the hub is cloning itself.
assert equal ($src | lines | where {|l| $l =~ '^use /' } | length) 0 "no absolute use"
assert str contains $src "use ../lib/versions.nu *"

# --print is the honest dry run: exit 0 + one tagged record when the machine
# carries an official build, exit 1 + the refusal text when it carries none.
let probe: Probe = (do { ^nu $SCRIPT --print } | complete)
assert ($probe.exit_code in [0 1]) $"unexpected exit ($probe.exit_code): ($probe.stderr)"
if $probe.exit_code == 1 {
    assert str contains $probe.stderr "no official ZCode found" $probe.stderr
} else {
    # boundary: zcode-original --print stdout is untrusted process output; parsed into Pick immediately.
    let pick: Pick = ($probe.stdout | from json)
    assert ($pick.kind in ["volume" "app" "dmg"]) $pick.kind
    assert ($pick.version =~ '^\d+\.\d+') $"not a version: ($pick.version)"
    assert ($pick.kind == "dmg" or ($pick.path | path exists)) $"dead candidate path: ($pick.path)"
}

# --print --version pins the answer to one version and stays hermetic: the local
# candidate for that version answers with it, an absent version refuses with the
# honest text. Neither path touches the network.
let pinned: Probe = (do { ^nu $SCRIPT --print --version 4.0.0 } | complete)
assert ($pinned.exit_code in [0 1]) $"unexpected exit ($pinned.exit_code): ($pinned.stderr)"
if $pinned.exit_code == 0 {
    let pinned_pick: Pick = ($pinned.stdout | from json)
    assert ($pinned_pick.version == "4.0.0") $"pinned answer is ($pinned_pick.version), not 4.0.0"
} else {
    assert str contains $pinned.stderr "4.0.0" $pinned.stderr
}

let absent: Probe = (do { ^nu $SCRIPT --print --version 9.9.9 } | complete)
assert ($absent.exit_code == 1) "an absent version refuses with exit 1"
assert str contains $absent.stderr "9.9.9" $absent.stderr

print "zcode-original structural ok — print path proven, app untouched"