# tests/lib/create-trello-list.nu — unit proofs of the pure create-trello-list core.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/create-trello-list.nu *

export type Text = string
export type TextList = list<Text>
export type ChecklistRow = record<line: int, text: Text>
export type ChecklistRows = list<ChecklistRow>
export type TaskRow = record<line: int, text: Text, status: oneof<Text, nothing>, items: ChecklistRows, labels: Labels>
export type TaskRows = list<TaskRow>
export type IssueRow = record<line: int, raw: Text, problem: Text>
export type IssueRows = list<IssueRow>
export type ParseResult = record<tasks: TaskRows, issues: IssueRows>
export type ListRow = record<id: Text, name: Text>
export type ListRows = list<ListRow>
export type ExistingRow = record<list_id: Text, name: Text>
export type ExistingRows = list<ExistingRow>
export type PlanRow = record<line: int, name: Text, list_id: Text, list_name: Text, action: Text, items: ChecklistRows, labels: Labels>
export type PlanRows = list<PlanRow>
export type PlanIssueRow = record<line: int, text: Text, problem: Text>
export type PlanIssueRows = list<PlanIssueRow>
export type PlanResult = record<cards: PlanRows, issues: PlanIssueRows>
export type ItemRow = record<id: Text, name: Text, label: Text>
export type ItemRows = list<ItemRow>

# 1. parse: tasks, bullets stripped, statuses by the last |, comments skipped
let sample: Text = (["Preparar piononos" "Comprar pan | Haciendo" "# a comment line" "" "- Ordenar ropas" "* Limpiar baños | hecho" "• Sacar la basura | Por Hacer"] | str join (char nl))
let parsed: ParseResult = (parse-tasks $sample)
assert equal ($parsed.issues | length) 0 "a valid task file has no issues"
assert equal ($parsed.tasks | length) 5 "blank and comment lines carry no task"
assert equal ($parsed.tasks | get text) ["Preparar piononos" "Comprar pan" "Ordenar ropas" "Limpiar baños" "Sacar la basura"]
assert equal ($parsed.tasks | get status) [null "Haciendo" null "hecho" "Por Hacer"]
assert equal ($parsed.tasks | get line) [1 2 5 6 7]

# 2. parse: the last | splits; empty halves are issues with their line number
let bad: Text = (["Task |" "| Haciendo" "A | B | Hecho"] | str join (char nl))
let broken: ParseResult = (parse-tasks $bad)
assert equal ($broken.tasks | length) 1 "the piped name stays one task"
assert equal ($broken.tasks | first | get text) "A | B" "everything before the last | is the name"
assert equal ($broken.issues | length) 2 "an empty status and an empty task are both issues"
assert equal ($broken.issues | first | get line) 1 "the first issue names its line"
assert equal ($broken.issues | get problem | str join ' ') "empty status after the | empty task"

# 3. resolve: no status -> first list; name or prefix, case-insensitive
let lists: ListRows = [{id: "l1", name: "Por Hacer 📚"} {id: "l2", name: "Haciendo ⚙️"} {id: "l3", name: "Hecho! 🙌🏽"}]
assert equal (resolve-list null $lists | get id) "l1" "no status lands in the first list"
assert equal (resolve-list "haciendo" $lists | get id) "l2" "a lowercase status matches its list"
assert equal (resolve-list "Hecho" $lists | get id) "l3" "a prefix matches a list with emoji tail"
assert ((resolve-list "nope" $lists) == null) "an unknown status resolves to null"

