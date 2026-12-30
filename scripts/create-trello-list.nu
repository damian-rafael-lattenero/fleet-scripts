#!/opt/homebrew/bin/nu
# create-trello-list.nu — create Trello cards from a clean task list on any
# workspace and any board. One task per line: `Task` lands in the board's
# first list (usually TODO); `Task | Status` lands in the list the status
# names (case-insensitive, a prefix of the list name is enough). A `  - item`
# line under a task becomes a checklist item on that card. A trailing
# `| labels: P1` field adds board labels (P1 is red; other labels are Name or
# Name:color, default blue); missing labels are also added to `exists` cards. Re-runs skip
# cards that already exist in that list. A new board (--create-board) starts
# with the six template columns BOARD_TEMPLATE_LISTS and runs the same flow.
# With --admins <emails>
# (comma- or space-separated), each email becomes an administrator of the
# board: an existing member is promoted to admin, a new email is invited as
# admin. With --guests <emails>, each email is invited as a normal member
# before any card is written (an email in --admins is never normal-invited).
# With --promote-from <boards> (comma-separated board names), all open cards
# of those boards are copied into this board: a source list maps to the
# target list of the same name (else the first list), the copy keeps its
# labels, checklists and description, and a card already in the target list
# with the same name is skipped. The task file is optional when --promote-from
# or --create-board is given: with no file the run only creates the board
# and/or promotes the source boards' cards (an empty board filled from other
# boards). The messy→clean rewrite is the
# trello-create-list skill's job (LLM first, this script parses the clean file).
#
#   fleet create-trello-list <file> [--workspace <name>] [--board <name>] [--admins <emails>] [--guests <emails>] [--promote-from <boards>] [--dry-run]
#   fleet create-trello-list --board <name> --promote-from <boards> [--workspace <name>] [--admins <emails>] [--guests <emails>] [--dry-run]   # no task file
#   fleet create-trello-list --create-board <name> [--workspace <name>] [--admins <emails>] [--guests <emails>] [--promote-from <boards>] [--dry-run]
#   fleet create-trello-list --choices   # JSON: workspaces, their boards, last-used defaults
#
# State: ~/.config/trello/{key,token,defaults.json}.
#
# aliases: strict
use ../lib/create-trello-list.nu *
use ../lib/log.nu [log-step]

export type Text = string
export type Count = int
export type Flag = bool
export type TrelloId = string
export type UrlText = string
export type ApiKey = string
export type ApiToken = string
export type FilePath = string
export type ConfigDir = path
export type TextList = list<Text>

export type Creds = record<key: ApiKey, token: ApiToken>
export type Defaults = record<workspace: Text, board: Text, file: Text>
export type MaybeError = oneof<Text, nothing>

# boundary: Trello REST JSON — untrusted until a getter selects its typed columns
export type JsonValue = any

export type TrelloWorkspace = record<id: TrelloId, name: Text, displayName: Text>
export type TrelloWorkspaces = list<TrelloWorkspace>
export type TrelloBoard = record<id: TrelloId, name: Text>
export type TrelloBoards = list<TrelloBoard>
export type TrelloIds = list<TrelloId>
export type TrelloCard = record<id: TrelloId, name: Text, idList: TrelloId, idLabels: TrelloIds>
export type TrelloCards = list<TrelloCard>
export type CreatedCard = record<id: TrelloId, name: Text>
export type CreatedChecklist = record<id: TrelloId, name: Text>
export type NamedRef = record<id: Text, name: Text>
export type CardLabelWork = record<card_id: TrelloId, have_labels: TrelloIds, labels: Labels>
export type CardLabelWorks = list<CardLabelWork>

