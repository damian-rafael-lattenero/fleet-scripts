# tests/lib/repair-trello-boards.nu — unit proofs of the pure repair planner.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/repair-trello-boards.nu *
use ../../lib/create-trello-list.nu [BOARD_TEMPLATE_LISTS]

type Text = string
type Count = int
type SimState = record<lists: PlanLists, cards: PlanCards>
type Scenarios = list<PlanLists>

# Pure simulation of the script's edge order: renames, creates, moves, empty-list
# archives, then template position ordering. Asserts no archived list still holds
# a card and that no card is lost or invented.
def simulate [state: SimState, plan: RepairPlan]: nothing -> SimState {
    let renamed: PlanLists = ($state.lists | each {|l|
        let hits: RenameSteps = ($plan.renames | where {|r| $r.list_id == $l.id })
        if ($hits | is-empty) { $l } else { {id: $l.id, name: ($hits | first | get to), pos: $l.pos} }
    })
    let created: PlanLists = ($plan.creates | enumerate | each {|e|
        {id: $"created-($e.index)", name: $e.item, pos: (900000 + $e.index)}
    })
    let all_lists: PlanLists = ($renamed | append $created)
    let moved: PlanCards = ($state.cards | each {|c|
        let hits: MoveSteps = ($plan.moves | where {|m| $m.card_id == $c.id })
        if ($hits | is-empty) { $c } else {
            let dest: Text = ($hits | first | get to_list_id)
            {id: $c.id, name: $c.name, idList: $dest, pos: $c.pos}
        }
    })
    let surviving: PlanLists = ($all_lists | where {|l| $l.id not-in ($plan.archives | get list_id) })
    for arch in $plan.archives {
        let stuck: PlanCards = ($moved | where {|c| $c.idList == $arch.list_id })
        assert equal ($stuck | length) 0 $"archived list ($arch.name) must hold zero cards"
    }
    assert equal (($moved | get id | sort)) (($state.cards | get id | sort)) 'the card id set never changes'
    let placed: PlanLists = ($BOARD_TEMPLATE_LISTS | enumerate | each {|e|
        let row: PlanList = ($surviving | where {|l| $l.name == $e.item } | first)
        {id: $row.id, name: $row.name, pos: (($e.index + 1) * 65536)}
    })
    {lists: $placed, cards: $moved}
}

# Laws on every board: open columns equal the six template columns in order,
# card set preserved, unique move and label targets, and re-plan is a fixpoint.
def assert-repaired [state: SimState, plan: RepairPlan]: nothing -> nothing {
    assert equal (($plan.moves | get card_id | uniq) | length) ($plan.moves | length) 'each card moves at most once'
    assert equal (($plan.labels | get card_id | uniq) | length) ($plan.labels | length) 'each card gets at most one origin label'
    assert equal ($plan.moves | where {|m| $m.to_column not-in $BOARD_TEMPLATE_LISTS } | length) 0 'every move targets a template column'
    assert equal ($plan.moves | where {|m| ($m.to_list_id == '') or ($m.to_list_id in ($plan.archives | get list_id)) } | length) 0 'no move targets an archived or unknown list id'
    let next: SimState = (simulate $state $plan)
    assert equal ($next.lists | get name) $BOARD_TEMPLATE_LISTS 'open columns equal the six template columns in order'
    assert equal (($next.cards | get id | sort)) (($state.cards | get id | sort)) 'all cards survive'
    let again: RepairPlan = (plan-board-repair $next.lists $next.cards $BOARD_TEMPLATE_LISTS)
    assert $again.already_template 're-planning the repaired board is a no-op fixpoint'
    assert equal $again.moves [] 'fixpoint has no moves'
}

def cards-for [list_id: Text, count: Count]: nothing -> PlanCards {
    1..$count | each {|i| {id: $"($list_id)-c($i)", name: $"Card ($list_id) ($i)", idList: $list_id, pos: ($i * 10)} }
}

