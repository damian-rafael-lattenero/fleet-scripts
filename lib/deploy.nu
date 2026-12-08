# The fleet's shared deploy core: launchctl + announce + the two wait laws
# (path existence, freshness/arming). It was born inside zcode-bot-kotlin
# (the 2/11 migration) and MOVED HERE on 24/11 — ten importers across three
# repos read it, so the bot was the wrong home (an inverted dependency the
# hub's census exposed).
#
# Every helper is typed and pure where it can be; the effects (launchctl,
# files) live at the edge of the script that calls them. Consumers import it
# with one absolute line:
#   use /Users/lattenero/Scripts/lib/deploy.nu *
#
# aliases: strict

# The announce rung lives in nushell-fp (single source, audit wave 6): the
# 10/11 lesson (a null param is a PARSE error) and the silent-by-design law
# ride that module. Imported here so `announce` keeps the same call.
use /Users/lattenero/Scripts/nushell-fp/mods/telegram.nu send-telegram
use ./log.nu [log-step]
use ./retry.nu [retry-probe]

export type MessageText = string
export type HtmlText = string
export type LabelName = string
export type RepoPath = string
export type HomePath = path
export type PlistPath = path
export type PathText = string
export type DirText = string
export type BaseText = string
export type StablePath = path
export type RenderedText = string
export type UserId = string
export type TimeoutMs = int
export type SinceMs = int
export type ModifiedNs = int
export type Deadline = duration
export type Count = int
export type BudgetSeconds = int
export type LineText = string
export type Lines = list<LineText>
export type OkFlag = bool
export type SeenFlag = bool
export type JobId = int
export type ExitCode = int
export type StdoutText = string
export type StderrText = string

# The one `complete` record the launchctl edges read.
export type RunRecord = record<exit_code: ExitCode, stdout: StdoutText, stderr: StderrText>

# The `watch` event the two wait helpers classify: a path is all they read.
export type WatchEvent = record<path: PathText>

export def log [msg: MessageText]: nothing -> nothing {
    print $"[deploy] ($msg)"
}

export def step [msg: MessageText]: nothing -> nothing {
    print $"\n==> ($msg)"
}

# One-shot Telegram announce, independent of the app and of the bot's
# transport: token/chat come from the config the poller itself reads. The
# announcement NEVER breaks the caller (do -i + catch). THE PHASES' VOICE:
# the phone must never sit blind through a build (measured 4/11 — the owner
# read silence for minutes). NOT hooked into `step`: the recorder's and the
# comparator's deploys use step too and must not speak.
export def announce [text: MessageText]: nothing -> nothing {
    send-telegram $text
}

# THE LOUD VOICE (the owner's order, 10/11: «al finalizar cada script un
# aviso bien llamativo»): HTML bold so the END of a deploy (and every
# failure) cannot be skimmed past in the chat. Same never-breaks contract.
export def announce-loud [html: HtmlText]: nothing -> nothing {
    send-telegram --html $html
}

export def die [msg: MessageText]: nothing -> nothing {
    print -e $"✗ ($msg)"
    exit 1
}

export def user-id []: nothing -> UserId {
    (^id -u | str trim)
}

export def agent-loaded [label: LabelName]: nothing -> OkFlag {
    let r: RunRecord = (do { ^launchctl print $"gui/(user-id)/($label)" } | complete)
    $r.exit_code == 0
}

# The one bootout attempt, and its honest warning.
def bootout-once [label: LabelName]: nothing -> nothing {
    let r: RunRecord = (do { ^launchctl bootout $"gui/(user-id)/($label)" } | complete)
    if $r.exit_code != 0 {
        print -e $"⚠ bootout ($label) failed: ($r.stderr | str trim)"
    }
}

export def bootout-agent [label: LabelName]: nothing -> nothing {
    if (agent-loaded $label) {
        bootout-once $label
    }
}

# A label can sit in launchd's persistent DISABLED list (the retired
# Python healer left com.zcode.bot-healer there). bootstrap then answers
# error 5 — "Input/output error", a lie about the cause — until the label
# is enabled. Enabling a label we own is idempotent and safe.
export def enable-agent [label: LabelName]: nothing -> nothing {
    let r: RunRecord = (do { ^launchctl enable $"gui/(user-id)/($label)" } | complete)
    if $r.exit_code != 0 {
        print -e $"⚠ launchctl enable ($label) failed: ($r.stderr | str trim)"
    }
}

# The one bootstrap attempt against a rendered plist.
def bootstrap-once [dst: PlistPath]: nothing -> RunRecord {
    (do { ^launchctl bootstrap $"gui/(user-id)" $dst } | complete)
}

# The teardown event: launchd no longer knows the job. `bootout` returns while
# the teardown is still settling, and the next bootstrap answers error 5
# ("Input/output error") — measured 08/12: the old 50-frame recursion hit
# nushell's own recursion limit first, so launchctl's words never printed.
# Each probe IS the event; retry-probe's budget is the deadline (no sleep).
def wait-booted-out [label: LabelName, budget_s: BudgetSeconds]: nothing -> OkFlag {
    retry-probe $budget_s { not (agent-loaded $label) }
}

# Bounded bootstrap attempts. A failed attempt SURFACES launchctl's stderr,
# waits for the teardown event, then retries — depth stays far under the
# 50-frame limit, and the last failure dies with the real reason.
def retry-bootstrap [dst: PlistPath, label: LabelName, left: Count]: nothing -> nothing {
    let run: RunRecord = (bootstrap-once $dst)
    if $run.exit_code == 0 { return }
    if $left <= 0 {
        die $"launchctl bootstrap failed: ($run.stderr | str trim) — ($dst)"
    }
    print -e $"⚠ bootstrap attempt failed: ($run.stderr | str trim) — waiting for the teardown, then retrying"
    wait-booted-out $label 5 | ignore
    retry-bootstrap $dst $label ($left - 1)
}

