#!/Users/lattenero/.local/bin/nu-nightly
# deploy-fork.nu — the ZCode fork ONLY (the app, not a bot): build
# (~2 min fast: the app stays alive), CLOSES ZCode itself, swaps, reopens,
# announces. The full arc, no ⌘Q.
#
# The canonical script lives in the repo (scripts/build-install.nu --quit);
# this wrapper ONLY invokes it. The build speaks its legs to Telegram
# (pnpm → bundle → build ready → close → Fork installed). Honest warning:
# the close kills the open ZCode sessions — save anything mid-flight.
#
#   fleet deploy-fork            # fast by default: skips the unchanged agent
#                                # prepare, builds the .app only (no dmg/zip)
#   fleet deploy-fork --complete # the complete build with the dmg/zip artifacts
#
# Golden rule: ONE deploy per change. If only a bot changed, it is enough
# with deploy-bot (the ZCode mirror bot) or deploy-whatsapp (the WhatsApp
# bot); if several changed, deploy-all.
#
# BENIGN BUILD CHATTER (verified 10/11 — NOT an error, the build goes on):
#   · "Some chunks are larger than 500 kB" + PLUGIN_TIMINGS — vite's web
#     limit on the renderer bundle; upstream ships it the same way, unmuted.
#   · "duplicate dependency references" — pnpm workspace links, noise.
#   · "platform-specific optional dependencies not bundled (@napi-rs/canvas-*"
#     — binaries of OTHER platforms; you only build mac-arm64.
#   · "@electron/rebuild already used by electron-builder" — do NOT act on
#     the hint: the desktop postinstall (node-pty-rebuild.mjs) invokes that
#     CLI directly; removing it would break the node-pty rebuild.
#     (The "packageManager not detected" one WAS fixed at the source: the
#     packageManager field in packages/desktop/package.json, damian cde054a8.)

# long: ~2 min fast (default), ~6-20 min --complete — the 2-minute law
export type NuBin = string
export type ForkScript = string
export type CompleteFlag = bool
export type BuildFlags = list<string>
export type ModeText = string

const NU: NuBin = "/Users/lattenero/.local/bin/nu-nightly"
const FORK_SCRIPT: ForkScript = "/Users/lattenero/Projects/ZCode/scripts/build-install.nu"

# The child's arguments: the spread of a VARIABLE list is the one form that
# reaches build-install as separate args (see the note in main).
export def flags-of [complete: CompleteFlag]: nothing -> BuildFlags {
    if $complete { ["--quit" "--complete"] } else { ["--quit"] }
}

# The banner suffix, so the print names the same mode the flags select.
export def mode-of [complete: CompleteFlag]: nothing -> ModeText {
    if $complete { " --complete (full dmg+zip)" } else { " --fast (default, app dir only)" }
}

def main [--complete]: nothing -> nothing {
    let flags: BuildFlags = (flags-of $complete)
    let mode: ModeText = (mode-of $complete)
    print $"🚀 (ansi cyan)fork: build-install --quit($mode)(ansi reset) \(build → closes ZCode → swap → reopens\)"
    try {
        # The flags must ride as their OWN arguments. 0.116.2-nightly does NOT
        # spread a list value written inline (`run-external $NU $SCRIPT ["--quit"]`
        # reaches the child as the literal string `["--quit"]` → `extra_positional`,
        # build never starts, measured 17/11) and it REJECTS a bare quoted flag
        # (`"--quit"` → rc 1). The spread of a VARIABLE list is the form that works
        # (verified live: `...$flags` reaches the child as separate args).
        # Fast is build-install's default; --complete asks for the full
        # dmg+zip build. Measured 2026-12-02: ~6 min complete, ~2 min fast.
        run-external $NU $FORK_SCRIPT ...$flags
        print "✅ fork deployed — the app reopened; verify with /status (channel UP)"
    } catch { |err|
        print $"❌ fork deploy failed: ($err.msg)"
        exit 1
    }
}