export type ChecklistItem = record<line: int, text: Text>
export type ChecklistItems = list<ChecklistItem>
export type Task = record<line: int, text: Text, status: oneof<Text, nothing>, items: ChecklistItems, labels: Labels>
export type Tasks = list<Task>
export type ParseIssue = record<line: int, raw: Text, problem: Text>
export type ParseIssues = list<ParseIssue>
export type TaskParse = record<tasks: Tasks, issues: ParseIssues>
export type ListRef = record<id: Text, name: Text>
export type ListRefs = list<ListRef>
export type ExistingCard = record<list_id: Text, name: Text>
export type ExistingCards = list<ExistingCard>
export type PlannedCard = record<line: int, name: Text, list_id: Text, list_name: Text, action: Text, items: ChecklistItems, labels: Labels>
export type PlannedCards = list<PlannedCard>
export type PlanIssue = record<line: int, text: Text, problem: Text>
export type PlanIssues = list<PlanIssue>
export type Plan = record<cards: PlannedCards, issues: PlanIssues>
export type LabeledItem = record<id: Text, name: Text, label: Text>
export type LabeledItems = list<LabeledItem>
export type MaybeItem = oneof<LabeledItem, nothing>

export type ChoiceBoard = record<name: Text, lists: TextList>
export type ChoiceBoards = list<ChoiceBoard>
export type ChoiceEntry = record<name: Text, label: Text, boards: ChoiceBoards>
export type ChoiceEntries = list<ChoiceEntry>
export type ChoiceDoc = record<workspaces: ChoiceEntries, default_workspace: Text, default_board: Text, last_file: Text>

const API: UrlText = "https://api.trello.com/1"

# ── state: ~/.config/trello ────────────────────────────────────────────────

def config-dir []: nothing -> ConfigDir {
    $nu.home-dir | path join '.config' 'trello'
}

def defaults-path []: nothing -> Text {
    (config-dir) | path join 'defaults.json' | into string
}

def load-creds []: nothing -> Creds {
    let dir: ConfigDir = (config-dir)
    let key_path: Text = ($dir | path join 'key' | into string)
    let token_path: Text = ($dir | path join 'token' | into string)
    if not ($key_path | path exists) or not ($token_path | path exists) {
        print -e $"⛔ missing credentials: need ($key_path) and ($token_path)"
        print -e '  trello.com/apps/admin → your app → Trello Auth → Generate a new API Key, then the Token link (Allow). Put each value on one plain line in its file.'
        exit 1
    }
    {key: (open --raw $key_path | str trim), token: (open --raw $token_path | str trim)}
}

def load-defaults []: nothing -> Defaults {
    let p: Text = (defaults-path)
    if not ($p | path exists) { return {workspace: '', board: '', file: ''} }
    let raw: JsonValue = (try { open --raw $p | from json } catch { {} })
    {
        workspace: ($raw.workspace? | default '')
        board: ($raw.board? | default '')
        file: ($raw.file? | default '')
    }
}

def save-defaults [d: Defaults]: nothing -> nothing {
    log-step 'saving defaults to ~/.config/trello/defaults.json'
    $d | to json | save -f (defaults-path)
}

# ── Trello REST boundary: each getter selects its typed columns ────────────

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
    let url: UrlText = $"($API)($path)&key=($c.key)&token=($c.token)"
    log-step $"trello PUT ($path)"
    http put -t application/json $url $body
}

def get-board-org-ids [c: Creds]: nothing -> TrelloIds {
    api-get $c "/members/me/boards?filter=open&fields=idOrganization" | get idOrganization | where {|id| not ($id | is-empty) } | uniq
}

# Org memberships plus workspaces of boards the user belongs to as a board
# guest — a board in someone else's workspace is absent from /organizations.
def get-workspaces [c: Creds]: nothing -> TrelloWorkspaces {
    let member_ws: TrelloWorkspaces = (api-get $c "/members/me/organizations?fields=id,name,displayName" | select id name displayName)
    let member_ids: TrelloIds = ($member_ws | get id)
    let missing_ids: TrelloIds = ((get-board-org-ids $c) | where {|id| $id not-in $member_ids })
    let board_ws: TrelloWorkspaces = ($missing_ids | each {|oid|
        try {
            api-get $c $"/organizations/($oid)?fields=id,name,displayName" | select id name displayName
        } catch {
            {id: $oid, name: $oid, displayName: $oid}
        }
    })
    merge-workspaces $member_ws $board_ws
}

