# lib/index-brain.nu — the pure core of index-brain.nu: the first-match
# classifier, the launchctl/psql parses, the four layer verdicts (containers,
# pgvector, ollama, serve) and the docs delta. The script keeps every probe's
# external call, the ladder data and the repairs.
#
# aliases: strict

export type OkFlag = bool
export type DetailText = string
export type VersionText = string
export type ModelName = string
export type ModelNames = list<ModelName>
export type ContainerName = string
export type AgentLabel = string
export type AgentLabels = list<AgentLabel>
export type StdoutText = string
export type LineText = string
export type PartText = string
export type Parts = list<PartText>
export type PendingName = string
export type PendingList = list<PendingName>
export type Docs = int
export type FreshestText = string
export type DeltaText = string
export type ExitCode = int
export type StderrText = string
export type WhenThunk = closure
export type RenderThunk = closure
export type RepairThunk = closure

export type LayerProbe = record<ok: OkFlag, detail: DetailText>
export type DocStats = record<docs: Docs, freshest: FreshestText>
export type MaybeDocStats = oneof<DocStats, nothing>
# A classifier row: the predicate picks the branch, only the winner renders
# (the anti-patterns law — chains die, precedence lives in row order).
export type RenderRule = record<when: WhenThunk, render: RenderThunk>
export type RenderRules = list<RenderRule>

# The `launchctl list` capture's one row per label.
export type LaunchRow = record<pid: LineText, exit: LineText, label: LineText>
export type LaunchRows = list<LaunchRow>

# What one repair answered, shaped for the ladder.
export type RepairOutcome = record<exit_code: ExitCode, stderr: StderrText>

# boundary: external probe payloads (docker/psql/HTTP JSON) are untrusted; each field is read once below.
export type Payload = any

# The first matching row renders; the catch-all row is last (row order = precedence).
export def classify [rules: RenderRules]: nothing -> DetailText {
    let hit: RenderRule = ($rules | where {|r| do $r.when } | first)
    (do $hit.render)
}

# The boot chain's missing labels from a `launchctl list` capture: a label
# absent from the table is missing (unparseable rows count as absent).
export def missing-from [text: StdoutText, agents: AgentLabels]: nothing -> AgentLabels {
    let rows: LaunchRows = ($text | lines | where {|r| $r =~ 'com\.zcode' } | parse "{pid}\t{exit}\t{label}")
    $agents | where {|n| ($rows | where label == $n | length) == 0 }
}

# The containers layer: pg must run and every agent-brain container must be
# healthy; non-agent containers are ignored. The health marker is matched as
# "(healthy)" EXACTLY: the plain word also matches inside "(unhealthy)" —
# the substring made a sick container pass as healthy until the test pinned
# it (2026-11-24).
export def containers-verdict [rows: Payload, pg_container: ContainerName]: nothing -> LayerProbe {
    let running: Payload = ($rows | where name =~ '^agent-brain')
    let has_pg: OkFlag = (($running | where name == $pg_container | length) > 0)
    let unhealthy: Payload = ($running | where {|r| $r.status !~ '\(healthy\)' })
    let rules: RenderRules = [
        {when: {|| not $has_pg}, render: {|| $"($pg_container) not running"}}
        {when: {|| not ($unhealthy | is-empty)}, render: {|| $"unhealthy: ($unhealthy | get name | str join ', ')"}}
        {when: {|| true}, render: {|| $"($running | length) running, all healthy"}}
    ]
    {ok: ($has_pg and ($unhealthy | is-empty)), detail: (classify $rules)}
}

# The pgvector layer: the extension's version (empty = missing).
export def pgvector-verdict [version: VersionText]: nothing -> LayerProbe {
    let v: VersionText = ($version | str trim)
    # the literal parens need the escape: inside $"..." a bare (...) is a
    # COMMAND CALL and the parens vanish from the output (measured here).
    {ok: ($v | is-not-empty), detail: (if ($v | is-empty) { "vector extension MISSING" } else { $"vector \(($v))" })}
}

# The ollama layer: the embedder model must appear in the tag list.
export def ollama-verdict [models: ModelNames, model: ModelName]: nothing -> LayerProbe {
    let hit: ModelNames = ($models | where {|m| $m =~ $model })
    {ok: (not ($hit | is-empty)), detail: (if ($hit | is-empty) { $"($model) NOT loaded" } else { $hit | first })}
}

# The serve layer: /ready's own JSON — status, pending migrations, embed probe.
export def serve-verdict [j: Payload]: nothing -> LayerProbe {
    let pending: PendingList = ($j.checks?.db?.pending? | default [])
    let embed_ok: OkFlag = ($j.checks?.embed?.ok? | default false)
    let rules: RenderRules = [
        {when: {|| $j.status != "ok"}, render: {|| $"status ($j.status)"}}
        {when: {|| not ($pending | is-empty)}, render: {|| $"pending migrations: ($pending | str join ', ')"}}
        {when: {|| not $embed_ok}, render: {|| "embed probe failed"}}
        {when: {|| true}, render: {|| $"ok — db + embed ($j.checks?.embed?.model? | default '?')"}}
    ]
    {ok: ($j.status == "ok" and ($pending | is-empty) and $embed_ok), detail: (classify $rules)}
}

# The documents receipt from psql's `count|freshest` line; null when the
# query answered nothing usable.
export def doc-stats-parse [text: StdoutText]: nothing -> MaybeDocStats {
    let line: LineText = ($text | lines | where {|l| ($l | str trim) != "" } | first | default "" | str trim)
    let parts: Parts = ($line | split row '|')
    if ($parts | length) < 2 { return null }
    {docs: ($parts.0 | into int), freshest: $parts.1}
}

# The before→after receipt: the delta when both sides answered, "?" otherwise.
export def delta-line [before: MaybeDocStats, after: MaybeDocStats]: nothing -> DeltaText {
    if $before == null { return "?" }
    if $after == null { return "?" }
    $"+($after.docs - $before.docs) docs · freshest ($after.freshest)"
}

# What one repair answered, shaped for the ladder: exit_code 0 and an empty
# stderr when the repair ran clean, exit_code 1 and the message when it
# raised. `complete` cannot shape a closure (it is external-only, measured
# 27/11: the ladder died AFTER kickstarting the brain); try/catch is the one
# shape that covers a repair ending in anything.
export def repair-outcome [repair: RepairThunk]: nothing -> RepairOutcome {
    try {
        do { do $repair }
        {exit_code: 0, stderr: ''}
    } catch {|e|
        {exit_code: 1, stderr: ($e.msg | into string)}
    }
}
