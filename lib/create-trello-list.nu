# create-trello-list.nu core — the pure half of the create-trello-list verb.
#
# Denotation: a task file line denotes a Task (text + optional status word);
# an indented line under a task denotes one checklist sub-item of it; a board
# denotes its ordered lists; a plan pairs every Task with the list its status
# names (or the first list when absent) — or carries a PlanIssue.
#
# aliases: strict
# purity: strict

export type Text = string
export type LineNo = int
export type Count = int
export type MaybeText = oneof<Text, nothing>
export type Flag = bool
export type Parts = list<string>

# ── labels ─────────────────────────────────────────────────────────────────

export type LabelColor = Text
export type LabelSpec = record<name: Text, color: LabelColor>
export type Labels = list<LabelSpec>
export type LabelIssues = list<Text>
export type LabelParse = record<labels: Labels, issues: LabelIssues>
export type LabelOutcome = record<spec: oneof<LabelSpec, nothing>, issue: oneof<Text, nothing>>
export type LabelOutcomes = list<LabelOutcome>
export type LabelAcc = record<labels: Labels, issues: LabelIssues>

# Trello's label color enum (OpenAPI components.schemas.Color).
export const LABEL_COLORS: list<LabelColor> = [
    "yellow"
    "purple"
    "blue"
    "red"
    "green"
    "orange"
    "black"
    "sky"
    "pink"
    "lime"
]

# One `Name` or `Name:color` token inside `labels: …`. `p1` (any case) defaults to
# name `P1` and color `red`; other labels default to `blue` unless `:color` given.
def parse-label-token [token: Text]: nothing -> LabelOutcome {
    let parts: Parts = ($token | split row ':')
    if ($parts | length) > 2 {
        return {spec: null, issue: $"invalid label '($token)' — use Name or Name:color"}
    }
    let name: Text = ($parts | first | str trim)
    if ($name | is-empty) {
        return {spec: null, issue: $"empty label name in '($token)'"}
    }
    let explicit_color: MaybeText = (if ($parts | length) == 2 { $parts | last | str trim | str lowercase } else { null })
    if ($explicit_color != null) and (not (($explicit_color | default '') in $LABEL_COLORS)) {
        return {spec: null, issue: $"unknown label color '($explicit_color | default '')' — allowed: ($LABEL_COLORS | str join ', ')"}
    }
    let canonical_name: Text = (if ($name | str lowercase) == 'p1' { 'P1' } else { $name })
    let default_color: LabelColor = (if $canonical_name == 'P1' { 'red' } else { 'blue' })
    let color: LabelColor = ($explicit_color | default $default_color)
    {spec: {name: $canonical_name, color: $color}, issue: null}
}

def label-step [o: LabelOutcome, acc: LabelAcc]: nothing -> LabelAcc {
    let fresh_issues: LabelIssues = ([$o] | where {|x| $x.issue != null} | get issue)
    let fresh_labels: Labels = ([$o] | where {|x| $x.spec != null} | get spec)
    {labels: ($acc.labels | append $fresh_labels), issues: ($acc.issues | append $fresh_issues)}
}

# Dedup by case-insensitive name, keeping the first spec's color.
def push-unique-label [l: LabelSpec, acc: Labels]: nothing -> Labels {
    if ($acc | any {|x| ($x.name | str lowercase) == ($l.name | str lowercase)}) { return $acc }
    $acc | append $l
}

# Parse the text after `labels:`. null means the row has no label field; empty
# text after an explicit `labels:` is an issue.
export def parse-labels [raw: MaybeText]: nothing -> LabelParse {
    if $raw == null { return {labels: [], issues: []} }
    let text: Text = ($raw | default '')
    if ($text | str trim | is-empty) { return {labels: [], issues: ['empty labels after labels:']} }
    let tokens: Parts = ($text | split row ',' | each {|t| $t | str trim} | where {|t| not ($t | is-empty)})
    let outcomes: LabelOutcomes = ($tokens | each {|t| parse-label-token $t })
    let folded: LabelAcc = ($outcomes | reduce --fold {labels: [], issues: []} {|o, a| label-step $o $a })
    let unique: Labels = ($folded.labels | reduce --fold [] {|l, a| push-unique-label $l $a })
    {labels: $unique, issues: $folded.issues}
}

# Only a LAST pipe field starting with `labels:` (case-insensitive) is a label
# field — `A | B | Hecho` keeps meaning title `A | B` with status `Hecho`.
def has-label-field? [parts: Parts]: nothing -> Flag {
    if ($parts | length) < 2 { return false }
    ($parts | last | str trim | str lowercase) | str starts-with 'labels:'
}

