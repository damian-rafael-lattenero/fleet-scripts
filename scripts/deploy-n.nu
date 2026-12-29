#!/Users/lattenero/.local/bin/nu-nightly
# deploy-n.nu — the interactive deploy picker. One row per app; space toggles
# the row, ↑/↓ moves, enter deploys every marked row one at a time (live
# output, catalog order), esc cancels. Each row runs the same thin wrapper the
# hub exposes — deploy-fork, deploy-brain, deploy-bot, deploy-whatsapp — so
# the picker only sequences deploys, it never re-implements one.
#
#   deploy-n              the screen
#   deploy-n --dry-run    the catalog and the wrapper behind each row
#
# The zcode row runs deploy-fork, whose build ends with build-install --quit:
# it closes ZCode. Pick it from a Ghostty tab, never from a ZCode session.
#
# long: the picked rows build and restart; the fork alone crosses 2 minutes.

use ../lib/deploy-n.nu *
use ../lib/log.nu [log-step]

export type SelfPath = path
export type ScriptsDir = path
export type Verb = string
export type ScriptPath = path
export type ExitCode = int
export type Index = int
export type Total = int
export type KeyType = string
export type KeyEvent = record<type: KeyType, key_type: KeyType, code: KeyCode, modifiers: Mods>
export type Outcome = oneof<State, nothing>
export type Outcomes = list<Outcome>
export type Row = record<index: Index, item: App>
export type Rows = list<Row>

const SELF: SelfPath = (path self)
const SCRIPTS: ScriptsDir = ($SELF | path expand | path dirname)

# One frame: home the cursor, erase the screen, print the pure frame.
def draw [state: State]: nothing -> nothing {
    let home: LineText = $"\u{1b}[2J\u{1b}[H"
    let body: LineText = ((frame $state) | str join (char nl))
    print -n ($home + $body + (char nl))
}

# The event loop is `generate`: one iteration per keypress, the state is the
# fold, and a commit/cancel record is what ends the stream. No polling: the
# only clock is the terminal's own key event.
def pick [apps: Apps]: nothing -> Outcome {
    let runs: Outcomes = (generate {|state|
        draw $state
        # 0.118: input listen's static signature is record<type: string>; into record
        # lets the pattern bind the key-event fields with the runtime check.
        let {code: $keyCode, modifiers: $keyMods}: KeyEvent = (input listen --types [key] | into record)
        let act: Action = (action-of $keyCode $keyMods)
        if $act == 'commit' { return {out: $state} }
        if $act == 'cancel' { return {out: null} }
        {next: (apply $state $act)}
    } (initial $apps))
    ($runs | get -o 0)
}

# One wrapper, run live (its output inherits the terminal) and judged by its
# own exit code: a non-zero child raises into the catch, the code is read
# after the fact — and a wrapper that is missing answers 127 before spawning,
# so a broken row can never read as a false green.
def run-one [verb: Verb]: nothing -> ExitCode {
    let script: ScriptPath = ($SCRIPTS | path join $"($verb).nu")
    if not (($script | path type) == 'file') { return 127 }
    log-step $"deploy-n: running ($verb)"
    $env.LAST_EXIT_CODE = 0
    try {
        ^$nu.current-exe $script
    } catch {
        # a non-zero child raises; its code still rides LAST_EXIT_CODE
    }
    ($env.LAST_EXIT_CODE? | default (-1))
}

# The plan, run in order, one child at a time; every failure is a value the
# caller reports — a broken leg never hides the rows after it.
def run-all [state: State]: nothing -> Failures {
    let picked: Apps = (chosen $state)
    if ($picked | is-empty) { return [] }
    let total: Total = ($picked | length)
    $picked | enumerate | reduce --fold [] {|{$index, item: {$name, $note, $verb}}, failures|
        let n: Index = ($index + 1)
        print $"\n==> deploy-n ($n)/($total): ($name) — ($note)"
        let code: ExitCode = (run-one $verb)
        let failure: Failure = {name: $name, verb: $verb, code: $code}
        if $code == 0 { $failures } else { $failures | append $failure }
    }
}

def main [--dry-run]: nothing -> nothing {
    if $dry_run {
        print 'deploy-n — the rows and the wrapper each one runs:'
        let rows: Lines = ($APPS | each {|{$name, $verb, $note}| $"  ($name | fill -a left -w 12)($verb | fill -a left -w 16)($note)"})
        print ($rows | str join (char nl))
        print ''
        print 'without --dry-run: space toggles, ↑/↓ moves, enter deploys, esc cancels'
        return
    }
    let picked: Outcome = (pick $APPS)
    print -n $"\u{1b}[2J\u{1b}[H"
    if $picked == null {
        print 'deploy-n: cancelled — nothing was deployed'
        return
    }
    let total: Total = (chosen $picked | length)
    if $total == 0 {
        print 'deploy-n: nothing picked — nothing was deployed'
        return
    }
    let verbs: VerbTexts = (picked-verbs $picked)
    print $"🚀 deploy-n: ($verbs | str join ' ') — ($total) deploys, one at a time"
    let failures: Failures = (run-all $picked)
    print ''
    print (summary $total $failures)
    if not ($failures | is-empty) {
        $failures | each {|failure| print -e (failure-line $failure)}
        exit 1
    }
}