def get-boards [c: Creds, org_id: TrelloId]: nothing -> TrelloBoards {
    api-get $c $"/organizations/($org_id)/boards?fields=id,name&filter=open" | select id name
}

def get-lists [c: Creds, board_id: TrelloId]: nothing -> ListRefs {
    api-get $c $"/boards/($board_id)/lists?fields=id,name&filter=open" | select id name
}

def get-board-cards [c: Creds, board_id: TrelloId]: nothing -> TrelloCards {
    api-get $c $"/boards/($board_id)/cards?fields=id,name,idList,idLabels" | select id name idList idLabels
}

def create-card [c: Creds, list_id: TrelloId, name: Text]: nothing -> CreatedCard {
    let body: JsonValue = {idList: $list_id, name: $name, pos: 'bottom'}
    api-post $c "/cards" $body | select id name
}

# Board labels as LabeledItems so find-exact resolves them like any named item.
def get-board-labels [c: Creds, board_id: TrelloId]: nothing -> LabeledItems {
    api-get $c $"/boards/($board_id)/labels?fields=id,name&limit=1000" | select id name | each {|r| {id: $r.id, name: $r.name, label: $r.name} }
}

def create-board-label [c: Creds, board_id: TrelloId, spec: LabelSpec]: nothing -> LabeledItem {
    let body: JsonValue = {name: $spec.name, color: $spec.color, idBoard: $board_id}
    let made: NamedRef = (api-post $c "/labels" $body | select id name)
    {id: $made.id, name: $made.name, label: $made.name}
}

# Ensure every requested label spec exists on the board; return the label table.
def ensure-board-labels [c: Creds, board_id: TrelloId, specs: Labels]: nothing -> LabeledItems {
    if ($specs | is-empty) { return [] }
    let have: LabeledItems = (get-board-labels $c $board_id)
    $specs | reduce --fold $have {|spec, acc|
        let hit: MaybeItem = (find-exact $spec.name $acc)
        if $hit != null { $acc } else { $acc | append (create-board-label $c $board_id $spec) }
    }
}

# Add label IDs not yet on the card; return how many were added.
def apply-card-labels [c: Creds, card_id: TrelloId, label_ids: IdList]: nothing -> Count {
    if ($label_ids | is-empty) { return 0 }
    $label_ids | each {|lid| api-post $c $"/cards/($card_id)/idLabels?value=($lid)" {} | ignore }
    $label_ids | length
}

def run-card-labels [c: Creds, works: CardLabelWorks, board_labels: LabeledItems]: nothing -> Count {
    if ($works | is-empty) { return 0 }
    $works | each {|w|
        apply-card-labels $c $w.card_id (pending-label-ids $w.labels $board_labels $w.have_labels)
    } | math sum
}

# Pair an `exists` planned card with its current Trello card (for its idLabels).
def exists-label-work [p: PlannedCard, acc: CardLabelWorks, board_cards: TrelloCards]: nothing -> CardLabelWorks {
    let hits: TrelloCards = ($board_cards | where {|r| ($r.idList == $p.list_id) and ($r.name == $p.name)})
    if ($hits | is-empty) { return $acc }
    let h: TrelloCard = ($hits | first)
    $acc | append {card_id: $h.id, have_labels: $h.idLabels, labels: $p.labels}
}

# Create a board in a workspace without Trello's default lists — the caller
# seeds the template columns.
def create-board [c: Creds, org_id: TrelloId, name: Text]: nothing -> TrelloBoard {
    let body: JsonValue = {name: $name, idOrganization: $org_id, defaultLists: false}
    api-post $c "/boards" $body | select id name
}

# One list at the bottom of a board.
def create-list [c: Creds, board_id: TrelloId, name: Text]: nothing -> ListRef {
    let body: JsonValue = {name: $name, pos: 'bottom'}
    api-post $c $"/boards/($board_id)/lists" $body | select id name
}

# One checklist named 'Checklist' on a card, one check item per sub-item line.
def create-checklist [c: Creds, card_id: TrelloId, items: TextList]: nothing -> CreatedChecklist {
    let body: JsonValue = {idCard: $card_id, name: 'Checklist', pos: 'bottom'}
    let made: CreatedChecklist = (api-post $c "/checklists" $body | select id name)
    $items | each {|it| api-post $c $"/checklists/($made.id)/checkItems" {name: $it, pos: 'bottom', checked: false} | ignore } | ignore
    $made
}

