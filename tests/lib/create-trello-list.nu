# tests/lib/create-trello-list.nu — unit proofs of the pure create-trello-list core.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/create-trello-list.nu *

export type Text = string
export type ChecklistRow = record<line: int, text: Text>
export type ChecklistRows = list<ChecklistRow>
export type TaskRow = record<line: int, text: Text, status: oneof<Text, nothing>, items: ChecklistRows>
export type TaskRows = list<TaskRow>
export type IssueRow = record<line: int, raw: Text, problem: Text>
export type IssueRows = list<IssueRow>
export type ParseResult = record<tasks: TaskRows, issues: IssueRows>
export type ListRow = record<id: Text, name: Text>
export type ListRows = list<ListRow>
export type ExistingRow = record<list_id: Text, name: Text>
export type ExistingRows = list<ExistingRow>
export type PlanRow = record<line: int, name: Text, list_id: Text, list_name: Text, action: Text, items: ChecklistRows>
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
    {line: 1, text: "Comprar pan", status: null, items: []}
    {line: 2, text: "Lavar ropa", status: "haciendo", items: $cells}
    {line: 3, text: "Terminar", status: "Hecho", items: []}
    {line: 4, text: "Raro", status: "nope", items: []}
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
let twice: TaskRows = [{line: 1, text: "Comprar pan", status: null, items: []} {line: 2, text: "Comprar pan", status: null, items: []}]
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

print "lib/create-trello-list ok"
