#!/opt/homebrew/bin/nu
# newscript.nu — stamp a new hub script with the house shape: the shebang,
# the header paragraph the fleet listing reads as the description, and a
# typed main. Adding a script IS adding a verb — the file lands in scripts/
# and fleet picks it up by the glob. Refuses to overwrite; --into aims
# anywhere (the test stamps into a temp dir).

# aliases: strict

use ../lib/fleet.nu [near-verbs, MatchRows, CatalogRows]
use ../lib/catalog.nu [catalog-all]

export type VerbName = string
export type VerbList = list<string>
export type TargetDir = path
export type TargetPath = path
export type StampText = string
export type NameFlag = bool

# The grammar of a verb name: lowercase kebab-case (a-z, 0-9, dashes).
export def valid-name? [name: VerbName]: nothing -> NameFlag {
    not ($name =~ '[^a-z0-9-]')
}

# The house shape a new script is stamped with: shebang, the header paragraph,
# and a typed main. PURE: the text, never the write.
export def stamp-text [name: VerbName]: nothing -> StampText {
    [
        "#!/opt/homebrew/bin/nu"
        $"# ($name).nu — WHAT IT DOES in one line: this paragraph is the fleet listing's description."
        "#"
        "# The pure half (parsers, predicate tables, projections) belongs in lib/ once a"
        "# second caller appears; this script keeps the effects and its own test."
        "def main []: nothing -> nothing {"
        "    print 'not written yet'"
        "}"
    ] | str join (char nl)
}

# name: the verb, kebab-case (a-z, 0-9, dashes), one file scripts/<name>.nu
# --into: the target directory (default: the hub's own scripts/)
# --distinct: stamp even when existing verbs share a name part (the reuse gate)
def main [
    name: VerbName
    --into: TargetDir = "/Users/lattenero/Scripts/scripts"
    --distinct
]: nothing -> nothing {
    if not (valid-name? $name) {
        print -e $"✗ the verb is kebab-case: a-z 0-9 dashes — got ($name)"
        exit 1
    }
    let target: TargetPath = ($into | path join $"($name).nu")
    if ($target | path exists) {
        print -e $"✗ ($target) exists — newscript never overwrites"
        exit 1
    }
    let close: MatchRows = (near-verbs (catalog-all) $name)
    if (($close | is-not-empty) and (not $distinct)) {
        let names: VerbList = ($close | get name)
        print -e $"close existing verbs: ($names | str join ', ') — reuse one: fleet <verb> --help, or pass --distinct to stamp a new verb anyway"
        exit 1
    }
    stamp-text $name | save --raw $target
    print $"✓ ($target) — the verb is live: fleet ($name)"
    print '  next: gate it (fleet run-nu), give main its real signature and args'
}