# Invite each email to the board with the given role (normal or admin);
# return failures as text.
def invite-role [c: Creds, board_id: TrelloId, emails: EmailList, role: Text]: nothing -> TextList {
    $emails | each {|email|
        try {
            api-put $c $"/boards/($board_id)/members?email=($email | url encode)&type=($role)" (guest-invite-body $email) | ignore
            null
        } catch {|e| $"($email): ($e.msg)" }
    } | compact
}

# Board memberships with their roles.
def get-memberships [c: Creds, board_id: TrelloId]: nothing -> Memberships {
    api-get $c $"/boards/($board_id)/memberships" | select id idMember memberType | each {|r| {id: $r.id, idMember: $r.idMember, memberType: $r.memberType} }
}

# The Trello member id for an email, or null when the search finds none.
def member-id-by-email [c: Creds, email: Text]: nothing -> MaybeText {
    try {
        let rows: MemberRefs = (api-get $c $"/search/members?query=($email | url encode)&limit=5" | select id)
        first-member-id $rows
    } catch { null }
}

# Make one email an administrator: promote an existing member to admin or
# invite a new email as admin. Returns null on success, an error line otherwise.
def ensure-admin [c: Creds, board_id: TrelloId, memberships: Memberships, email: Text]: nothing -> MaybeError {
    let mid: MaybeText = (member-id-by-email $c $email)
    let action: Text = (admin-action $memberships $mid)
    if $action == 'already' { return null }
    try {
        if $action == 'promote' {
            let m: MaybeMembership = (membership-of ($mid | default '') $memberships)
            let row: Membership = $m
            api-put $c $"/boards/($board_id)/memberships/($row.id)?type=admin" {} | ignore
        } else {
            api-put $c $"/boards/($board_id)/members?email=($email | url encode)&type=admin" (guest-invite-body $email) | ignore
        }
        null
    } catch {|e| $"($email): ($e.msg)" }
}

# All admin-email failures on a board (empty when every admin is in place).
def admin-failures [c: Creds, board_id: TrelloId, emails: EmailList]: nothing -> TextList {
    if ($emails | is-empty) { return [] }
    let memberships: Memberships = (get-memberships $c $board_id)
    $emails | each {|e| ensure-admin $c $board_id $memberships $e } | compact
}

# Make admins before any card is written; exit 1 on any failure.
def run-admin-adds [c: Creds, board_id: TrelloId, board_name: Text, emails: EmailList]: nothing -> nothing {
    if ($emails | is-empty) { return }
    let failures: TextList = (admin-failures $c $board_id $emails)
    if not ($failures | is-empty) {
        print -e $"⛔ administrators could not be added on ($board_name) — no cards created:"
        $failures | each {|f| print -e $"  ($f)"} | ignore
        exit 1
    }
    print $"✓ ($emails | length) administrators added on ($board_name)"
}

# Invite guests before any card is written; exit 1 on any failed invite.
def run-guest-invites [c: Creds, board_id: TrelloId, board_name: Text, emails: EmailList]: nothing -> nothing {
    if ($emails | is-empty) { return }
    let failures: TextList = (invite-role $c $board_id $emails 'normal')
    if not ($failures | is-empty) {
        print -e $"⛔ guests could not be invited on ($board_name) — no cards created:"
        $failures | each {|f| print -e $"  ($f)"} | ignore
        exit 1
    }
    print $"✓ ($emails | length) guests invited on ($board_name)"
}

# Dry-run suffix naming the pending guest invites, or empty when there are none.
def guest-note [emails: EmailList]: nothing -> Text {
    if ($emails | is-empty) { return '' }
    $" · ($emails | length) guests to invite"
}

# Dry-run suffix naming the pending administrator adds, or empty.
def admin-note [emails: EmailList]: nothing -> Text {
    if ($emails | is-empty) { return '' }
    $" · ($emails | length) administrators to add"
}