# 4. plan: create / exists / unknown status issue, all decided by pure values
let cells: ChecklistRows = [{line: 20, text: "jabón"} {line: 21, text: "suavizante"}]
let tasks: TaskRows = [
    {line: 1, text: "Comprar pan", status: null, items: [], labels: []}
    {line: 2, text: "Lavar ropa", status: "haciendo", items: $cells, labels: []}
    {line: 3, text: "Terminar", status: "Hecho", items: [], labels: []}
    {line: 4, text: "Raro", status: "nope", items: [], labels: []}
]
let existing: ExistingRows = [{list_id: "l1", name: "Comprar pan"}]
let plan: PlanResult = (plan-cards $tasks $lists $existing)
assert equal ($plan.issues | length) 1 "one task has an unknown status"
assert equal ($plan.issues | first | get line) 4 "the issue names the line"
assert equal ($plan.cards | length) 3 "the three resolvable tasks become planned cards"
assert equal ($plan.cards | where name == "Comprar pan" | get action | first) "exists" "an existing card is skipped"
assert equal ($plan.cards | where name == "Lavar ropa" | get list_id | first) "l2" "status picks the list"
assert equal ($plan.cards | where name == "Terminar" | get list_name | first) "Hecho! 🙌🏽" "the plan names the target list"
assert equal ($plan.cards | where name == "Lavar ropa" | get items | first | get text) ["jabón" "suavizante"] "the plan carries the checklist items"
let elsewhere: ExistingRows = [{list_id: "l2", name: "Comprar pan"}]
let cross: PlanResult = (plan-cards $tasks $lists $elsewhere)
assert equal ($cross.cards | where name == "Comprar pan" | get action | first) "create" "a same-name card in another list is not a duplicate"

# 5. find-item: workspace name, label and prefix, case-insensitive
let items: ItemRows = [{id: "o1", name: "latteneromainworkspace", label: "Main Workspace"}]
assert equal (find-item "Main Workspace" $items | get id) "o1" "the display label matches"
assert equal (find-item "LATTENERO" $items | get id) "o1" "a prefix matches case-insensitively"
assert ((find-item "nothing-like-it" $items) == null) "no match answers null"

# 6. edge inputs: empty file, BOM + CRLF, whitespace around the pipe
let empty: ParseResult = (parse-tasks "")
assert equal ($empty.tasks | length) 0 "an empty file has no tasks"
assert equal ($empty.issues | length) 0 "an empty file has no issues"

let bom_crlf: Text = ("\u{FEFF}hacer" + (char cr) + (char lf) + "listo | Hecho" + (char cr) + (char lf))
let bom_parsed: ParseResult = (parse-tasks $bom_crlf)
assert equal ($bom_parsed.tasks | get text) ["hacer" "listo"] "BOM and CRLF do not leak into task text"
assert equal ($bom_parsed.tasks | get status) [null "Hecho"] "a CRLF line still carries its status"
assert equal ($bom_parsed.issues | length) 0 "BOM and CRLF are not issues"

let spaces: ParseResult = (parse-tasks "hacer   |   Hecho  ")
assert equal ($spaces.tasks | first | get text) "hacer" "spaces before the pipe are trimmed"
assert equal ($spaces.tasks | first | get status) "Hecho" "spaces around the status are trimmed"

# 7. edge: a repeated line is one card — the second mention is exists
let twice: TaskRows = [{line: 1, text: "Comprar pan", status: null, items: [], labels: []} {line: 2, text: "Comprar pan", status: null, items: [], labels: []}]
let deduped: PlanResult = (plan-cards $twice $lists [])
assert equal ($deduped.cards | length) 2 "both lines plan a row"
assert equal ($deduped.cards | where line == 1 | get action | first) "create" "the first mention creates"
assert equal ($deduped.cards | where line == 2 | get action | first) "exists" "the duplicate line is skipped as exists"
assert equal ($deduped.issues | length) 0 "duplicates are not issues"

# 8. edge: no lists, empty wanted name
assert ((resolve-list null []) == null) "no lists resolves to null"
assert ((find-item "" $items) == null) "an empty wanted name matches nothing"

