#!/Users/lattenero/.local/bin/nu-nightly
# zcode-fork.nu — LAUNCH THE FORK (the app built from ~/Projects/ZCode on
# branch damian). The fork and the official ZCode share ONE bundle id
# (dev.zcode.app), so only one can run and the fork lives at
# /Applications/ZCode.app. An official upgrade can overwrite that bundle
# with the official build (measured 18/12: official 4.2.1 replaced fork
# 4.2.0), so this verb checks the state, reinstalls the last built fork app
# from packages/desktop/dist/mac-arm64/ZCode.app when /Applications is not
# the fork (no rebuild — build-install.nu --reinstall owns the swap, sign
# and open arc), closes any running ZCode when the bundle must change,
# opens /Applications/ZCode.app and proves a LIVE process from that bundle.
#
#   fleet zcode-fork            ensure the fork is installed, open it, verify
#   fleet zcode-fork --check    report the state; exit 1 when /Applications is not the fork
#   fleet zcode-fork --print    the state as JSON; no effects
#
# Run it from Ghostty (or a fleet tab), not the ZCode terminal: switching
# from the official app closes it. A missing build is never guessed — run
# `fleet deploy-fork` to build one first.
#
# aliases: strict

use ./restart-zcode.nu [parse-procs close-all CloseOutcome ProcRows]
use ../lib/log.nu [log-step]
use ../lib/retry.nu [retry-probe]

export type AppPath = string
export type AppPaths = list<AppPath>
export type FilePath = string
export type RelPath = string
export type MarkerText = string
export type VersionText = string
export type Pid = int
export type Pids = list<Pid>
export type PsOutput = string
export type LsofText = string
export type LsofLine = string
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type Flag = bool
export type ActionText = string
export type BundleRoot = string
export type BundleRoots = list<BundleRoot>
export type MaybeLine = oneof<LsofLine, nothing>
export type Seconds = int
export type ArgList = list<string>
export type State = record<installed_path: AppPath, installed_is_fork: Flag, installed_version: VersionText, built_path: AppPath, built_is_fork: Flag, built_version: VersionText, running_bundles: BundleRoots, action: ActionText>

const APP: AppPath = "/Applications/ZCode.app"
const BUILT: AppPath = "/Users/lattenero/Projects/ZCode/packages/desktop/dist/mac-arm64/ZCode.app"
const INSTALLER: FilePath = "/Users/lattenero/Projects/ZCode/scripts/build-install.nu"
const AGENT_REL: RelPath = "Contents/Resources/glm/zcode.cjs"
const LIVE_MARKER: MarkerText = "live_io_partial"
const RETRY_MARKER: MarkerText = "nextAttemptAtMs"
const LAUNCH_BUDGET: Seconds = 30

# The pure decision: what to do with the three facts (installed bundle is the
# fork, a built fork app exists, the fork is already the running process).
export def action-of [installedFork: Flag, builtFork: Flag, runningFork: Flag]: nothing -> ActionText {
    if $installedFork and $runningFork { return "already-running" }
    if $installedFork { return "open" }
    if $builtFork { return "reinstall" }
    "no-build"
}

# Pure: the `ps -axo pid=,comm=` output → the MAIN ZCode pids (helpers and
# CLI runners never match the exact comm ZCode).
export def main-pids-from [psOutput: PsOutput]: nothing -> Pids {
    let rows: ProcRows = (parse-procs $psOutput)
    $rows | where comm == "ZCode" | get pid
}

# Pure: an `lsof -Fn` text-segment answer → the bundle root the process
# really runs from (the text segment names the executable inside the bundle).
export def bundle-root-from [lsofText: LsofText]: nothing -> BundleRoot {
    let hit: MaybeLine = ($lsofText | lines
        | where {|line| $line =~ '/ZCode\.app/Contents/MacOS/ZCode$' }
        | get --optional 0
        | default null)
    if $hit == null { return "" }
    ($hit | str trim | str substring 1.. | path dirname | path dirname | path dirname)
}

# One marker probe: the fork carries literals the official build never ships
# (verify-deploy.nu uses the same markers). A missing file is not a fork.
def marker-in [file: FilePath, marker: MarkerText]: nothing -> Flag {
    if (($file | path type) != "file") { return false }
    log-step $"zcode-fork: probing ($file | path basename)"
    let {exit_code: $code}: ShellRun = (do { with-env {LC_ALL: "C"} { ^grep -a -q $marker $file } } | complete)
    $code == 0
}

def fork-bundle? [app: AppPath]: nothing -> Flag {
    let agent: FilePath = ($app | path join $AGENT_REL)
    if (marker-in $agent $LIVE_MARKER) { return true }
    marker-in $agent $RETRY_MARKER
}

def bundle-version [app: AppPath]: nothing -> VersionText {
    let plist: FilePath = ($app | path join "Contents/Info.plist")
    if not (($plist | path type) == "file") { return "" }
    log-step $"zcode-fork: reading version of ($app | path basename)"
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^defaults read $"($app)/Contents/Info" CFBundleShortVersionString } | complete)
    if $code != 0 { return "" }
    ($stdout | str trim)
}