# Dry-run suffix naming the pending promoted cards, or empty.
def promo-note [plan: PromoRows, names: BoardNames]: nothing -> Text {
    if ($names | is-empty) { return '' }
    let todo: Count = ($plan | where action == 'create' | length)
    let already: Count = ($plan | where action == 'exists' | length)
    $" · ($todo) to promote · ($already) already present"
}

# ── choices for the skill's questions ──────────────────────────────────────

def labeled-workspaces [rows: TrelloWorkspaces]: nothing -> LabeledItems {
    $rows | each {|w| {id: $w.id, name: $w.name, label: $w.displayName}}
}

def labeled-boards [rows: TrelloBoards]: nothing -> LabeledItems {
    $rows | each {|b| {id: $b.id, name: $b.name, label: $b.name}}
}

def choices-json [c: Creds]: nothing -> Text {
    let defs: Defaults = (load-defaults)
    let workspaces: TrelloWorkspaces = (get-workspaces $c)
    let entries: ChoiceEntries = ($workspaces | each {|w|
        let boards: TrelloBoards = (get-boards $c $w.id)
        let board_rows: ChoiceBoards = ($boards | each {|b|
            {name: $b.name, lists: ((get-lists $c $b.id) | get name)}
        })
        {name: $w.name, label: $w.displayName, boards: $board_rows}
    })
    let doc: ChoiceDoc = {
        workspaces: $entries
        default_workspace: $defs.workspace
        default_board: $defs.board
        last_file: $defs.file
    }
    $doc | to json
}

# ── edge ───────────────────────────────────────────────────────────────────

# The workspace named on the command line, or the last-used default; exit 1
# with the list of workspaces when it matches none.
def resolve-workspace [c: Creds, wanted: Text, defs: Defaults]: nothing -> LabeledItem {
    let ws_items: LabeledItems = (labeled-workspaces (get-workspaces $c))
    let ws_names: Text = ($ws_items | get name | str join ', ')
    let ws_wanted: Text = (if ($wanted | is-empty) { $defs.workspace } else { $wanted })
    if ($ws_wanted | is-empty) {
        print -e $"⛔ no workspace — pass --workspace <name> · workspaces: ($ws_names)"
        exit 1
    }
    let hit: MaybeItem = (find-item $ws_wanted $ws_items)
    if ($hit == null) {
        print -e $"⛔ unknown workspace '($ws_wanted)' — workspaces: ($ws_names)"
        exit 1
    }
    $hit
}

export type BoardWorkspaceHit = record<board: LabeledItem, ws_name: Text, ws_label: Text>
export type MaybeBoardWorkspaceHit = oneof<BoardWorkspaceHit, nothing>
export type BoardWorkspaceHits = list<BoardWorkspaceHit>

# --board given without its workspace: exact-name lookup across the other
# accessible workspaces (org memberships and guest boards). None → null.
def find-board-elsewhere [c: Creds, wanted: Text, current_ws_id: TrelloId]: nothing -> MaybeBoardWorkspaceHit {
    let others: TrelloWorkspaces = ((get-workspaces $c) | where {|w| $w.id != $current_ws_id })
    let found: BoardWorkspaceHits = ($others | each {|w|
        let hit: MaybeItem = (find-exact $wanted (labeled-boards (get-boards $c $w.id)))
        if $hit == null { null } else { {board: $hit, ws_name: $w.name, ws_label: $w.displayName} }
    } | compact)
    if ($found | is-empty) { return null }
    $found | first
}

# Exact board-name lookup across every accessible workspace.
def find-board-anywhere [c: Creds, wanted: Text]: nothing -> MaybeBoardWorkspaceHit {
    let wss: TrelloWorkspaces = (get-workspaces $c)
    let hits: BoardWorkspaceHits = ($wss | each {|w|
        let hit: MaybeItem = (find-exact $wanted (labeled-boards (get-boards $c $w.id)))
        if $hit == null { null } else { {board: $hit, ws_name: $w.name, ws_label: $w.displayName} }
    } | compact)
    if ($hits | is-empty) { null } else { $hits | first }
}

