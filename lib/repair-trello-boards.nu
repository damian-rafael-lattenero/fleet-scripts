# repair-trello-boards.nu core — the pure planner of the repair-trello-boards verb.
#
# Denotation: a board's open lists and open cards denote a RepairPlan of pure
# steps — renames to canonical template names, missing template columns to
# create, cards to move from folded-in extra lists, now-empty lists to archive,
# and context labels that preserve a thematic list name on its cards — such
# that applying the steps leaves exactly the six template columns in order and
# every card alive, and re-planning the result yields already_template = true.

# aliases: strict
# purity: strict

export type Text = string
export type Texts = list<Text>
export type MaybeText = oneof<Text, nothing>
export type TrelloId = string
export type TrelloIds = list<TrelloId>
export type Flag = bool
export type Pos = number

export type PlanList = record<id: TrelloId, name: Text, pos: Pos>
export type PlanLists = list<PlanList>
export type PlanCard = record<id: TrelloId, name: Text, idList: TrelloId, pos: Pos>
export type PlanCards = list<PlanCard>

export type Claim = record<column: Text, list_id: TrelloId>
export type Claims = list<Claim>
export type RenameStep = record<list_id: TrelloId, from: Text, to: Text>
export type RenameSteps = list<RenameStep>
export type MoveStep = record<card_id: TrelloId, from_list_id: TrelloId, to_list_id: TrelloId, to_column: Text>
export type MoveSteps = list<MoveStep>
export type ArchiveStep = record<list_id: TrelloId, name: Text>
export type ArchiveSteps = list<ArchiveStep>
export type OriginLabel = record<name: Text, color: Text>
export type LabelStep = record<card_id: TrelloId, label: OriginLabel>
export type LabelSteps = list<LabelStep>

export type RepairPlan = record<renames: RenameSteps, creates: Texts, moves: MoveSteps, archives: ArchiveSteps, labels: LabelSteps, already_template: Flag>

export type SynonymEntry = record<column: Text, words: Texts>
export type SynonymTable = list<SynonymEntry>

# Everyday Spanish and English names for each template column (normalized
# form: lowercase, trimmed, emoji and punctuation stripped). Canonical names
# are also the first word of each row and are matched first anyway.
export const COLUMN_SYNONYMS: SynonymTable = [
    {column: "Por Hacer", words: ["por hacer", "todo", "to do", "pendiente", "pendientes", "backlog"]}
    {column: "En Progreso", words: ["en progreso", "en curso", "haciendo", "doing", "in progress"]}
    {column: "Hecho", words: ["hecho", "done", "completado", "terminado", "listo"]}
    {column: "Bloqueado", words: ["bloqueado", "blocked"]}
    {column: "Cancelado", words: ["cancelado", "cancelled", "canceled"]}
    {column: "Para Otro Tablero", words: ["para otro tablero", "otro tablero"]}
]

# Normalize a column name for matching: lowercase, trimmed, with emoji and
# punctuation stripped (emoji-tailed headings reduce to their plain words).
export def normalize-name [raw: Text]: nothing -> Text {
    $raw
    | str trim
    | str lowercase
    | str replace -a -r '[^a-záéíóúñü0-9 ]' ''
    | str replace -a -r '\s+' ' '
    | str trim
}

# Which template column a list name suggests (exact normalized match first,
# then synonym table restricted to columns of $template), or null for a
# thematic list name that names a topic rather than a status.
export def column-hint [name: Text, template: Texts]: nothing -> MaybeText {
    let n: Text = (normalize-name $name)
    if ($n | is-empty) { return null }
    let exact: Texts = ($template | where {|t| (normalize-name $t) == $n })
    if not ($exact | is-empty) { return ($exact | first) }
    let hits: Texts = ($COLUMN_SYNONYMS | where {|row| ($row.column in $template) and ($n in $row.words) } | get column)
    if ($hits | is-empty) { return null }
    $hits | first
}

# The label text that preserves an origin list's identity, or "" when no
# label is needed (synonym rename, same name, or blank).
export def origin-label-name [list_name: Text, target_column: Text, hint: MaybeText]: nothing -> Text {
    let trimmed: Text = ($list_name | str trim)
    if ($hint != null) or ($trimmed == '') or (($trimmed | str lowercase) == ($target_column | str lowercase)) { return '' }
    $trimmed
}