def zcode-main-pids []: nothing -> Pids {
    log-step "zcode-fork: scanning ZCode main processes"
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^ps -axo pid=,comm= } | complete)
    if $code != 0 { return [] }
    main-pids-from $stdout
}

def bundle-of [pid: Pid]: nothing -> BundleRoot {
    log-step $"zcode-fork: probing bundle of pid ($pid)"
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^lsof -p $pid -a -d txt -Fn } | complete)
    if $code != 0 { return "" }
    bundle-root-from $stdout
}

def running-bundles []: nothing -> BundleRoots {
    let pids: Pids = (zcode-main-pids)
    if ($pids | is-empty) { return [] }
    $pids | each {|pid| bundle-of $pid } | where {|root| not ($root | is-empty) } | uniq
}

def state-of []: nothing -> State {
    let installedFork: Flag = (fork-bundle? $APP)
    let builtFork: Flag = (fork-bundle? $BUILT)
    let running: BundleRoots = (running-bundles)
    let runningFork: Flag = ($installedFork and ($APP in $running))
    {
        installed_path: $APP
        installed_is_fork: $installedFork
        installed_version: (bundle-version $APP)
        built_path: $BUILT
        built_is_fork: $builtFork
        built_version: (bundle-version $BUILT)
        running_bundles: $running
        action: (action-of $installedFork $builtFork $runningFork)
    }
}

# Close every ZCode process before a bundle switch: both apps share the
# bundle id, so a live one would make `open` bounce back into it.
def close-running [running: BundleRoots]: nothing -> Flag {
    if ($running | is-empty) { return true }
    print $"closing running ZCode to switch to the fork..."
    log-step $"zcode-fork: force-closing ZCode from ($running | str join ', ')"
    let {$ok, $lines}: CloseOutcome = (close-all)
    for line in $lines { print $"  ($line)" }
    $ok
}

def open-bundle [bundle: AppPath]: nothing -> Flag {
    log-step $"zcode-fork: opening ($bundle)"
    let {exit_code: $code, stderr: $err}: ShellRun = (do { ^open $bundle } | complete)
    if $code != 0 {
        print -e $"open ($bundle) failed: ($err | str trim)"
        return false
    }
    true
}

def await-fork []: nothing -> Flag {
    retry-probe $LAUNCH_BUDGET { $APP in (running-bundles) }
}

def check-state [state: State]: nothing -> nothing {
    if $state.installed_is_fork {
        print $"installed: fork ZCode ($state.installed_version) — ($APP) · built fork: ($state.built_version) · action: ($state.action)"
        return
    }
    print -e $"installed: NOT the fork — official ZCode ($state.installed_version) at ($APP) · fork build: ($state.built_version) at ($state.built_path) · action: ($state.action)"
    exit 1
}

def open-fork [state: State]: nothing -> nothing {
    let closed: Flag = (close-running $state.running_bundles)
    if not $closed {
        print -e "could not close every ZCode process — the fork was not opened"
        exit 1
    }
    let opened: Flag = (open-bundle $APP)
    if not $opened { exit 1 }
    log-step "zcode-fork: waiting for a live process from /Applications/ZCode.app"
    let live: Flag = (await-fork)
    if not $live {
        print -e $"open accepted ($APP) but no live ZCode process from that bundle appeared in ($LAUNCH_BUDGET) s — quit the official app and run zcode-fork again"
        exit 1
    }
    print $"launched fork ZCode ($state.installed_version) — ($APP)"
}

def reinstall-fork [state: State]: nothing -> nothing {
    print $"the installed ZCode is not the fork — official ($state.installed_version); reinstalling the last fork build ($state.built_version) from ($state.built_path)"
    log-step $"zcode-fork: delegating reinstall to ($INSTALLER)"
    let args: ArgList = ["--reinstall"]
    run-external $nu.current-exe $INSTALLER ...$args
    log-step "zcode-fork: installer returned; verifying a live process from /Applications/ZCode.app"
    let live: Flag = (await-fork)
    if not $live {
        print -e "the fork installer exited 0 but no live process from /Applications/ZCode.app is up"
        exit 1
    }
    let version: VersionText = (bundle-version $APP)
    print $"launched fork ZCode ($version) — ($APP)"
}

def no-build [state: State]: nothing -> nothing {
    print -e $"no fork build at ($state.built_path) — run fleet deploy-fork to build and install it"
    exit 1
}

def main [
    --print    # the state as JSON; no effects
    --check    # report the state; exit 1 when /Applications is not the fork
]: nothing -> nothing {
    let state: State = (state-of)
    if $print {
        print ($state | to json)
        return
    }
    if $check {
        check-state $state
        return
    }
    match $state.action {
        "already-running" => { print $"ZCode fork ($state.installed_version) is already running — ($APP)" }
        "open" => { open-fork $state }
        "reinstall" => { reinstall-fork $state }
        "no-build" => { no-build $state }
        _ => { print -e $"zcode-fork: unexpected action ($state.action)"; exit 1 }
    }
}