# ── task file parsing ──────────────────────────────────────────────────────

export type ChecklistItem = record<line: LineNo, text: Text>
export type ChecklistItems = list<ChecklistItem>

export type Task = record<line: LineNo, text: Text, status: MaybeText, items: ChecklistItems, labels: Labels>
export type Tasks = list<Task>
export type ParseIssue = record<line: LineNo, raw: Text, problem: Text>
export type ParseIssues = list<ParseIssue>
export type TaskParse = record<tasks: Tasks, issues: ParseIssues>

export type RawRow = record<line: LineNo, raw: Text>
export type RawRows = list<RawRow>
export type RowParse = record<line: LineNo, task: oneof<Task, nothing>, issue: oneof<ParseIssue, nothing>>
export type RowParses = list<RowParse>
export type ParseAcc = record<tasks: Tasks, issues: ParseIssues>

# blank lines and '#' comments carry no task
def skip-row? [raw: Text]: nothing -> Flag {
    let t: Text = ($raw | str trim)
    ($t | is-empty) or ($t | str starts-with '#')
}

# Drop a leading markdown bullet ("- ", "* ", "• ", or a bare bullet) when present.
def clean-text [raw: Text]: nothing -> Text {
    $raw | str trim | str replace -r '^[-*•](\s+|$)' '' | str trim
}

# A line is indented when leading whitespace is present; only an indented line
# can be a sub-item.
def indented? [raw: Text]: nothing -> Flag {
    (($raw | str trim --left) | str length) < ($raw | str length)
}

# The last non-label `|` separates the status; everything before it is the card
# name. A trailing `| labels: …` field adds labels, with status optional.
def parse-row [r: RawRow]: nothing -> RowParse {
    let parts: Parts = (clean-text $r.raw | split row '|')
    let labeled: Flag = (has-label-field? $parts)
    let main_parts: Parts = (if $labeled { $parts | take (($parts | length) - 1) } else { $parts })
    let label_raw: MaybeText = (if $labeled { $parts | last | str trim | str substring 7.. } else { null })
    let lp: LabelParse = (parse-labels $label_raw)
    if not ($lp.issues | is-empty) {
        return {line: $r.line, task: null, issue: {line: $r.line, raw: $r.raw, problem: ($lp.issues | str join '; ')}}
    }
    let status: MaybeText = (if ($main_parts | length) == 1 { null } else { $main_parts | last | str trim })
    let name: Text = (
        if ($main_parts | length) == 1 {
            $main_parts | first | str trim
        } else {
            $main_parts | take (($main_parts | length) - 1) | str join '|' | str trim
        }
    )
    if ($name | is-empty) {
        return {line: $r.line, task: null, issue: {line: $r.line, raw: $r.raw, problem: 'empty task'}}
    }
    let empty_status: Flag = (if $status == null { false } else { $status | is-empty })
    if $empty_status {
        return {line: $r.line, task: null, issue: {line: $r.line, raw: $r.raw, problem: 'empty status after the |'}}
    }
    {line: $r.line, task: {line: $r.line, text: $name, status: $status, items: [], labels: $lp.labels}, issue: null}
}

# Append one checklist item to the task above it (the last task so far).
def append-item [tasks: Tasks, item: ChecklistItem]: nothing -> Tasks {
    let n: Count = ($tasks | length)
    let head: Tasks = ($tasks | take ($n - 1))
    let last: Task = ($tasks | last)
    $head | append [($last | update items { $in | append $item })]
}

# A plain row is a task, or a ParseIssue.
def parse-plain-row [r: RawRow, acc: ParseAcc]: nothing -> ParseAcc {
    let row: RowParse = (parse-row $r)
    if ($row.issue != null) {
        let fresh_issues: ParseIssues = ([$row] | where {|p| $p.issue != null} | get issue)
        return {tasks: $acc.tasks, issues: ($acc.issues | append $fresh_issues)}
    }
    let fresh_tasks: Tasks = ([$row] | where {|p| $p.task != null} | get task)
    {tasks: ($acc.tasks | append $fresh_tasks), issues: $acc.issues}
}

