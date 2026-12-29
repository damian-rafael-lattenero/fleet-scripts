#!/opt/homebrew/bin/nu
# repair-trello-boards.nu — bring existing Trello boards onto the six-column
# template of create-trello-list: canonical column names and order, missing
# columns created, extra lists folded into the first template column with
# origin labels and archived once empty. Every card, description and due date
# is preserved, a JSON backup is saved before any write, and re-running on an
# already-repaired board writes nothing.
#
#   fleet repair-trello-boards --choices
#   fleet repair-trello-boards (--board <id-or-name> | --boards <a,b> | --all) [--dry-run]
#
# State: ~/.config/trello/{key,token}. Backups: ~/trello-lists/backups/.
#
# aliases: strict
use ../lib/log.nu [log-step]
use ../lib/create-trello-list.nu [BOARD_TEMPLATE_LISTS merge-workspaces find-exact find-item WorkspaceInfos LabeledItems MaybeItem]
use ../lib/repair-trello-boards.nu [plan-board-repair PlanLists PlanCards RepairPlan MoveSteps LabelStep]

type Text = string
type Texts = list<Text>
type Count = int
type MaybeText = oneof<Text, nothing>
type TrelloId = string
type TrelloIds = list<TrelloId>
type Pos = number
type Flag = bool
# boundary: Trello REST JSON — untrusted until a getter selects its typed columns
type JsonValue = any
type Creds = record<key: Text, token: Text>
type UrlText = Text
type ListRow = record<id: TrelloId, name: Text, pos: Pos>
type ListRows = list<ListRow>
type MaybeListRow = oneof<ListRow, nothing>
type CardRow = record<id: TrelloId, name: Text, idList: TrelloId, pos: Pos, idLabels: Texts, due: MaybeText, desc: Text>
type CardRows = list<CardRow>
type MaybeCardRow = oneof<CardRow, nothing>
type LabelRow = record<id: TrelloId, name: Text, color: Text>
type LabelRows = list<LabelRow>
type LabelSpec = record<name: Text, color: Text>
type LabelSpecs = list<LabelSpec>
type BoardRow = record<id: TrelloId, name: Text, idOrganization: TrelloId>
type BoardRows = list<BoardRow>
type BoardInfo = record<id: TrelloId, name: Text, workspace: Text, workspace_label: Text>
type BoardInfos = list<BoardInfo>
type MaybeBoardInfo = oneof<BoardInfo, nothing>
type SelHit = record<selector: Text, board: MaybeBoardInfo>
type SelHits = list<SelHit>
type Inspected = record<info: BoardInfo, lists: ListRows, cards: CardRows, plan: RepairPlan>
type InspectedList = list<Inspected>
type ChoiceRow = record<id: TrelloId, name: Text, workspace: Text, workspace_label: Text, columns: Texts, open_cards: Count, already_template: Flag>
type ChoiceRows = list<ChoiceRow>
type ChoiceDoc = record<template: Texts, boards: ChoiceRows>
type PosRow = record<id: TrelloId, name: Text, pos: Pos>
type PosRows = list<PosRow>
type MaybePosRow = oneof<PosRow, nothing>

const API: UrlText = "https://api.trello.com/1"
const POS_STEP: Pos = 65536

# ── pure helpers ────────────────────────────────────────────────────────────

def split-selectors [one: Text, many: Text]: nothing -> Texts {
    let single: Texts = (if ($one | str trim | is-empty) { [] } else { [$one] })
    let multi: Texts = ($many | split row ',' | each {|s| $s | str trim } | where {|s| not ($s | is-empty) })
    $single | append $multi | uniq
}

def pos-step-for [m: MaybeListRow, name: Text, want_pos: Pos]: nothing -> MaybePosRow {
    if $m == null { return null }
    if $m.pos == $want_pos { return null }
    {id: $m.id, name: $name, pos: $want_pos}
}