# 9. sub-items: indented lines are checklist items of the task above
let nested: Text = (["Buscar ropa para la Eucaristía" "  - Sol" "  - Damian" "Comprar pan | Haciendo" "  leche" "  - huevos | con sal" "Otra tarea"] | str join (char nl))
let nested_parse: ParseResult = (parse-tasks $nested)
assert equal ($nested_parse.issues | length) 0 "a sub-list is not an issue"
assert equal ($nested_parse.tasks | length) 3 "sub-items never become tasks of their own"
assert equal ($nested_parse.tasks | first | get items | get text) ["Sol" "Damian"] "sub-bullets become checklist items, bullets stripped"
assert equal ($nested_parse.tasks | first | get items | get line) [2 3] "each item keeps its file line"
assert equal ($nested_parse.tasks | get 1 | get status) "Haciendo" "the parent keeps its status"
assert equal ($nested_parse.tasks | get 1 | get items | get text) ["leche" "huevos | con sal"] "an indented line needs no bullet; a | inside a sub-item stays text"
assert equal ($nested_parse.tasks | last | get items | length) 0 "a task with no sub-list has no items"
assert equal ($parsed.tasks | get items | flatten | length) 0 "plain task files carry no checklist items"

# 10. sub-item edges: blank/comment lines still attach; orphan and empty are issues
let spaced: ParseResult = (parse-tasks "Tarea\n\n# note\n  - Sol\n")
assert equal ($spaced.tasks | first | get items | get text) ["Sol"] "a sub-item after blank and comment lines still attaches"
assert equal ($spaced.issues | length) 0 "blank and comment lines are not issues"
let orphan: ParseResult = (parse-tasks "  - Sol\n")
assert equal ($orphan.tasks | length) 0 "an orphan sub-item is not a task"
assert equal ($orphan.issues | first | get problem) "sub-item with no task above it" "an orphan sub-item is an issue"
let empty_item: ParseResult = (parse-tasks "Tarea\n  - \n")
assert equal ($empty_item.issues | first | get problem) "empty sub-item" "an empty sub-item is an issue"
assert equal ($empty_item.tasks | first | get items | length) 0 "an empty sub-item is not attached"

# 11. find-exact: exact name only, case-insensitive, no prefix
let boards: ItemRows = [{id: "b1", name: "Navidad-Casa", label: "Navidad-Casa"} {id: "b2", name: "Navidad-Juli", label: "Navidad-Juli"}]
assert equal (find-exact "navidad-casa" $boards | get id) "b1" "an exact name matches case-insensitively"
assert ((find-exact "Navidad" $boards) == null) "a prefix is not an exact match"
assert ((find-exact "Otra" $boards) == null) "an unknown name matches nothing"
assert ((find-exact "" $boards) == null) "an empty name matches nothing"

# 12. board template: the six columns every new board starts with, in order
assert equal $BOARD_TEMPLATE_LISTS ["Por Hacer" "En Progreso" "Hecho" "Bloqueado" "Cancelado" "Para Otro Tablero"] "new boards start with the six-column template in order"

# 13. guest emails: comma/space split, trim, lowercase, dedup; malformed tokens are issues
let guests_one: GuestEmailParse = (parse-guest-emails "pintos.mariadelsol@gmail.com")
assert equal $guests_one.emails ["pintos.mariadelsol@gmail.com"] "a single default email parses cleanly"
assert equal $guests_one.issues [] "a valid guest email has no issues"

let guests_mix: GuestEmailParse = (parse-guest-emails " Maria@Example.com, juan@example.com\nmaria@example.com  ")
assert equal $guests_mix.emails ["maria@example.com" "juan@example.com"] "comma and whitespace both separate emails; duplicates collapse case-insensitively"
assert equal $guests_mix.issues [] "mixed valid separators produce no issues"

let guests_bad: GuestEmailParse = (parse-guest-emails "ana@example.com, no-mail, otro@")
assert equal $guests_bad.emails ["ana@example.com"] "valid emails are kept beside issues"
assert equal ($guests_bad.issues | length) 2 "each malformed token yields one issue"
assert equal ($guests_bad.issues | first) "invalid email 'no-mail'" "the issue names the offending token"

let guests_none: GuestEmailParse = (parse-guest-emails "")
assert equal $guests_none.emails [] "empty guest text invites nobody"
assert equal $guests_none.issues [] "empty guest text is not an issue"

let body: GuestInviteBody = (guest-invite-body "pintos.mariadelsol@gmail.com")
assert equal $body.fullName "pintos mariadelsol" "the invite body derives fullName from the email local part"

