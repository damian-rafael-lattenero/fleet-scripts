# tests/scripts/repair-trello-boards.nu — unit and offline e2e proofs for the
# repair-trello-boards verb: the door lists it, --help names its flags, invalid
# flag combinations fail before credentials or network, and the planner it
# calls honors the six-column template contract.
#
# aliases: strict
# kind: unit
# kind: e2e
use std/assert
use ../../lib/repair-trello-boards.nu *
use ../../lib/create-trello-list.nu [BOARD_TEMPLATE_LISTS]

export type HubPath = string
export type NuPath = string
export type ScriptPath = string
export type Text = string
export type Run = record<exit_code: int, stdout: string, stderr: string>

const HUB: HubPath = '/Users/lattenero/Scripts'
const NU: NuPath = '/Users/lattenero/.local/bin/nu-nightly'
const SCRIPT: ScriptPath = '/Users/lattenero/Scripts/scripts/repair-trello-boards.nu'

# unit: the exact planner called by scripts/repair-trello-boards.nu
let unit_lists: PlanLists = [
    {id: 'a', name: 'rutina día lunes', pos: 1}
    {id: 'b', name: 'En curso', pos: 2}
]
let unit_cards: PlanCards = [
    {id: 'c1', name: 'Cocinar', idList: 'a', pos: 1}
    {id: 'c2', name: 'Merienda', idList: 'a', pos: 2}
    {id: 'c3', name: 'Plaza grande dos toboganes', idList: 'b', pos: 1}
]
let unit_plan: RepairPlan = (plan-board-repair $unit_lists $unit_cards $BOARD_TEMPLATE_LISTS)
assert equal ($unit_plan.renames | get to) ['Por Hacer' 'En Progreso'] 'unit: planner maps literal custom and synonym lists to canonical columns'
assert equal $unit_plan.creates ['Hecho' 'Bloqueado' 'Cancelado' 'Para Otro Tablero'] 'unit: planner creates the four missing columns'
assert equal ($unit_plan.labels | length) 2 'unit: only the two cards of the thematic list get origin labels'

# unit regression: non-noop plans with an empty label set (empty board and synonym-only rename)
# must plan cleanly with zero label steps so the edge's label fold gets an empty input.
type Plans = list<RepairPlan>
let zero_lbl_plans: Plans = [
    (plan-board-repair [] [] $BOARD_TEMPLATE_LISTS)
    (plan-board-repair [{id: 'z1', name: 'En curso', pos: 1}] [{id: 'zc', name: 'Tarea', idList: 'z1', pos: 1}] $BOARD_TEMPLATE_LISTS)
]
for zp in $zero_lbl_plans {
    assert (not $zp.already_template) 'regression plan does real work'
    assert equal $zp.labels [] 'regression plan needs zero origin labels'
}

# e2e 1: the door advertises the literal command name (JSON, width-independent)
let door: Run = (do { ^$NU ($HUB | path join 'scripts' 'fleet.nu') list --json } | complete)
assert equal $door.exit_code 0 'fleet list --json must exit 0'
type TextList = list<Text>
let verb_names: TextList = ($door.stdout | from json | get name)
assert ('repair-trello-boards' in $verb_names) 'fleet list must name repair-trello-boards (the /repair-trello-boards command)'

# e2e 2: --help names the flags
let help: Run = (do { ^$NU $SCRIPT --help } | complete)
assert equal $help.exit_code 0 'the help must exit 0'
assert (($help.stdout | ansi strip) | str contains '--board') 'the help must list --board'
assert (($help.stdout | ansi strip) | str contains '--boards') 'the help must list --boards'
assert (($help.stdout | ansi strip) | str contains '--all') 'the help must list --all'
assert (($help.stdout | ansi strip) | str contains '--dry-run') 'the help must list --dry-run'
assert (($help.stdout | ansi strip) | str contains '--choices') 'the help must list --choices'

# e2e 3: --all together with --board is refused before any network call
let conflict: Run = (do { ^$NU $SCRIPT --all --board Foo } | complete)
assert equal $conflict.exit_code 1 '--all with --board must exit 1'
assert ($conflict.stderr | str contains 'not both') 'the error must name the flag conflict'

# e2e 4: an empty selection with --dry-run is refused before any network call
let empty_sel: Run = (do { ^$NU $SCRIPT --dry-run } | complete)
assert equal $empty_sel.exit_code 1 'an empty selection must exit 1'
assert ($empty_sel.stderr | str contains 'nothing written') 'the error must state nothing was written'

print 'scripts/repair-trello-boards ok — unit planner contract, door listing, help, flag conflict, empty selection'