def pos-changes [lists: ListRows]: nothing -> PosRows {
    $BOARD_TEMPLATE_LISTS | enumerate | each {|e|
        let hits: ListRows = ($lists | where {|l| $l.name == $e.item })
        let m: MaybeListRow = (if ($hits | is-empty) { null } else { $hits | first })
        pos-step-for $m $e.item (($e.index + 1) * $POS_STEP)
    } | compact
}

def expected-list-id [card_id: TrelloId, fallback: TrelloId, moves: MoveSteps]: nothing -> TrelloId {
    let hits: MoveSteps = ($moves | where {|m| $m.card_id == $card_id })
    if ($hits | is-empty) { return $fallback }
    $hits | first | get to_list_id
}

def card-verify-errors [b: CardRow, a: MaybeCardRow, moves: MoveSteps]: nothing -> Texts {
    if $a == null { return [$"card '($b.name)' is missing"] }
    let expected_list: TrelloId = (expected-list-id $b.id $b.idList $moves)
    [
        (if $a.idList != $expected_list { $"card '($b.name)' is in the wrong column" } else { null })
        (if ($a.desc != $b.desc) or ($a.due != $b.due) { $"card '($b.name)' lost description or due date" } else { null })
    ] | compact
}

def verify-errors [plan: RepairPlan, before: CardRows, after_lists: ListRows, after_cards: CardRows]: nothing -> Texts {
    let names: Texts = ($after_lists | sort-by pos | get name)
    let col_errs: Texts = (if $names == $BOARD_TEMPLATE_LISTS { [] } else { [$"open columns are ($names | to json), not the template"] })
    let id_errs: Texts = (if (($after_cards | get id | sort) == ($before | get id | sort)) { [] } else { ['open card id set changed'] })
    let list_ids: TrelloIds = ($after_lists | get id)
    let outside_errs: Texts = ($after_cards | where {|c| $c.idList not-in $list_ids } | each {|c| $"card '($c.name)' is outside the open template columns" })
    let field_errs: Texts = ($before | each {|b|
        let hits: CardRows = ($after_cards | where {|c| $c.id == $b.id })
        let m: MaybeCardRow = (if ($hits | is-empty) { null } else { $hits | first })
        card-verify-errors $b $m $plan.moves
    } | flatten)
    $col_errs | append $id_errs | append $outside_errs | append $field_errs | flatten
}

def resolve-selector [s: Text, all_infos: BoardInfos, labeled: LabeledItems]: nothing -> MaybeBoardInfo {
    let by_id: BoardInfos = ($all_infos | where {|b| $b.id == $s })
    if not ($by_id | is-empty) { return ($by_id | first) }
    let exact: MaybeItem = (find-exact $s $labeled)
    if $exact != null {
        let eid: Text = ($exact | get id)
        return ($all_infos | where {|b| $b.id == $eid } | first)
    }
    let pref: MaybeItem = (find-item $s $labeled)
    if $pref == null { return null }
    let pid: Text = ($pref | get id)
    $all_infos | where {|b| $b.id == $pid } | first
}

# ── Trello REST edge ────────────────────────────────────────────────────────

def load-creds []: nothing -> Creds {
    let dir: Text = ($nu.home-dir | path join '.config' 'trello' | into string)
    let key_path: Text = ($dir | path join 'key' | into string)
    let token_path: Text = ($dir | path join 'token' | into string)
    if not ($key_path | path exists) or not ($token_path | path exists) {
        print -e $"⛔ missing credentials: need ($key_path) and ($token_path)"
        exit 1
    }
    {key: (open --raw $key_path | str trim), token: (open --raw $token_path | str trim)}
}

def api-get [c: Creds, path: Text]: nothing -> JsonValue {
    let sep: Text = (if ($path | str contains '?') { '&' } else { '?' })
    let url: UrlText = $"($API)($path)($sep)key=($c.key)&token=($c.token)"
    log-step $"trello GET ($path)"
    http get $url
}

