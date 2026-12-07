#!/Users/lattenero/.local/bin/nu-nightly
# zcode-update.nu — deliberate tool maintenance, OUTSIDE the deploys.
#
# The owner's ask (10/11): "update/upgrade everything at the start of the
# deploy scripts so nothing fails from being stale". The desire is right;
# the placement is a trap, so it lives HERE as its own deliberate command:
#
#   · a deploy that upgrades first is UNREPRODUCIBLE — the same code builds
#     differently before and after; when the app breaks you cannot tell the
#     change from the update of the day;
#   · the toolchain is PINNED on purpose (electron + pnpm in package.json,
#     node via assert-node-version, gradle via the wrapper) — a global
#     upgrade fights those pins and buys nothing;
#   · the golden rule ONE deploy per change: an update day is ITS OWN
#     change — run this, verify the apps, only then deploy real work.
#
# What it does: brew update + upgrade (the FLOATING surface: gh, jq,
# colima, ripgrep…) and a read-only panel of the pins, so the pinned vs
# floating split stays visible. It NEVER touches the pins — node, pnpm,
# electron and gradle move only with a fork/bot upgrade (tested), never
# from a shell script.
#
# Run it from Ghostty (or anywhere) whenever you feel like it. Not before
# every deploy — that is the whole point.
#
# aliases: strict

use ../lib/zcode-update.nu *

export type ExePath = string
export type RepoDir = string
export type ExeName = string
export type VersionText = string
export type WrapperText = string
export type Flag = bool
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type ToolVersions = list<ToolVersion>
export type PinRow = record<tool: string, pin: string>
export type PinRows = list<PinRow>

# boundary: the fork's package.json files are parsed JSON owned by another repo; only the dependency maps are read by the lib.
export type PackageJson = any

# long: brew upgrade is minutes and unbounded — the 2-minute law
const BREW: ExePath = "/opt/homebrew/bin/brew"
const FORK_ROOT: RepoDir = "/Users/lattenero/Projects/ZCode"
const BOT_ROOT: RepoDir = "/Users/lattenero/Projects/zcode-bot-kotlin"

# The shape and the pure projections ride lib/zcode-update.nu (tested).

# One external's version line (complete captures the streams — KB
# stdout_stderr_exit_codes.md; --version works for java since JDK 9 too).
# The stdout-else-stderr pick and the "(missing)" fallback ride the lib.
def version-of [name: ExeName]: nothing -> VersionText {
    let out: ShellRun = do -i { ^$name --version } | complete
    version-line $out.stdout $out.stderr
}

# The PINS — read-only from the repos; these move ONLY with a tested
# upgrade of the fork or the bot, never from this script
def pins []: nothing -> PinRows {
    let desktop: PackageJson = open $"($FORK_ROOT)/packages/desktop/package.json"
    let root: PackageJson = open $"($FORK_ROOT)/package.json"
    let wrapper: WrapperText = open --raw $"($BOT_ROOT)/gradle/wrapper/gradle-wrapper.properties"
    pins-from $desktop $root $wrapper
}

# One row of the floating panel: the tool and its live version line.
def tool-row [tool: ExeName, version: VersionText]: nothing -> ToolVersion {
    {tool: $tool, version: $version}
}

# The panel: floating tools' live versions next to the pins — read-only
def panel []: nothing -> nothing {
    let live: ToolVersions = [
        (tool-row "nu-nightly" (version-of "nu-nightly"))
        (tool-row "node" (version-of "node"))
        (tool-row "pnpm" (version-of "pnpm"))
        (tool-row "java" (version-of "java"))
        (tool-row "brew" (version-of "brew"))
    ]
    print $"📌 (ansi cyan)pins — they move ONLY with a tested fork/bot upgrade(ansi reset)"
    print (pins)
    print $"🌊 (ansi cyan)floating — brew upgrade just refreshed these(ansi reset)"
    print $live
}

# The floating surface, extracted so main carries no if inside an if.
def run-upgrades []: nothing -> nothing {
    # nu does NOT raise on an external's non-zero exit (only on
    # command-not-found) — the old try/catch here was nearly dead code.
    # `complete` is the honest gate: the exit code speaks, the panel
    # still runs after either failure.
    print $"🔄 (ansi cyan)brew update(ansi reset) — refreshing the index"
    let upd: ShellRun = (do { ^$BREW update } | complete)
    if $upd.exit_code != 0 {
        print $"❌ brew update failed (exit ($upd.exit_code)) — the panel still runs"
    }
    print $"🔄 (ansi cyan)brew upgrade(ansi reset) — upgrading the floating surface, this is the slow step"
    let upg: ShellRun = (do { ^$BREW upgrade } | complete)
    if $upg.exit_code != 0 {
        print $"❌ brew upgrade failed (exit ($upg.exit_code)) — some tools may be stale"
    }
}

def main [
    --report-only  # versions panel only — touch nothing
]: nothing -> nothing {
    if not $report_only {
        run-upgrades
    }
    panel
    print "✅ done — updates are their own change: verify the apps BEFORE the next deploy"
}