def label-steps-for [cards: PlanCards, list_id: TrelloId, origin_name: Text]: nothing -> LabelSteps {
    if $origin_name == '' { return [] }
    $cards | where {|c| $c.idList == $list_id } | each {|c| {card_id: $c.id, label: {name: $origin_name, color: 'blue'}} }
}

# The complete repair plan for one board. Pure: depends only on lists, open
# cards and the template list.
export def plan-board-repair [lists: PlanLists, cards: PlanCards, template: Texts]: nothing -> RepairPlan {
    let ordered: PlanLists = ($lists | sort-by pos)
    let live_cards: PlanCards = ($cards | where {|c| $c.idList in ($ordered | get id) })

    # Pass 1: each column's first exact/synonym match claims it, in board order.
    let first_claims: Claims = ($ordered | reduce --fold [] {|l, acc|
        let h: MaybeText = (column-hint $l.name $template)
        if ($h != null) and (($h | default '') not-in ($acc | get column)) {
            $acc | append {column: ($h | default ''), list_id: $l.id}
        } else {
            $acc
        }
    })

    # Pass 2: when the first template column has no match, the first unclaimed
    # custom list adopts it in place — its cards stay put and carry its old
    # list name as a context label.
    let todo_col: Text = ($template | first | default 'Por Hacer')
    let unclaimed0: PlanLists = ($ordered | where {|l| $l.id not-in ($first_claims | get list_id) })
    let needs_adopt: Flag = ($todo_col not-in ($first_claims | get column)) and (not ($unclaimed0 | is-empty))
    let adopted: Claims = (if $needs_adopt { [{column: $todo_col, list_id: ($unclaimed0 | first | get id)}] } else { [] })
    let claims: Claims = ($first_claims | append $adopted)

    # Pass 3: remaining unclaimed lists fold into their claimed hinted column
    # (duplicate match) or into the first template column (custom list), and
    # their emptied lists are archived.
    let unclaimed: PlanLists = ($ordered | where {|l| $l.id not-in ($claims | get list_id) })
    let moves: MoveSteps = ($unclaimed | each {|u|
        let h: MaybeText = (column-hint $u.name $template)
        let target: Text = ($h | default $todo_col)
        let target_id: TrelloId = ($claims | where {|c| $c.column == $target } | first | get -o list_id | default '')
        $cards
        | where {|c| $c.idList == $u.id }
        | sort-by pos
        | each {|c| {card_id: $c.id, from_list_id: $u.id, to_list_id: $target_id, to_column: $target} }
    } | flatten)

    # Context labels: thematic lists folded into another column, plus thematic
    # lists adopted into the first template column.
    let fold_labels: LabelSteps = ($unclaimed | each {|u|
        let target: Text = ((column-hint $u.name $template) | default $todo_col)
        label-steps-for $live_cards $u.id (origin-label-name $u.name $target null)
    } | flatten)
    let adopt_labels: LabelSteps = ($adopted | each {|cl|
        let orig: PlanList = ($ordered | where {|l| $l.id == $cl.list_id } | first)
        label-steps-for $live_cards $orig.id (origin-label-name $orig.name $cl.column null)
    } | flatten)
    let labels: LabelSteps = ($fold_labels | append $adopt_labels)

    # Renames of surviving claimed lists to their exact canonical column name,
    # listed in current board order for readable dry-run plans.
    let renames: RenameSteps = ($ordered | each {|l|
        let claim_col: Texts = ($claims | where {|c| $c.list_id == $l.id } | get column)
        let to_name: Text = ($claim_col | first | default '')
        if ($to_name != '') and ($l.name != $to_name) { {list_id: $l.id, from: $l.name, to: $to_name} } else { null }
    } | compact)

    let creates: Texts = ($template | where {|t| $t not-in ($claims | get column) })
    let archives: ArchiveSteps = ($unclaimed | each {|u| {list_id: $u.id, name: ($u.name | str trim)} })
    let same_order: Flag = (($ordered | get name) == $template)
    let no_steps: Flag = (($renames | is-empty) and ($creates | is-empty) and ($moves | is-empty) and ($archives | is-empty))
    {
        renames: $renames
        creates: $creates
        moves: $moves
        archives: $archives
        labels: $labels
        already_template: ($same_order and $no_steps)
    }
}