# 1. name normalization and hints (emoji tails, accents, case, custom topics)
assert equal (normalize-name 'Haciendo ⚙️') 'haciendo'
assert equal (normalize-name 'Hecho! 🙌🏽') 'hecho'
assert equal (normalize-name 'Preparación año nuevo ') 'preparación año nuevo'
assert equal (column-hint 'En curso' $BOARD_TEMPLATE_LISTS) 'En Progreso' 'the in-progress synonym maps to the canonical column'
assert equal (column-hint 'En progreso' $BOARD_TEMPLATE_LISTS) 'En Progreso' 'casing normalizes to the canonical column'
assert equal (column-hint 'Por Hacer 📚' $BOARD_TEMPLATE_LISTS) 'Por Hacer' 'emoji tail matches the exact template column'
assert equal (column-hint 'rutina día lunes' $BOARD_TEMPLATE_LISTS) null 'a thematic topic name is not a status column'
assert equal (origin-label-name 'Preparación año nuevo ' 'Por Hacer' null) 'Preparación año nuevo' 'origin label is trimmed'
assert equal (origin-label-name 'En curso' 'En Progreso' 'En Progreso') '' 'a synonym rename needs no origin label'

# 2. Literal Monday board before alignment: thematic list (7 cards) and synonym list (1 card)
let lunes_lists: PlanLists = [
    {id: 'l-rutina', name: 'rutina día lunes', pos: 10}
    {id: 'l-curso', name: 'En curso', pos: 20}
]
let lunes_cards: PlanCards = ((cards-for 'l-rutina' 7) | append (cards-for 'l-curso' 1))
let lunes_plan: RepairPlan = (plan-board-repair $lunes_lists $lunes_cards $BOARD_TEMPLATE_LISTS)
assert equal ($lunes_plan.renames | get to) ['Por Hacer' 'En Progreso'] 'first custom list adopts first column and synonym adopts in-progress'
assert equal ($lunes_plan.renames | get from) ['rutina día lunes' 'En curso'] 'literal original names preserved in plan'
assert equal $lunes_plan.creates ['Hecho' 'Bloqueado' 'Cancelado' 'Para Otro Tablero'] 'four missing columns are created'
assert equal $lunes_plan.moves [] 'no card moves when every list claims a slot'
assert equal $lunes_plan.archives [] 'no list is archived'
assert equal ($lunes_plan.labels | length) 7 'only the seven cards of the thematic list get an origin label'
assert equal ($lunes_plan.labels | get label | get name | uniq) ['rutina día lunes'] 'the origin label is the trimmed old list name'
assert-repaired {lists: $lunes_lists, cards: $lunes_cards} $lunes_plan

# 3. Literal Tuesday board before alignment: trailing-space custom name plus
# "En progreso", "Hecho", "Cancelado" (8 cards in the first list)
let martes_lists: PlanLists = [
    {id: 'm-prep', name: 'Preparación año nuevo ', pos: 1}
    {id: 'm-prog', name: 'En progreso', pos: 2}
    {id: 'm-hecho', name: 'Hecho', pos: 3}
    {id: 'm-canc', name: 'Cancelado', pos: 4}
]
let martes_cards: PlanCards = (cards-for 'm-prep' 8)
let martes_plan: RepairPlan = (plan-board-repair $martes_lists $martes_cards $BOARD_TEMPLATE_LISTS)
assert equal ($martes_plan.renames | get from) ['Preparación año nuevo ' 'En progreso'] 'verbatim names including trailing space are matched by id'
assert equal ($martes_plan.renames | get to) ['Por Hacer' 'En Progreso']
assert equal $martes_plan.creates ['Bloqueado' 'Para Otro Tablero']
assert equal ($martes_plan.labels | get label | get name | uniq) ['Preparación año nuevo'] 'origin label trims the trailing space'
assert-repaired {lists: $martes_lists, cards: $martes_cards} $martes_plan

# 4. Historical emoji board: all three map by status, clean canonical names, zero labels.
let emoji_lists: PlanLists = [
    {id: 'e1', name: 'Por Hacer 📚', pos: 1}
    {id: 'e2', name: 'Haciendo ⚙️', pos: 2}
    {id: 'e3', name: 'Hecho! 🙌🏽', pos: 3}
]
let emoji_cards: PlanCards = (((cards-for 'e1' 2) | append (cards-for 'e2' 1)) | append (cards-for 'e3' 3))
let emoji_plan: RepairPlan = (plan-board-repair $emoji_lists $emoji_cards $BOARD_TEMPLATE_LISTS)
assert equal ($emoji_plan.renames | get to) ['Por Hacer' 'En Progreso' 'Hecho']
assert equal $emoji_plan.labels [] 'status synonyms get no topic labels'
assert-repaired {lists: $emoji_lists, cards: $emoji_cards} $emoji_plan