def api-post [c: Creds, path: Text, body: JsonValue]: nothing -> JsonValue {
    let sep: Text = (if ($path | str contains '?') { '&' } else { '?' })
    let url: UrlText = $"($API)($path)($sep)key=($c.key)&token=($c.token)"
    log-step $"trello POST ($path)"
    http post -t application/json $url $body
}

def api-put [c: Creds, path: Text, body: JsonValue]: nothing -> JsonValue {
    let sep: Text = (if ($path | str contains '?') { '&' } else { '?' })
    let url: UrlText = $"($API)($path)($sep)key=($c.key)&token=($c.token)"
    log-step $"trello PUT ($path)"
    http put -t application/json $url $body
}

def get-workspaces [c: Creds]: nothing -> WorkspaceInfos {
    let member_ws: WorkspaceInfos = (api-get $c "/members/me/organizations?fields=id,name,displayName" | select id name displayName)
    let member_ids: TrelloIds = ($member_ws | get id)
    let open_orgs: TrelloIds = (api-get $c "/members/me/boards?filter=open&fields=idOrganization" | get idOrganization | where {|id| not ($id | is-empty) } | uniq)
    let missing_ids: TrelloIds = ($open_orgs | where {|id| $id not-in $member_ids })
    let board_ws: WorkspaceInfos = ($missing_ids | each {|oid|
        try {
            api-get $c $"/organizations/($oid)?fields=id,name,displayName" | select id name displayName
        } catch {
            {id: $oid, name: $oid, displayName: $oid}
        }
    })
    merge-workspaces $member_ws $board_ws
}

def get-board-infos [c: Creds]: nothing -> BoardInfos {
    let ws: WorkspaceInfos = (get-workspaces $c)
    let boards: BoardRows = (api-get $c "/members/me/boards?filter=open&fields=id,name,idOrganization" | select id name idOrganization)
    $boards | each {|b|
        let labels: Texts = ($ws | where {|w| $w.id == $b.idOrganization } | get displayName)
        let names: Texts = ($ws | where {|w| $w.id == $b.idOrganization } | get name)
        let label: Text = ($labels | first | default 'Personal')
        let wname: Text = ($names | first | default 'personal')
        {id: $b.id, name: $b.name, workspace: $wname, workspace_label: $label}
    } | sort-by name
}

def read-lists [c: Creds, board_id: TrelloId]: nothing -> ListRows {
    api-get $c $"/boards/($board_id)/lists?fields=id,name,pos&filter=open" | select id name pos | sort-by pos
}

def read-cards [c: Creds, board_id: TrelloId]: nothing -> CardRows {
    api-get $c $"/boards/($board_id)/cards?fields=id,name,idList,pos,idLabels,due,desc&filter=open" | select id name idList pos idLabels due desc
}

def read-labels [c: Creds, board_id: TrelloId]: nothing -> LabelRows {
    api-get $c $"/boards/($board_id)/labels?fields=id,name,color&limit=1000" | select id name color
}

def inspect-board [c: Creds, info: BoardInfo]: nothing -> Inspected {
    let lists: ListRows = (read-lists $c $info.id)
    let cards: CardRows = (read-cards $c $info.id)
    let plan: RepairPlan = (plan-board-repair ($lists | select id name pos) ($cards | select id name idList pos) $BOARD_TEMPLATE_LISTS)
    {info: $info, lists: $lists, cards: $cards, plan: $plan}
}

def print-plan [item: Inspected]: nothing -> nothing {
    let p: RepairPlan = $item.plan
    print $"\n=== ($item.info.name) · ($item.info.workspace_label) ==="
    if $p.already_template {
        print $"already on the six-column template — ($item.cards | length) cards, 0 changes"
        return
    }
    for r in $p.renames {
        print $"  rename: '($r.from)' → '($r.to)'"
    }
    if not ($p.creates | is-empty) {
        print $"  create: ($p.creates | str join ', ')"
    }
    $p.moves | group-by to_column | items {|k, v| print $"  move: ($v | length) cards → ($k)" } | ignore
    for a in $p.archives {
        print $"  archive once empty: '($a.name)'"
    }
    print $"  origin labels applied: ($p.labels | length) · final columns: ($BOARD_TEMPLATE_LISTS | str join ', ')"
}