# Fold one live row: an indented row is a checklist sub-item of the task
# above it; a plain row is handled by parse-plain-row.
def parse-step [r: RawRow, acc: ParseAcc]: nothing -> ParseAcc {
    if not (indented? $r.raw) { return (parse-plain-row $r $acc) }
    if ($acc.tasks | is-empty) {
        return {tasks: $acc.tasks, issues: ($acc.issues | append [{line: $r.line, raw: $r.raw, problem: 'sub-item with no task above it'}])}
    }
    let text: Text = (clean-text $r.raw)
    if ($text | is-empty) {
        return {tasks: $acc.tasks, issues: ($acc.issues | append [{line: $r.line, raw: $r.raw, problem: 'empty sub-item'}])}
    }
    {tasks: (append-item $acc.tasks {line: $r.line, text: $text}), issues: $acc.issues}
}

# Parse the whole file: every live row becomes a Task, a checklist sub-item of
# the task above it, or a ParseIssue. A UTF-8 BOM and CRLF endings are
# normalised away at the door.
export def parse-tasks [content: Text]: nothing -> TaskParse {
    let rows: RawRows = ($content | str replace -r "^\u{FEFF}" "" | lines | enumerate | each {|r| {line: ($r.index + 1), raw: $r.item}})
    let live: RawRows = ($rows | where {|r| not (skip-row? $r.raw)})
    let acc: ParseAcc = ($live | reduce --fold {tasks: [], issues: []} {|r, a| parse-step $r $a})
    {tasks: $acc.tasks, issues: $acc.issues}
}

# ── matching names to API items ────────────────────────────────────────────

export type LabeledItem = record<id: Text, name: Text, label: Text>
export type LabeledItems = list<LabeledItem>
export type MaybeItem = oneof<LabeledItem, nothing>

# Match a user-typed name against name or label, case-insensitive; exact first,
# then prefix; none → null.
export def find-item [wanted: Text, items: LabeledItems]: nothing -> MaybeItem {
    let w: Text = ($wanted | str trim | str lowercase)
    if ($w | is-empty) { return null }
    let exact: LabeledItems = ($items | where {|i| (($i.name | str lowercase) == $w) or (($i.label | str lowercase) == $w)})
    if not ($exact | is-empty) { return ($exact | first) }
    let prefixed: LabeledItems = ($items | where {|i| (($i.name | str lowercase) | str starts-with $w) or (($i.label | str lowercase) | str starts-with $w)})
    if not ($prefixed | is-empty) { return ($prefixed | first) }
    null
}

# Match a name exactly, case-insensitive; no prefix fallback; none → null.
# Used before creating a board, so a new name never collides with an old one.
export def find-exact [wanted: Text, items: LabeledItems]: nothing -> MaybeItem {
    let w: Text = ($wanted | str trim | str lowercase)
    if ($w | is-empty) { return null }
    let exact: LabeledItems = ($items | where {|i| ($i.name | str lowercase) == $w})
    if ($exact | is-empty) { return null }
    $exact | first
}

# ── workspace discovery ────────────────────────────────────────────────────

export type WorkspaceInfo = record<id: Text, name: Text, displayName: Text>
export type WorkspaceInfos = list<WorkspaceInfo>

# Workspaces where the user is an org member plus workspaces discovered through
# boards they belong to as a board guest (a board in someone else's workspace
# is not in /members/me/organizations). Org memberships win and keep their
# order; duplicate workspace ids collapse to the first occurrence.
export def merge-workspaces [member_ws: WorkspaceInfos, board_ws: WorkspaceInfos]: nothing -> WorkspaceInfos {
    $member_ws | append $board_ws | uniq-by id
}

# ── board template ─────────────────────────────────────────────────────────

# The columns every new board starts with, in order. create-board seeds them.
export const BOARD_TEMPLATE_LISTS: list<Text> = [
    "Por Hacer"
    "En Progreso"
    "Hecho"
    "Bloqueado"
    "Cancelado"
    "Para Otro Tablero"
]

# ── guest invites ──────────────────────────────────────────────────────────

export type EmailList = list<Text>
export type GuestIssues = list<Text>
export type GuestEmailParse = record<emails: EmailList, issues: GuestIssues>
export type GuestInviteBody = record<fullName: Text>

# Parse a comma- or whitespace-separated guest string into unique lowercase
# emails plus an issue per malformed token. Empty input → no guests, no issues.
export def parse-guest-emails [raw: Text]: nothing -> GuestEmailParse {
    let tokens: EmailList = ($raw | str replace -a ',' ' ' | split row -r '\s+' | each {|t| $t | str trim} | where {|t| not ($t | is-empty)})
    let valid: EmailList = ($tokens | where {|t| $t =~ '^[^@\s,]+@[^@\s,]+\.[^@\s,]+$'} | each {|t| $t | str lowercase} | uniq)
    let invalid: EmailList = ($tokens | where {|t| not ($t =~ '^[^@\s,]+@[^@\s,]+\.[^@\s,]+$')})
    {emails: $valid, issues: ($invalid | each {|t| $"invalid email '($t)'"})}
}