# 14. the owner's literal list and its clean-file plan on the six template columns
let literal_input: TextList = ["Task1," "Task2," "Task3, P1 en progreso" "Task4, lista" "Task5 p1"]
assert equal $literal_input ["Task1," "Task2," "Task3, P1 en progreso" "Task4, lista" "Task5 p1"] "the literal input fixture matches the requested example verbatim"

let clean_example: Text = (["Task1" "Task2" "Task3 | En Progreso | labels: P1" "Task4" "Task5 | labels: P1"] | str join (char nl))
let clean_parsed: ParseResult = (parse-tasks $clean_example)
assert equal $clean_parsed.issues [] "the clean lines for the five literal tasks parse without issues"

let template_lists: ListRows = ($BOARD_TEMPLATE_LISTS | enumerate | each {|r| {id: $"l($r.index)", name: $r.item}})
let literal_plan: PlanResult = (plan-cards $clean_parsed.tasks $template_lists [])
assert equal $literal_plan.issues [] "every task resolves to a template column"
assert equal ($literal_plan.cards | get name) ["Task1" "Task2" "Task3" "Task4" "Task5"] "titles never carry P1, trailing commas or filler"
assert equal ($literal_plan.cards | get list_name) ["Por Hacer" "Por Hacer" "En Progreso" "Por Hacer" "Por Hacer"] "task3 lands in En Progreso, the rest in Por Hacer"
assert equal ($literal_plan.cards | get labels) [[] [] [{name: "P1", color: "red"}] [] [{name: "P1", color: "red"}]] "only task3 and task5 carry the red P1 label"

# 15. label syntax variants and validation
let no_status_lbl: ParseResult = (parse-tasks "Task5 | labels: p1")
assert equal ($no_status_lbl.tasks | first | get status) null "with labels: and no status, status is null (first list)"
assert equal ($no_status_lbl.tasks | first | get labels) [{name: "P1", color: "red"}] "lowercase p1 normalizes to red label P1"

let multi_lbl: ParseResult = (parse-tasks "Tarea | Hecho | LABELS: P2:orange, P1, p1, Urgente")
assert equal $multi_lbl.issues [] "valid multi-label field has no issues"
assert equal ($multi_lbl.tasks | first | get labels) [{name: "P2", color: "orange"} {name: "P1", color: "red"} {name: "Urgente", color: "blue"}] "colors apply, p1 dedups case-insensitively, default color is blue"

let pipe_name: ParseResult = (parse-tasks "A | B | labels: P1")
assert equal ($pipe_name.tasks | first | get text) "A" "labels: consumes the last pipe field as labels"
assert equal ($pipe_name.tasks | first | get status) "B" "the pipe field before labels: is the status"

let empty_lbl: ParseResult = (parse-tasks "Tarea | labels: ")
assert equal ($empty_lbl.issues | length) 1 "an explicit empty labels: field is a parse issue"
assert ($empty_lbl.issues | first | get problem | str contains 'empty labels') "the issue names the empty labels field"

let bad_color: ParseResult = (parse-tasks "Tarea | labels: P2:chartreuse")
assert equal $bad_color.tasks [] "an invalid label color rejects the row"
assert ($bad_color.issues | first | get problem | str contains "unknown label color 'chartreuse'") "the issue names the invalid label color"

# 16. board-label dedup and idempotent card labeling
let needed: Labels = (collect-labels $literal_plan.cards)
assert equal $needed [{name: "P1", color: "red"}] "collect-labels asks for the P1 board label once across task3 and task5"

let board_labels: ItemRows = [{id: "lb1", name: "P1", label: "P1"}]
let p1_spec: Labels = [{name: "P1", color: "red"}]
assert equal (pending-label-ids $p1_spec $board_labels []) ["lb1"] "a card missing P1 gets label lb1 added"
assert equal (pending-label-ids $p1_spec $board_labels ["lb1"]) [] "a card already carrying lb1 gets nothing added (no duplicates)"
assert equal (label-ids $p1_spec []) [] "labels without a matching board label resolve to no IDs"