def save-backup [item: Inspected, labels: LabelRows]: nothing -> Text {
    let dir: Text = ($nu.home-dir | path join 'trello-lists' 'backups' | into string)
    log-step $"creating backup directory ($dir)"
    mkdir $dir
    let stamp: Text = (date now | format date "%Y%m%d-%H%M%S")
    let safe: Text = ($item.info.name | str replace -a -r '[^A-Za-z0-9_-]' '-')
    let file: Text = ($dir | path join $"repair-($safe)-($stamp).json" | into string)
    let snap: JsonValue = {board: $item.info, lists: $item.lists, cards: $item.cards, labels: $labels}
    log-step $"saving pre-repair backup to ($file)"
    $snap | to json --indent 2 | save -f $file
    $file
}

def fold-one-label [c: Creds, board_id: TrelloId, spec: LabelSpec, acc: LabelRows]: nothing -> LabelRows {
    let want: Text = ($spec.name | str lowercase)
    let hits: LabelRows = ($acc | where {|l| ($l.name | str lowercase) == $want })
    if not ($hits | is-empty) { return $acc }
    let made: LabelRow = (api-post $c "/labels" {name: $spec.name, color: $spec.color, idBoard: $board_id} | select id name color)
    $acc | append [$made]
}

def ensure-labels [c: Creds, board_id: TrelloId, plan: RepairPlan]: nothing -> LabelRows {
    let have: LabelRows = (read-labels $c $board_id)
    let specs: LabelSpecs = ($plan.labels | get label | uniq-by name)
    $specs | reduce --fold $have {|spec, acc| fold-one-label $c $board_id $spec $acc }
}

def apply-one-label [c: Creds, l: LabelStep, before_cards: CardRows, label_table: LabelRows]: nothing -> Count {
    let hits: LabelRows = ($label_table | where {|row| ($row.name | str lowercase) == ($l.label.name | str lowercase) })
    let cards: CardRows = ($before_cards | where {|card| $card.id == $l.card_id })
    if ($hits | is-empty) or ($cards | is-empty) { return 0 }
    let lid: TrelloId = ($hits | first | get id)
    if $lid in ($cards | first | get idLabels) { return 0 }
    api-post $c $"/cards/($l.card_id)/idLabels?value=($lid)" {} | ignore
    1
}

def apply-labels [c: Creds, plan: RepairPlan, before_cards: CardRows, label_table: LabelRows]: nothing -> Count {
    $plan.labels | reduce --fold 0 {|l, acc| $acc + (apply-one-label $c $l $before_cards $label_table) }
}

