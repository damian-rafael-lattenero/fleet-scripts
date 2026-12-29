#!/Users/lattenero/.local/bin/nu-nightly
# fleet.nu — THE door to the hub. One stable name for every script in
# scripts/: codes, launchd and the terminal all say `fleet <verb> [args...]`
# instead of a path, so moving a script never breaks a caller again.
#
# Adding a script IS adding a verb: the table is a glob over scripts/*.nu plus
# healthcheck (the one explicit row — it lives in the skills tree; 27/11 the
# five deploy wrappers were renamed to their verbs, so no alias twins remain).
# The pure half — discovery, the alias row, the total resolver — lives in
# lib/fleet.nu and is proven in tests/lib/fleet.nu.
#
# Exit code and stdio belong to the child: run-external inherits both and a
# non-zero child ends this process with its exact code (measured 0.117).
#
#   fleet list                  every verb and the script behind it
#   fleet <verb> [args...]      run it with the same interpreter as fleet
#
# The symlink ~/.local/bin/fleet points here, so the door's imports must be
# ABSOLUTE: a relative path would resolve from ~/.local/bin (the path as
# invoked), not from this file — measured 24/11: `use ../lib/fleet.nu` died
# with module-not-found through the link.
#
# aliases: strict
use /Users/lattenero/Scripts/lib/fleet.nu *
use /Users/lattenero/Scripts/lib/table-style.nu

export type SelfPath = path
export type HubRoot = path
export type ScriptFilePath = path
export type ListingRow = record<name: string, kind: string, arguments: string, description: string>
export type ListingRows = list<ListingRow>
export type ListingJsonRow = record<name: string, kind: string, script: string, arguments: string, description: string>
export type ListingJsonRows = list<ListingJsonRow>

const SELF: SelfPath = (path self)

def root []: nothing -> HubRoot {
    ($SELF | path expand | path dirname | path dirname)
}

def healthcheck-script []: nothing -> ScriptFilePath {
    ($nu.home-dir | path join '.agents/skills/fleet-healthcheck/scripts/healthcheck.nu')
}

def verb-rows []: nothing -> Commands {
    let hub: HubRoot = (root)
    let files: ScriptPaths = (glob ($hub | path join 'scripts' '*.nu'))
    verb-table (aliases (healthcheck-script)) (verbs $files)
}

# The listing is GENERATED from each script's own file (signature + header
# paragraph), so it can never drift from what the verb actually takes. Same
# four columns as config.nu's `commands` — name · kind · arguments ·
# description — because it is the same question: what can I type, what does it
# take, what does it do.
def listing [rows: Commands]: nothing -> ListingRows {
    $rows | each {|{$verb, $script, $kind}|
        let src: SourceText = (open --raw $script)
        {
            name: $verb
            kind: $kind
            arguments: (arguments-of $src)
            description: (description-of $src)
        }
    } | sort-by name
}

def usage [rows: Commands]: nothing -> nothing {
    print 'fleet — the single door to ~/Scripts/scripts'
    print ''
    print 'usage: fleet <verb> [args...]'
    print '       fleet list [--json]   every verb, what it takes and what it does'
    print '       fleet help            this text'
    print ''
    listing $rows | table | print
}

# The SAME rows, machine-readable — the phone's discovery leg (the Telegram
# mirror reads this to learn what exists, and runs the `script` it names, so
# the hub stays the only place that knows the table).
def listing-json [rows: Commands]: nothing -> ListingJsonRows {
    $rows | each {|{$verb, $script, $kind}|
        let src: SourceText = (open --raw $script)
        {
            name: $verb
            kind: $kind
            script: $script
            arguments: (arguments-of $src)
            description: (description-of $src)
        }
    } | sort-by name
}

# One listing branch, so main carries no if inside an if.
def show-list [rows: Commands, rest: Texts]: nothing -> nothing {
    if ('--json' in $rest) {
        print (listing-json $rows | to json)
    } else {
        usage $rows
    }
}

def unknown [verb: Verb, rows: Commands]: nothing -> nothing {
    let known: Text = ($rows | get verb | str join ', ')
    print -e $"fleet: unknown verb '($verb)' — known: ($known)"
    exit 2
}

def --wrapped main [...args: string]: nothing -> nothing {
    let rows: Commands = (verb-rows)
    if ($args | is-empty) {
        show-list $rows []
        return
    }
    let [$verb, ..$rest]: Texts = $args
    if $verb in ['list' 'help' '--help' '-h'] {
        show-list $rows $rest
        return
    }
    let hits: Commands = (resolve $verb $rows)
    if ($hits | is-empty) {
        unknown $verb $rows
    }
    let cmd: Command = ($hits | first)
    run-external $nu.current-exe $cmd.script ...$rest
}