# Resolve every --promote-from board name to its open cards with source list
# names. Unknown names and the target board itself refuse the run up front.
def load-promo-sources [c: Creds, names: BoardNames, target_id: TrelloId, target_name: Text]: nothing -> PromoSources {
    $names | each {|name|
        let hit: MaybeBoardWorkspaceHit = (find-board-anywhere $c $name)
        if $hit == null {
            print -e $"⛔ unknown promote source board '($name)'"
            exit 1
        }
        let src: LabeledItem = ($hit | get board)
        if $src.id == $target_id {
            print -e $"⛔ cannot promote from the target board '($target_name)'"
            exit 1
        }
        let src_lists: ListRefs = (get-lists $c $src.id)
        let src_cards: TrelloCards = (get-board-cards $c $src.id)
        let cards: PromoCards = ($src_cards | each {|card|
            let hits: ListRefs = ($src_lists | where id == $card.idList)
            let list_name: Text = (if ($hits | is-empty) { '' } else { $hits | first | get name })
            {id: $card.id, name: $card.name, list: $list_name}
        })
        {board: $src.name, cards: $cards}
    }
}

# Copy one source card into a target list, keeping labels, checklists and
# description (Trello's card copy: idCardSource + keepFromSource all).
def copy-card [c: Creds, card_id: TrelloId, list_id: TrelloId]: nothing -> JsonValue {
    api-post $c '/cards' {idList: $list_id, idCardSource: $card_id, keepFromSource: 'all', pos: 'bottom'}
}

# A resolved target board with the workspace it lives in and its open lists.
export type BoardTarget = record<board: LabeledItem, ws_name: Text, lists: ListRefs>

# --create-board <name>: make a new board in the workspace with the template
# columns (BOARD_TEMPLATE_LISTS), print the receipt lines, and return it with
# its fresh lists. An exact existing name is refused before this runs.
def create-template-board [c: Creds, ws: LabeledItem, name: Text]: nothing -> BoardTarget {
    let made: TrelloBoard = (create-board $c $ws.id $name)
    $BOARD_TEMPLATE_LISTS | each {|l| create-list $c $made.id $l } | ignore
    let lists: ListRefs = (get-lists $c $made.id)
    print $"✓ board '($made.name)' created in ($ws.name)"
    print $"  lists: ($lists | get name | str join ', ')"
    {board: {id: $made.id, name: $made.name, label: $made.name}, ws_name: $ws.name, lists: $lists}
}

# The existing board named by --board (or the saved default): local match
# first, then a lookup across the other accessible workspaces. Exit 1 when it
# matches no board or the board has no lists.
def resolve-target-board [c: Creds, ws: LabeledItem, defs: Defaults, wanted: Text, boards: TrelloBoards]: nothing -> BoardTarget {
    let board_names: Text = ($boards | get name | str join ', ')
    let board_wanted: Text = (if ($wanted | is-empty) { $defs.board } else { $wanted })
    if ($board_wanted | is-empty) {
        print -e $"⛔ no board — pass --board <name> · boards of ($ws.name): ($board_names) · or --create-board <name>"
        exit 1
    }
    let local_hit: MaybeItem = (find-item $board_wanted (labeled-boards $boards))
    let away: MaybeBoardWorkspaceHit = (if $local_hit == null { find-board-elsewhere $c $board_wanted $ws.id } else { null })
    let board_hit: MaybeItem = (if $local_hit != null { $local_hit } else { $away.board? })
    if ($board_hit == null) {
        let searched: Text = ((get-workspaces $c) | get name | str join ', ')
        print -e $"⛔ unknown board '($board_wanted)' in ($ws.name) — boards here: ($board_names) · workspaces searched: ($searched) · or --create-board '($board_wanted)'"
        exit 1
    }
    let board: LabeledItem = $board_hit
    let target_ws_name: Text = ($away.ws_name? | default $ws.name)
    let away_label: Text = ($away.ws_label? | default '')
    if ($local_hit == null) and ($away_label != '') {
        print $"note: board '($board.name)' resolved in workspace '($away_label)' ($target_ws_name)"
    }
    let lists: ListRefs = (get-lists $c $board.id)
    if ($lists | is-empty) {
        print -e $"⛔ the board ($board.name) has no lists"
        exit 1
    }
    {board: $board, ws_name: $target_ws_name, lists: $lists}
}

