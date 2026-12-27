#!/opt/homebrew/bin/nu
# create-trello-list.nu — create Trello cards from a clean task list on any
# workspace and any board. One task per line: `Task` lands in the board's
# first list (usually TODO); `Task | Status` lands in the list the status
# names (case-insensitive, a prefix of the list name is enough). A `  - item`
# line under a task becomes a checklist item on that card. Re-runs skip
# cards that already exist in that list. A new board (--create-board) starts
# with the six template columns BOARD_TEMPLATE_LISTS. With --guests <emails>
# (comma- or space-separated), each email is invited to the board as a normal
# member before any card is written. The messy→clean rewrite is the
# trello-create-list skill's job (LLM first, this script parses the clean file).
#
#   fleet create-trello-list <file> [--workspace <name>] [--board <name>] [--guests <emails>] [--dry-run]
#   fleet create-trello-list --create-board <name> [--workspace <name>] [--dry-run]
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

# boundary: Trello REST JSON — untrusted until a getter selects its typed columns
export type JsonValue = any

export type TrelloWorkspace = record<id: TrelloId, name: Text, displayName: Text>
export type TrelloWorkspaces = list<TrelloWorkspace>
export type TrelloBoard = record<id: TrelloId, name: Text>
export type TrelloBoards = list<TrelloBoard>
export type TrelloCard = record<id: TrelloId, name: Text, idList: TrelloId>
export type TrelloCards = list<TrelloCard>
export type CreatedCard = record<id: TrelloId, name: Text>
export type CreatedChecklist = record<id: TrelloId, name: Text>

export type ChecklistItem = record<line: int, text: Text>
export type ChecklistItems = list<ChecklistItem>
export type Task = record<line: int, text: Text, status: oneof<Text, nothing>, items: ChecklistItems>
export type Tasks = list<Task>
export type ParseIssue = record<line: int, raw: Text, problem: Text>
export type ParseIssues = list<ParseIssue>
export type TaskParse = record<tasks: Tasks, issues: ParseIssues>
export type ListRef = record<id: Text, name: Text>
export type ListRefs = list<ListRef>
export type ExistingCard = record<list_id: Text, name: Text>
export type ExistingCards = list<ExistingCard>
export type PlannedCard = record<line: int, name: Text, list_id: Text, list_name: Text, action: Text, items: ChecklistItems>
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
    let url: UrlText = $"($API)($path)&key=($c.key)&token=($c.token)"
    log-step $"trello GET ($path)"
    http get $url
}

def api-post [c: Creds, path: Text, body: JsonValue]: nothing -> JsonValue {
    let url: UrlText = $"($API)($path)?key=($c.key)&token=($c.token)"
    log-step $"trello POST ($path)"
    http post -t application/json $url $body
}

def api-put [c: Creds, path: Text, body: JsonValue]: nothing -> JsonValue {
    let url: UrlText = $"($API)($path)&key=($c.key)&token=($c.token)"
    log-step $"trello PUT ($path)"
    http put -t application/json $url $body
}

def get-workspaces [c: Creds]: nothing -> TrelloWorkspaces {
    api-get $c "/members/me/organizations?fields=id,name,displayName" | select id name displayName
}

def get-boards [c: Creds, org_id: TrelloId]: nothing -> TrelloBoards {
    api-get $c $"/organizations/($org_id)/boards?fields=id,name&filter=open" | select id name
}

def get-lists [c: Creds, board_id: TrelloId]: nothing -> ListRefs {
    api-get $c $"/boards/($board_id)/lists?fields=id,name&filter=open" | select id name
}

def get-cards [c: Creds, board_id: TrelloId]: nothing -> ExistingCards {
    let rows: TrelloCards = (api-get $c $"/boards/($board_id)/cards?fields=id,name,idList" | select id name idList)
    $rows | each {|r| {list_id: $r.idList, name: $r.name}}
}