def apply-plan [c: Creds, item: Inspected]: nothing -> nothing {
    let p: RepairPlan = $item.plan
    if $p.already_template {
        print $"✓ ($item.info.name): already on template · ($item.cards | length) cards · 0 writes"
        return
    }

    let before_labels: LabelRows = (read-labels $c $item.info.id)
    let backup_file: Text = (save-backup $item $before_labels)
    print $"  backup: ($backup_file)"

    for r in $p.renames {
        api-put $c $"/lists/($r.list_id)" {name: $r.to} | ignore
    }
    for name in $p.creates {
        api-post $c $"/boards/($item.info.id)/lists" {name: $name, pos: 'bottom'} | ignore
    }

    let label_table: LabelRows = (ensure-labels $c $item.info.id $p)
    apply-labels $c $p $item.cards $label_table | ignore

    for m in $p.moves {
        api-put $c $"/cards/($m.card_id)" {idList: $m.to_list_id, pos: 'bottom'} | ignore
    }

    let after_moves: CardRows = (read-cards $c $item.info.id)
    let non_empty: Texts = ($p.archives | each {|a|
        let n: Count = ($after_moves | where {|card| $card.idList == $a.list_id } | length)
        if $n == 0 { null } else { $a.name }
    } | compact)
    if not ($non_empty | is-empty) {
        print -e $"⛔ refusing to archive non-empty lists: ($non_empty | str join ', ') — repair stopped on ($item.info.name), backup at ($backup_file)"
        exit 1
    }
    for a in $p.archives {
        api-put $c $"/lists/($a.list_id)" {closed: true} | ignore
    }

    let current_lists: ListRows = (read-lists $c $item.info.id)
    for pc in (pos-changes $current_lists) {
        api-put $c $"/lists/($pc.id)" {pos: $pc.pos} | ignore
    }

    let final_lists: ListRows = (read-lists $c $item.info.id)
    let final_cards: CardRows = (read-cards $c $item.info.id)
    let errs: Texts = (verify-errors $p $item.cards $final_lists $final_cards)
    if not ($errs | is-empty) {
        $errs | each {|e| print -e $"⛔ ($item.info.name): ($e)" } | ignore
        exit 1
    }
    print $"✓ ($item.info.name) verified: six template columns in order · ($p.renames | length) renamed · ($p.creates | length) created · ($p.moves | length) moved · ($p.archives | length) archived · ($final_cards | length)/($item.cards | length) cards intact"
}

def select-boards [all_infos: BoardInfos, selectors: Texts, all_flag: Flag]: nothing -> BoardInfos {
    if $all_flag { return $all_infos }
    let labeled: LabeledItems = ($all_infos | each {|b| {id: $b.id, name: $b.name, label: $b.name} })
    let results: SelHits = ($selectors | each {|s| {selector: $s, board: (resolve-selector $s $all_infos $labeled)} })
    let unknown: Texts = ($results | where {|r| $r.board == null } | get selector)
    if not ($unknown | is-empty) {
        print -e $"⛔ unknown board selectors: ($unknown | str join ', ') — open boards: ($all_infos | get name | str join ', ')"
        exit 1
    }
    $results | get board | compact | uniq-by id
}

def main [
    --board: Text = ''
    --boards: Text = ''
    --all
    --dry-run
    --choices
]: nothing -> nothing {
    let selectors: Texts = (split-selectors $board $boards)
    if $all and (not ($selectors | is-empty)) {
        print -e '⛔ pass --all or explicit --board/--boards, not both'
        exit 1
    }
    if (not $all) and (not $choices) and ($selectors | is-empty) {
        print -e '⛔ choose boards: --board <id-or-name>, --boards <a,b>, --all, or --choices · nothing written'
        exit 1
    }

    let c: Creds = (load-creds)
    let infos: BoardInfos = (get-board-infos $c)

    if $choices {
        let inspected: InspectedList = ($infos | each {|info| inspect-board $c $info })
        let rows: ChoiceRows = ($inspected | each {|it|
            {
                id: $it.info.id
                name: $it.info.name
                workspace: $it.info.workspace
                workspace_label: $it.info.workspace_label
                columns: ($it.lists | get name)
                open_cards: ($it.cards | length)
                already_template: $it.plan.already_template
            }
        })
        let doc: ChoiceDoc = {template: $BOARD_TEMPLATE_LISTS, boards: $rows}
        print ($doc | to json)
        return
    }

    let chosen: BoardInfos = (select-boards $infos $selectors $all)
    if ($chosen | is-empty) {
        print -e $"⛔ no open boards matched the selection · open boards: ($infos | get name | str join ', ')"
        exit 1
    }
    let items: InspectedList = ($chosen | each {|info| inspect-board $c $info })

    for it in $items {
        print-plan $it
    }

    if $dry_run {
        let pending: Count = ($items | where {|it| not $it.plan.already_template } | length)
        print $"\ndry run: ($pending) boards to repair · ($items | length) selected · nothing written"
        return
    }

    for it in $items {
        apply-plan $c $it
    }
}