# 5. Multiple custom lists plus a duplicate in-progress list: first custom list
# adopts the to-do column, remaining custom lists fold into it with origin
# labels, duplicate in-progress list merges into the claimed column.
let multi_lists: PlanLists = [
    {id: 'x-a', name: 'Compras', pos: 1}
    {id: 'x-b', name: 'En curso', pos: 2}
    {id: 'x-c', name: 'Limpieza', pos: 3}
    {id: 'x-d', name: 'Haciendo', pos: 4}
]
let multi_cards: PlanCards = (((cards-for 'x-a' 2) | append (cards-for 'x-b' 2)) | append (cards-for 'x-c' 1)) | append (cards-for 'x-d' 3)
let multi_plan: RepairPlan = (plan-board-repair $multi_lists $multi_cards $BOARD_TEMPLATE_LISTS)
assert equal $multi_plan.creates ['Hecho' 'Bloqueado' 'Cancelado' 'Para Otro Tablero'] 'only two columns are claimed by existing lists'
assert equal ($multi_plan.moves | length) 4 'one task from the folded custom list and three from the duplicate move'
assert equal ($multi_plan.archives | get name) ['Limpieza' 'Haciendo'] 'folded and duplicate lists are archived, claimed lists survive'
assert equal ($multi_plan.labels | length) 6 'every adopted or merged card gets an origin label, synonym-renamed cards get none'
assert-repaired {lists: $multi_lists, cards: $multi_cards} $multi_plan

# 6. Exact six names in scrambled order: no renames or moves, but already_template
# is false because column order is part of the template contract.
let scrambled_lists: PlanLists = ($BOARD_TEMPLATE_LISTS | enumerate | each {|e|
    let idx: Count = ((($e.index + 3) mod 6) + 1)
    {id: $"s($e.index)", name: $e.item, pos: ($idx * 10)}
} | sort-by pos)
let scrambled_plan: RepairPlan = (plan-board-repair $scrambled_lists [] $BOARD_TEMPLATE_LISTS)
assert (not $scrambled_plan.already_template) 'scrambled order is not already on template'
assert equal $scrambled_plan.renames [] 'canonical names need no rename'
assert equal $scrambled_plan.creates [] 'all six columns exist'
let scrambled_next: SimState = (simulate {lists: $scrambled_lists, cards: []} $scrambled_plan)
assert equal ($scrambled_next.lists | get name) $BOARD_TEMPLATE_LISTS 'reordering restores template order'
assert ((plan-board-repair $scrambled_next.lists $scrambled_next.cards $BOARD_TEMPLATE_LISTS) | get already_template)

# 7. An empty custom list alongside a complete template board is archived cleanly.
let extra_empty: PlanLists = ($BOARD_TEMPLATE_LISTS | enumerate | each {|e| {id: $"t($e.index)", name: $e.item, pos: (($e.index + 1) * 10)} } | append [{id: 'extra', name: 'Old scratch list', pos: 99}])
let extra_plan: RepairPlan = (plan-board-repair $extra_empty [] $BOARD_TEMPLATE_LISTS)
assert equal ($extra_plan.archives | get list_id) ['extra'] 'extra unclaimed list is scheduled for archive'
assert-repaired {lists: $extra_empty, cards: []} $extra_plan

# 8. Deterministic sweep of 48 varied shapes: shuffled template columns,
# synonyms, duplicates and custom lists with varying card counts.
let pool: Texts = ['Por Hacer', 'En progreso', 'En curso', 'Haciendo ⚙️', 'Hecho!', 'Done', 'Blocked', 'Cancelado', 'Todo', 'Proyecto Alfa', 'Rutina', 'Compras']
let sweep: Scenarios = (1..48 | each {|n|
    let chosen: Texts = ($pool | skip ($n mod 4) | take (($n mod 6) + 1) | append ($pool | first 4))
    $chosen | enumerate | each {|r| {id: $"n($n)-l($r.index)", name: $r.item, pos: ((($r.index * 37 + $n * 13) mod 100) + 1)} }
})
for scenario in $sweep {
    let cards: PlanCards = ($scenario | each {|l| cards-for $l.id (($l.pos | into int) mod 3) } | flatten)
    let p: RepairPlan = (plan-board-repair $scenario $cards $BOARD_TEMPLATE_LISTS)
    assert-repaired {lists: $scenario, cards: $cards} $p
}

print 'lib/repair-trello-boards ok — 1 hint cases, literal Lunes and Martes 29 fixtures, emoji boards, multi-custom folds, order, 48-shape fixpoint sweep'