def main [
    file: Text = ''
    --workspace: Text = ''
    --board: Text = ''
    --create-board: Text = ''
    --admins: Text = ''
    --guests: Text = ''
    --promote-from: Text = ''
    --choices
    --dry-run
]: nothing -> nothing {
    if $choices {
        let c: Creds = (load-creds)
        print (choices-json $c)
        return
    }
    if (not ($create_board | is-empty)) and (not ($board | is-empty)) {
        print -e '⛔ pass either --board <existing> or --create-board <new>, not both'
        exit 1
    }
    let admin_parse: GuestEmailParse = (parse-guest-emails $admins)
    if not ($admin_parse.issues | is-empty) {
        print -e '⛔ invalid --admins — nothing was written:'
        $admin_parse.issues | each {|p| print -e $"  ($p)"} | ignore
        exit 1
    }
    let admin_emails: EmailList = $admin_parse.emails
    let guest_parse: GuestEmailParse = (parse-guest-emails $guests)
    if not ($guest_parse.issues | is-empty) {
        print -e '⛔ invalid --guests — nothing was written:'
        $guest_parse.issues | each {|p| print -e $"  ($p)"} | ignore
        exit 1
    }
    let guest_emails: EmailList = (guests-without-admins $guest_parse.emails $admin_emails)
    let promo_names: BoardNames = (parse-board-names $promote_from)
    let creating: Flag = (not ($create_board | is-empty))
    if ($file | is-empty) and ($promo_names | is-empty) and (not $creating) {
        print -e '⛔ pass the task file: fleet create-trello-list <file> [--workspace <name>] [--board <name>] [--admins <emails>] [--guests <emails>] [--promote-from <boards>] [--dry-run] · or --create-board <name> [--workspace <name>] [--promote-from <boards>] · or --board <name> --promote-from <boards> (no task file)'
        exit 1
    }
    if not ($file | is-empty) and not ($file | path exists) {
        print -e $"⛔ no such task file: ($file)"
        exit 1
    }
    let content: Text = (if ($file | is-empty) { '' } else { open --raw $file })
    let parsed: TaskParse = (parse-tasks $content)
    if not ($parsed.issues | is-empty) {
        print -e '⛔ the task file has issues — nothing was created:'
        $parsed.issues | each {|i| print -e $"  line ($i.line): ($i.problem) — ($i.raw | str trim)"} | ignore
        exit 1
    }
    if ($parsed.tasks | is-empty) and ($promo_names | is-empty) and (not $creating) {
        print 'the task file has no tasks — nothing to do'
        return
    }

    let c: Creds = (load-creds)
    let defs: Defaults = (load-defaults)
    let ws: LabeledItem = (resolve-workspace $c $workspace $defs)
    let boards: TrelloBoards = (get-boards $c $ws.id)
    let taken: MaybeItem = (if $creating { find-exact $create_board (labeled-boards $boards) } else { null })
    if ($taken != null) {
        let existing_name: Text = ($taken | get name)
        print -e $"⛔ a board named '($existing_name)' already exists in ($ws.name) — use --board '($existing_name)'"
        exit 1
    }
    let promo_pre: PromoSources = (if $creating { load-promo-sources $c $promo_names '' $create_board } else { [] })
    if $creating and $dry_run {
        let names: Text = ($BOARD_TEMPLATE_LISTS | str join ', ')
        let anote: Text = (admin-note $admin_emails)
        let gnote: Text = (guest-note $guest_emails)
        let tmpl_lists: ListRefs = ($BOARD_TEMPLATE_LISTS | each {|n| {id: $n, name: $n}})
        let tmpl_plan: PromoRows = (plan-promotions $promo_pre $tmpl_lists [])
        let pnote: Text = (promo-note $tmpl_plan $promo_names)
        print $"dry run: would create board '($create_board)' in ($ws.name) with lists: ($names)($anote)($gnote)($pnote) — nothing written"
        return
    }
    let target: BoardTarget = (if $creating { create-template-board $c $ws $create_board } else { resolve-target-board $c $ws $defs $board $boards })
    let board: LabeledItem = $target.board
    let lists: ListRefs = $target.lists
    let promo_sources: PromoSources = (if $creating { $promo_pre } else { load-promo-sources $c $promo_names $board.id $board.name })
    let board_cards: TrelloCards = (if $creating { [] } else { get-board-cards $c $board.id })
    let existing: ExistingCards = ($board_cards | each {|r| {list_id: $r.idList, name: $r.name}})
    let plan: Plan = (plan-cards $parsed.tasks $lists $existing)
    if not ($plan.issues | is-empty) {
        print -e '⛔ unknown statuses — nothing was created:'
        $plan.issues | each {|i| print -e $"  line ($i.line): ($i.problem) — ($i.text)"} | ignore
        exit 1
    }

    if not ($parsed.tasks | is-empty) {
        print ($plan.cards | each {|c| {line: $c.line, action: $c.action, list_name: $c.list_name, name: $c.name, items: ($c.items | length), labels: ($c.labels | get name | str join ',')}} | table)
    }
    let todo: PlannedCards = ($plan.cards | where action == 'create')
    let already: Count = ($plan.cards | where action == 'exists' | length)
    let checks: Count = ($todo | get items | flatten | length)
    let needed_labels: Labels = (collect-labels $plan.cards)
    let seed_after_tasks: ExistingCards = ($existing | append ($todo | each {|p| {list_id: $p.list_id, name: $p.name}}))
    let promo_plan: PromoRows = (if ($promo_names | is-empty) { [] } else { plan-promotions $promo_sources $lists $seed_after_tasks })
    if not ($promo_names | is-empty) {
        print ($promo_plan | select source source_list list_name name action | table)
    }
    if $dry_run {
        let gnote: Text = (guest-note $guest_emails)
        let anote: Text = (admin-note $admin_emails)
        let pnote: Text = (promo-note $promo_plan $promo_names)
        print $"dry run: ($todo | length) cards to create on ($board.name) · ($already) already present · ($checks) checklist items($anote)($gnote)($pnote) — nothing written"
        return
    }
    run-admin-adds $c $board.id $board.name $admin_emails
    run-guest-invites $c $board.id $board.name $guest_emails
    let label_table: LabeledItems = (ensure-board-labels $c $board.id $needed_labels)
    let created_work: CardLabelWorks = ($todo | each {|p|
        let card: CreatedCard = (create-card $c $p.list_id $p.name)
        if not ($p.items | is-empty) {
            create-checklist $c $card.id ($p.items | get text) | ignore
        }
        {card_id: $card.id, have_labels: [], labels: $p.labels}
    })
    let exist_rows: PlannedCards = ($plan.cards | where action == 'exists')
    let exist_work: CardLabelWorks = ($exist_rows | reduce --fold [] {|p, acc| exists-label-work $p $acc $board_cards })
    let labels_added: Count = (run-card-labels $c ($created_work | append $exist_work) $label_table)
    let promo_todo: PromoRows = ($promo_plan | where action == 'create')
    $promo_todo | each {|row| copy-card $c $row.id $row.list_id | ignore } | ignore
    let saved_file: Text = (if ($file | is-empty) { $defs.file } else { $file | path expand | into string })
    save-defaults {workspace: $target.ws_name, board: $board.name, file: $saved_file}
    if not ($parsed.tasks | is-empty) {
        print $"✓ ($todo | length) cards created on ($board.name) · ($already) already present · ($checks) checklist items · ($labels_added) labels added"
        $todo | group-by list_name | items {|k, v| print $"  ($k): ($v | length) created"} | ignore
    }
    if not ($promo_names | is-empty) {
        let promo_already: Count = ($promo_plan | where action == 'exists' | length)
        print $"✓ ($promo_todo | length) cards promoted from ($promo_names | str join ', ') · ($promo_already) already present"
    }
}