# Render the repo's <label>.plist (the __HOME__ placeholder) into
# ~/Library/LaunchAgents and (re)bootstrap it. bootout's teardown races the
# bootstrap (measured: error 5): the wait is the "job is gone" probe, and
# retry-bootstrap spends at most ten attempts, each one an event, never a sleep.
export def bootstrap-agent [repo: RepoPath, label: LabelName]: nothing -> nothing {
    let home: HomePath = $nu.home-dir
    let src: PlistPath = ($repo | path join "scripts" $"($label).plist")
    let dst: PlistPath = ($home | path join "Library/LaunchAgents" $"($label).plist")
    if not (($src | path type) == "file") {
        die $"missing plist: ($src)"
    }
    log-step $"bootstrap ($label): rendering ($src)"
    let rendered: RenderedText = (open --raw $src | str replace --all "__HOME__" $home)
    $rendered | save -f $dst
    bootout-agent $label
    enable-agent $label
    wait-booted-out $label 5 | ignore
    retry-bootstrap $dst $label 10
}

# Wait until a path exists — event-driven (the waiting law): `watch` streams
# the dir's events, a basename filter selects ours, `job send 0` wakes the
# caller and `job recv --timeout` is the deadline. Two measured traps baked
# into the shape: the existence check compares against null (`path type`
# returns null for a missing path and `null != ""` is TRUE — the old polling
# version tested `!= ""` and returned true instantly, a latent bug with no
# callers), and `--glob` is NOT used because it matches the resolved absolute
# path (/private/tmp on macOS), so a basename glob filters every event out.
# The post-timeout re-check covers the pre-watch race and the
# just-past-deadline case.
export def wait-for-path [path: PathText, timeout_ms: TimeoutMs]: nothing -> OkFlag {
    if (($path | path type) != null) { return true }
    let dir: DirText = ($path | path dirname)
    let base: BaseText = ($path | path basename)
    let p: PathText = $path
    let watcher: JobId = (job spawn {
        watch $dir
        | each {|ev|
            # both halves are read-only: a syscall per event, never a side effect
            if ((($ev.path | path basename) == $base) and (($p | path type) != null)) { 'found' | job send 0 }
        }
        | ignore
    })
    let seen: SeenFlag = (try { job recv --timeout ($timeout_ms * 1ms); true } catch { false })
    try { job kill $watcher } catch { }
    ($seen or (($path | path type) != null))
}

export def tail-lines [path: PathText, count: Count]: nothing -> Lines {
    if (($path | path type) != "file") {
        return []
    }
    open --raw $path | lines | last $count
}

# The freshness predicate: the file exists AND its mtime is newer than the
# deploy's start. Mere existence false-passed a daemon that never booted
# (bot 2/11) and a log from a previous run (whatsapp 22/11) — freshness is
# the whole question.
export def fresh? [path: StablePath, since: SinceMs]: nothing -> OkFlag {
    if (($path | path type) != "file") { return false }
    let modified: ModifiedNs = (ls -l $path | get 0.modified | into int)
    $modified >= ($since * 1_000_000_000)
}

# The arming predicate: a FRESH heartbeat + zconn state present.
export def armed? [hb: StablePath, zconn: StablePath, since: SinceMs]: nothing -> OkFlag {
    (fresh? $hb $since) and (($zconn | path type) == "file")
}

# Event-driven wait for ONE file to be fresh (the waiting law): `watch` on
# the dir wakes us, `job recv --timeout` is the deadline, the catch re-checks
# once (pre-watch race + a write landing just past the deadline). Basename
# filter in the each — `--glob` matches the resolved absolute path and
# filters everything out (measured 13/11).
export def wait-fresh [path: StablePath, since: SinceMs, deadline: Deadline]: nothing -> OkFlag {
    let dir: DirText = ($path | path dirname)
    let base: BaseText = ($path | path basename)
    let watcher: JobId = (job spawn {
        watch $dir
        | each {|ev|
            if (($ev.path | path basename) == $base) and (fresh? $path $since) {
                'fresh' | job send 0
            }
        }
        | ignore
    })
    let ok: SeenFlag = (try {
        job recv --timeout $deadline
        true
    } catch {
        fresh? $path $since
    })
    try { job kill $watcher } catch { }
    $ok
}

# One basename hit that is also armed: the guard return keeps the two
# conditions flat (the nested-if law) and keeps `armed?` off unrelated events.
def armed-event? [ev: WatchEvent, base: BaseText, hb: StablePath, zconn: StablePath, since: SinceMs]: nothing -> OkFlag {
    if (($ev.path | path basename) != $base) { return false }
    armed? $hb $zconn $since
}

# Event-driven arming wait (the waiting law): `watch` on the state dir wakes
# us the moment the heartbeat is born or touched; `job recv --timeout` is the
# deadline. The catch re-checks one last time (covers the pre-watch race and
# a heartbeat landing just past the deadline). Basename filter in the each —
# `--glob` matches the resolved absolute path and filters everything out
# (measured 13/11).
export def wait-armed [hb: StablePath, zconn: StablePath, since: SinceMs, deadline: Deadline]: nothing -> OkFlag {
    let dir: DirText = ($hb | path dirname)
    let base: BaseText = ($hb | path basename)
    let watcher: JobId = (job spawn {
        watch $dir
        | each {|ev|
            if (armed-event? $ev $base $hb $zconn $since) {
                'armed' | job send 0
            }
        }
        | ignore
    })
    let ok: SeenFlag = (try {
        job recv --timeout $deadline
        true
    } catch {
        armed? $hb $zconn $since
    })
    try { job kill $watcher } catch { }
    $ok
}
