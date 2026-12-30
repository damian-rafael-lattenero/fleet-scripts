# fleet-prompts.nu — the prompt battery: real phrases against the live hub
# catalogue. Every row is a prompt the owner could type, the verb it must
# rank first, and whether the prompt-time hint must fire. This is the
# regression table that pins plural folds and quantifier noise.
# kind: unit
use std/assert
use ../../lib/fleet.nu [match-catalog, hint-block, CatalogRows, MatchRows]
use ../../lib/catalog.nu [catalog-all]

type PromptText = string
type VerbName = string
type HintFlag = bool
type HintText = string
type PromptRow = record<prompt: PromptText, top: VerbName, hint: HintFlag>
type PromptRows = list<PromptRow>

let catalog: CatalogRows = (catalog-all)

let rows: PromptRows = [
    {prompt: 'Deploy whatsdigest bot', top: 'deploy-bot', hint: true}
    {prompt: 'Run a health check', top: 'healthcheck', hint: true}
    {prompt: 'Clean all the worktrees in my mac', top: 'worktree-sweep', hint: true}
    {prompt: 'Stop all de current deploys', top: 'deploy-stop', hint: true}
    {prompt: 'Clean the RAM now', top: 'ram-clean', hint: true}
    {prompt: 'Check the session', top: 'session-find', hint: true}
    {prompt: 'List the trello boards', top: 'repair-trello-boards', hint: true}
    {prompt: 'Worktree for this change', top: 'worktree-sweep', hint: true}
    {prompt: 'Check fleet health', top: 'healthcheck', hint: true}
    {prompt: 'Search sessions', top: 'session-find', hint: true}
    {prompt: 'Scan secrets', top: 'secret-scan', hint: true}
    {prompt: 'Open a Ghostty tab', top: 'tab', hint: true}
    {prompt: 'Triage fleet errors', top: 'fleet-errors', hint: true}
    {prompt: 'Run the day brief', top: 'day', hint: true}
    {prompt: 'run tests', top: '-', hint: false}
    {prompt: 'Did it work?', top: '-', hint: false}
    {prompt: 'zzzz nothing', top: '-', hint: false}
]

for row in $rows {
    let matches: MatchRows = (match-catalog $catalog $row.prompt)
    let hint: HintText = (hint-block $matches 3)
    let fired: HintFlag = ($hint | is-not-empty)
    assert equal $fired $row.hint $"hint firing for '($row.prompt)'"
    if $row.top != '-' {
        assert equal ($matches | first | get name) $row.top $"top verb for '($row.prompt)'"
        assert ($hint | str contains ('• ' + $row.top + ' —')) $"the hint names ($row.top) for '($row.prompt)'"
    }
}

# every verb name ranks itself first and rides its own hint; `find` is the one
# stopword-shaped verb (the lookup tool never needs to hint itself).
for row in ($catalog | where {|r| $r.name != 'find'}) {
    let matches: MatchRows = (match-catalog $catalog $row.name)
    let hint: HintText = (hint-block $matches 3)
    assert equal (($matches | first) | get name) $row.name $"self-name prompt ranks ($row.name) first"
    assert ($hint | str contains ('• ' + $row.name + ' —')) $"self-name prompt hints ($row.name)"
}

print 'lib/fleet-prompts ok — real prompt phrases rank and hint as the table says'
