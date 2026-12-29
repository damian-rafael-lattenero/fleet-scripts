# catalog.nu — the catalogue edge: the hub's verb table joined with each
# script's own header paragraph and real signature (the exact rows
# `fleet list --json` serves), read once as plain values. The pure half
# (verbs, aliases, verb-table, arguments-of, description-of, matcher) lives
# in fleet.nu.
#
# aliases: strict

use ./fleet.nu [verbs, aliases, verb-table, arguments-of, description-of, Commands, CatalogRow, CatalogRows, ScriptPaths, ScriptPath, Text]

export type SelfPath = path
export type HubRoot = path
export type HealthcheckPath = ScriptPath

const SELF: SelfPath = (path self)
const HUB: HubRoot = ($SELF | path dirname | path dirname)

# The one explicit catalogue row that lives outside the hub: the skill's battery.
def healthcheck-script []: nothing -> HealthcheckPath {
    ($nu.home-dir | path join '.agents/skills/fleet-healthcheck/scripts/healthcheck.nu')
}

# Every verb the hub exposes: the scripts/*.nu file stems plus the healthcheck
# alias row — the same table scripts/fleet.nu builds.
export def hub-commands []: nothing -> Commands {
    let files: ScriptPaths = (glob ($HUB | path join 'scripts' '*.nu'))
    verb-table (aliases (healthcheck-script)) (verbs $files)
}

# Each command joined with its script's own source facts: name, kind, script,
# arguments and description — the exact rows of `fleet list --json`, sorted by name.
export def catalog-rows [commands: Commands]: nothing -> CatalogRows {
    let rows: CatalogRows = ($commands | each {|c|
        let src: Text = (open --raw $c.script)
        let row: CatalogRow = {name: $c.verb, kind: $c.kind, script: $c.script, arguments: (arguments-of $src), description: (description-of $src)}
        $row
    })
    ($rows | sort-by name)
}

# The whole catalogue in one call — what find, the hooks and newscript consume.
export def catalog-all []: nothing -> CatalogRows {
    catalog-rows (hub-commands)
}