def create-card [c: Creds, list_id: TrelloId, name: Text]: nothing -> CreatedCard {
    let body: JsonValue = {idList: $list_id, name: $name, pos: 'bottom'}
    api-post $c "/cards" $body | select id name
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

# Invite each email to the board as a normal member; return failures as text.
def invite-guests [c: Creds, board_id: TrelloId, emails: EmailList]: nothing -> TextList {
    $emails | each {|email|
        try {
            api-put $c $"/boards/($board_id)/members?email=($email | url encode)&type=normal" (guest-invite-body $email) | ignore
            null
        } catch {|e| $"($email): ($e.msg)" }
    } | compact
}

# Invite guests before any card is written; exit 1 on any failed invite.
def run-guest-invites [c: Creds, board_id: TrelloId, board_name: Text, emails: EmailList]: nothing -> nothing {
    if ($emails | is-empty) { return }
    let failures: TextList = (invite-guests $c $board_id $emails)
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

# --create-board <name>: make a new board in the workspace with the template
# columns (BOARD_TEMPLATE_LISTS), print them, and save the board as the new
# default. An exact existing name is refused so a re-run never makes a
# duplicate board.
def create-board-mode [c: Creds, defs: Defaults, wanted_ws: Text, name: Text, dry_run: Flag]: nothing -> nothing {
    let ws: LabeledItem = (resolve-workspace $c $wanted_ws $defs)
    let boards: TrelloBoards = (get-boards $c $ws.id)
    let taken: MaybeItem = (find-exact $name (labeled-boards $boards))
    if ($taken != null) {
        let existing_name: Text = ($taken | get name)
        print -e $"⛔ a board named '($existing_name)' already exists in ($ws.name) — use --board '($existing_name)'"
        exit 1
    }
    if $dry_run {
        let names: Text = ($BOARD_TEMPLATE_LISTS | str join ', ')
        print $"dry run: would create board '($name)' in ($ws.name) with lists: ($names) — nothing written"
        return
    }
    let made: TrelloBoard = (create-board $c $ws.id $name)
    $BOARD_TEMPLATE_LISTS | each {|l| create-list $c $made.id $l } | ignore
    let lists: TextList = ((get-lists $c $made.id) | get name)
    save-defaults {workspace: $ws.name, board: $made.name, file: $defs.file}
    print $"✓ board '($made.name)' created in ($ws.name)"
    print $"  lists: ($lists | str join ', ')"
}

def main [
    file: Text = ''
    --workspace: Text = ''
    --board: Text = ''
    --create-board: Text = ''
    --guests: Text = ''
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
    if not ($create_board | is-empty) {
        let c: Creds = (load-creds)
        let defs: Defaults = (load-defaults)
        create-board-mode $c $defs $workspace $create_board $dry_run
        return
    }
    if ($file | is-empty) {
        print -e '⛔ pass the task file: fleet create-trello-list <file> [--workspace <name>] [--board <name>] [--guests <emails>] [--dry-run] · or --create-board <name> [--workspace <name>]'
        exit 1
    }
    if not ($file | path exists) {
        print -e $"⛔ no such task file: ($file)"
        exit 1
    }
    let guest_parse: GuestEmailParse = (parse-guest-emails $guests)
    if not ($guest_parse.issues | is-empty) {
        print -e '⛔ invalid --guests — nothing was written:'
        $guest_parse.issues | each {|p| print -e $"  ($p)"} | ignore
        exit 1
    }
    let guest_emails: EmailList = $guest_parse.emails
    let content: Text = (open --raw $file)
    let parsed: TaskParse = (parse-tasks $content)
    if not ($parsed.issues | is-empty) {
        print -e '⛔ the task file has issues — nothing was created:'
        $parsed.issues | each {|i| print -e $"  line ($i.line): ($i.problem) — ($i.raw | str trim)"} | ignore
        exit 1
    }
    if ($parsed.tasks | is-empty) {
        print 'the task file has no tasks — nothing to do'
        return
    }

    let c: Creds = (load-creds)
    let defs: Defaults = (load-defaults)
    let ws: LabeledItem = (resolve-workspace $c $workspace $defs)

    let boards: TrelloBoards = (get-boards $c $ws.id)
    let board_names: Text = ($boards | get name | str join ', ')
    let board_wanted: Text = (if ($board | is-empty) { $defs.board } else { $board })
    if ($board_wanted | is-empty) {
        print -e $"⛔ no board — pass --board <name> · boards of ($ws.name): ($board_names) · or --create-board <name>"
        exit 1
    }
    let board_hit: MaybeItem = (find-item $board_wanted (labeled-boards $boards))
    if ($board_hit == null) {
        print -e $"⛔ unknown board '($board_wanted)' in ($ws.name) — boards: ($board_names) · or --create-board '($board_wanted)'"
        exit 1
    }
    let board: LabeledItem = $board_hit

    let lists: ListRefs = (get-lists $c $board.id)
    if ($lists | is-empty) {
        print -e $"⛔ the board ($board.name) has no lists"
        exit 1
    }
    let existing: ExistingCards = (get-cards $c $board.id)
    let plan: Plan = (plan-cards $parsed.tasks $lists $existing)
    if not ($plan.issues | is-empty) {
        print -e '⛔ unknown statuses — nothing was created:'
        $plan.issues | each {|i| print -e $"  line ($i.line): ($i.problem) — ($i.text)"} | ignore
        exit 1
    }

    print ($plan.cards | each {|c| {line: $c.line, action: $c.action, list_name: $c.list_name, name: $c.name, items: ($c.items | length)}} | table)
    let todo: PlannedCards = ($plan.cards | where action == 'create')
    let already: Count = ($plan.cards | where action == 'exists' | length)
    let checks: Count = ($todo | get items | flatten | length)
    if $dry_run {
        print $"dry run: ($todo | length) cards to create on ($board.name) · ($already) already present · ($checks) checklist items(guest-note $guest_emails | into string) — nothing written"
        return
    }
    run-guest-invites $c $board.id $board.name $guest_emails
    $todo | each {|p|
        let card: CreatedCard = (create-card $c $p.list_id $p.name)
        if not ($p.items | is-empty) {
            create-checklist $c $card.id ($p.items | get text) | ignore
        }
    } | ignore
    save-defaults {workspace: $ws.name, board: $board.name, file: ($file | path expand | into string)}
    print $"✓ ($todo | length) cards created on ($board.name) · ($already) already present · ($checks) checklist items"
    $todo | group-by list_name | items {|k, v| print $"  ($k): ($v | length) created"} | ignore
}