# Body for PUT /boards/{id}/members: fullName is only used by Trello when the
# email has no Trello account yet, so derive it from the local part.
export def guest-invite-body [email: Text]: nothing -> GuestInviteBody {
    let local: Text = ($email | split row '@' | first | str replace -a '.' ' ' | str replace -a '_' ' ')
    {fullName: $local}
}

# ── status → list resolution and the card plan ─────────────────────────────

export type ListRef = record<id: Text, name: Text>
export type ListRefs = list<ListRef>
export type MaybeListRef = oneof<ListRef, nothing>

# The list a status names: none → the first list; a name (or a prefix of it,
# case-insensitive) → that list; unknown → null.
export def resolve-list [status: MaybeText, lists: ListRefs]: nothing -> MaybeListRef {
    if ($lists | is-empty) { return null }
    if ($status == null) { return ($lists | first) }
    let w: Text = ($status | str trim | str lowercase)
    let exact: ListRefs = ($lists | where {|l| ($l.name | str lowercase) == $w})
    if not ($exact | is-empty) { return ($exact | first) }
    let prefixed: ListRefs = ($lists | where {|l| ($l.name | str lowercase) | str starts-with $w})
    if not ($prefixed | is-empty) { return ($prefixed | first) }
    null
}

export type ExistingCard = record<list_id: Text, name: Text>
export type ExistingCards = list<ExistingCard>

export type PlannedCard = record<line: LineNo, name: Text, list_id: Text, list_name: Text, action: Text, items: ChecklistItems, labels: Labels>
export type PlannedCards = list<PlannedCard>
export type PlanIssue = record<line: LineNo, text: Text, problem: Text>
export type PlanIssues = list<PlanIssue>
export type PlanOutcome = record<card: oneof<PlannedCard, nothing>, issue: oneof<PlanIssue, nothing>>
export type PlanOutcomes = list<PlanOutcome>
export type Plan = record<cards: PlannedCards, issues: PlanIssues>

def plan-one [t: Task, lists: ListRefs, lists_text: Text, existing: ExistingCards]: nothing -> PlanOutcome {
    let target: MaybeListRef = (resolve-list $t.status $lists)
    if ($target == null) {
        let st: Text = ($t.status | default '')
        return {card: null, issue: {line: $t.line, text: $t.text, problem: $"unknown status '($st)' — the lists are: ($lists_text)"}}
    }
    let list: ListRef = $target
    let present: ExistingCards = ($existing | where {|c| ($c.list_id == $list.id) and ($c.name == $t.text)})
    let action: Text = (if ($present | is-empty) { 'create' } else { 'exists' })
    {card: {line: $t.line, name: $t.text, list_id: $list.id, list_name: $list.name, action: $action, items: $t.items, labels: $t.labels}, issue: null}
}

export type PlanAcc = record<outcomes: PlanOutcomes, seen: ExistingCards>

# One task against the facts so far: a planned `create` joins the seen set, so
# a later duplicate line in the same file resolves to `exists`.
def plan-step [t: Task, acc: PlanAcc, lists: ListRefs, lists_text: Text]: nothing -> PlanAcc {
    let out: PlanOutcome = (plan-one $t $lists $lists_text $acc.seen)
    let fresh: Flag = (if $out.card == null { false } else { $out.card.action == 'create' })
    let added: ExistingCards = (if $fresh { [{list_id: ($out.card | get list_id), name: ($out.card | get name)}] } else { [] })
    {outcomes: ($acc.outcomes | append [$out]), seen: ($acc.seen | append $added)}
}

# Pair every task with its target list; a card already in that list with the
# same name is `exists`, the rest are `create`. A repeated line is one card:
# the second mention is `exists`. Unknown statuses are issues.
export def plan-cards [tasks: Tasks, lists: ListRefs, existing: ExistingCards]: nothing -> Plan {
    let lists_text: Text = ($lists | get name | str join ', ')
    let acc: PlanAcc = ($tasks | reduce --fold {outcomes: [], seen: $existing} {|t, a| plan-step $t $a $lists $lists_text})
    {
        cards: ($acc.outcomes | where {|o| $o.card != null} | get card)
        issues: ($acc.outcomes | where {|o| $o.issue != null} | get issue)
    }
}