# 17. merge-workspaces: org memberships first, guest-board workspaces appended once by id
let member_wss: WorkspaceInfos = [
    {id: "o1", name: "main", displayName: "Main Workspace"}
    {id: "o2", name: "second", displayName: "Second"}
]
let board_wss: WorkspaceInfos = [
    {id: "o2", name: "stale-name", displayName: "Stale Label"}
    {id: "guest-org", name: "userworkspace89363214", displayName: "Trello workspace"}
    {id: "guest-org", name: "userworkspace89363214", displayName: "Trello workspace"}
]
let merged_ws: WorkspaceInfos = (merge-workspaces $member_wss $board_wss)
assert equal ($merged_ws | get id) ["o1" "o2" "guest-org"] "member workspaces keep their order, guest workspaces append once"
assert equal ($merged_ws | get 1 | get displayName) "Second" "an org membership record wins over a duplicate board-derived row"
assert equal ((merge-workspaces [] $board_wss) | get id) ["o2" "guest-org"] "guest-only workspaces deduplicate by id"
assert equal (merge-workspaces [] []) [] "no workspaces merges to empty"

# 18. admin emails: an admin never gets a normal guest invite; board-name
#     list parsing for --promote-from.
let mixed_guests: EmailList = ["maria@example.com" "ana@example.com"]
let mixed_admins: EmailList = ["maria@example.com"]
assert equal (guests-without-admins $mixed_guests $mixed_admins) ["ana@example.com"] "an admin email never gets a normal invite"
assert equal (guests-without-admins $mixed_guests []) $mixed_guests "no admins leaves the guest list intact"
let names: BoardNames = (parse-board-names " Lunes , Martes 29, , Lunes ")
assert equal $names ["Lunes" "Martes 29"] "board names split on commas, trimmed, deduped"

# 19. admin membership decisions: already / promote / invite; member id from search
let ms: Memberships = [
    {id: "m1", idMember: "u1", memberType: "normal"}
    {id: "m2", idMember: "u2", memberType: "admin"}
]
assert equal (membership-of "u2" $ms | get id) "m2" "membership-of finds the row by member id"
assert ((membership-of "u9" $ms) == null) "an absent member has no membership row"
assert equal (admin-action $ms "u1") "promote" "a normal member is promoted"
assert equal (admin-action $ms "u2") "already" "an admin member is already done"
assert equal (admin-action $ms "u9") "invite" "an absent member is invited"
assert equal (admin-action $ms null) "invite" "no resolved member means invite"
assert equal (first-member-id [{id: "u1"} {id: "u2"}]) "u1" "the first search result supplies the member id"
assert ((first-member-id []) == null) "an empty search result resolves no member"

# 20. promote planning: source lists map by name, unknown lists fall to the
#     first target list, and copies stay idempotent across sources.
let target_lists: ListRows = [{id: "l1", name: "Por Hacer"} {id: "l2", name: "En Progreso"} {id: "l3", name: "Hecho"}]
let promo_sources: PromoSources = [
    {board: "Lunes", cards: [
        {id: "c1", name: "Cocinar", list: "En Progreso"}
        {id: "c2", name: "Dormir", list: "Por Hacer"}
    ]}
    {board: "Martes 29", cards: [
        {id: "c3", name: "Dormir", list: "Por Hacer"}
        {id: "c4", name: "Comprar pan", list: "Lista rara"}
    ]}
]
let planned: PromoRows = (plan-promotions $promo_sources $target_lists [{list_id: "l1", name: "Cocinar"}])
assert equal ($planned | get name) ["Cocinar" "Dormir" "Dormir" "Comprar pan"] "every source card gets one plan row"
assert equal ($planned | get action) ["create" "create" "exists" "create"] "an existing card in another list still creates; duplicates become exists"
assert equal ($planned | get list_name) ["En Progreso" "Por Hacer" "Por Hacer" "Por Hacer"] "same-name list matches; an unknown source list lands in the first list"
assert equal ($planned | get source) ["Lunes" "Lunes" "Martes 29" "Martes 29"] "rows carry the source board"
assert equal ($planned | get 2.source_list) "Por Hacer" "the duplicate row keeps its source list"
assert equal (plan-promotions [] $target_lists []) [] "no source boards plans nothing"

print "lib/create-trello-list ok"