# All distinct label specs across planned cards (by case-insensitive name), so
# each board label is looked up or created at most once per run.
export def collect-labels [cards: PlannedCards]: nothing -> Labels {
    let all: Labels = ($cards | get labels | flatten)
    $all | reduce --fold [] {|l, a| push-unique-label $l $a }
}

export type IdList = list<Text>
export type IdLists = list<IdList>

# The board label IDs for a card's requested labels (by exact case-insensitive
# name in the board's label table).
export def label-ids [labels: Labels, items: LabeledItems]: nothing -> IdList {
    ($labels | each {|l| find-exact $l.name $items } | where {|x| $x != null} | get id)
}

# Given the labels already on a card (`have`), the label IDs still to add for
# the requested specs. Pure, so idempotent labeling needs no network in tests.
export def pending-label-ids [labels: Labels, items: LabeledItems, have: IdList]: nothing -> IdList {
    label-ids $labels $items | where {|id| not ($id in $have) } | uniq
}

# ── administrators and promoted tasks from other boards ────────────────────

# Guests that are not also administrators: an admin email never receives a
# normal invite before the admin role is applied.
export def guests-without-admins [guests: EmailList, admins: EmailList]: nothing -> EmailList {
    $guests | where {|g| not ($g in $admins)}
}

# Parse a comma-separated board-name list (--promote-from) into trimmed,
# non-empty, unique names (board names keep their spaces).
export type BoardNames = list<Text>
export def parse-board-names [raw: Text]: nothing -> BoardNames {
    $raw | split row ',' | each {|n| $n | str trim} | where {|n| not ($n | is-empty)} | uniq
}

export type Membership = record<id: Text, idMember: Text, memberType: Text>
export type Memberships = list<Membership>
export type MaybeMembership = oneof<Membership, nothing>
export type MemberRef = record<id: Text>
export type MemberRefs = list<MemberRef>

# The membership row of one member on a board, or null when absent.
export def membership-of [member_id: Text, rows: Memberships]: nothing -> MaybeMembership {
    let hits: Memberships = ($rows | where idMember == $member_id)
    if ($hits | is-empty) { null } else { $hits | first }
}

# What an administrator email needs on the board: 'already' when the member is
# an admin, 'promote' when the member exists in another role, 'invite' when
# the email is not on the board (or no member id was resolved).
export def admin-action [rows: Memberships, member_id: MaybeText]: nothing -> Text {
    if $member_id == null { return 'invite' }
    let m: MaybeMembership = (membership-of $member_id $rows)
    if $m == null { return 'invite' }
    if (($m | get memberType) == 'admin') { return 'already' }
    'promote'
}

# The first member id from a /search/members result, or null.
export def first-member-id [rows: MemberRefs]: nothing -> MaybeText {
    if ($rows | is-empty) { return null }
    $rows | first | get id
}

export type PromoCard = record<id: Text, name: Text, list: Text>
export type PromoCards = list<PromoCard>
export type PromoSource = record<board: Text, cards: PromoCards>
export type PromoSources = list<PromoSource>
export type PromoRow = record<source: Text, source_list: Text, id: Text, name: Text, list_id: Text, list_name: Text, action: Text>
export type PromoRows = list<PromoRow>
export type PromoAcc = record<rows: PromoRows, seen: ExistingCards>

# Plan promoting cards from other boards into the target board: each source
# list maps to the target list with the same name (case-insensitive prefix)
# or to the target's first list when it matches none. A card already in the
# target list with the same name is `exists`; a created card joins the seen
# set so duplicates later (also across sources) become `exists` too.
export def plan-promotions [sources: PromoSources, lists: ListRefs, existing: ExistingCards]: nothing -> PromoRows {
    let out: PromoAcc = ($sources | reduce --fold {rows: [], seen: $existing} {|src, acc|
        $src.cards | reduce --fold $acc {|card, a|
            let hit: MaybeListRef = (resolve-list $card.list $lists)
            let target: ListRef = ($hit | default ($lists | first))
            let present: ExistingCards = ($a.seen | where {|c| ($c.list_id == $target.id) and ($c.name == $card.name)})
            let action: Text = (if ($present | is-empty) { 'create' } else { 'exists' })
            let added: ExistingCards = (if $action == 'create' { [{list_id: $target.id, name: $card.name}] } else { [] })
            let row: PromoRow = {
                source: $src.board
                source_list: $card.list
                id: $card.id
                name: $card.name
                list_id: $target.id
                list_name: $target.name
                action: $action
            }
            {rows: ($a.rows | append [$row]), seen: ($a.seen | append $added)}
        }
    })
    $out.rows
}
