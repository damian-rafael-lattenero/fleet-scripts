# nu-audit.nu — the pure inventory core for the Nushell modernization.
#
# Denotation: this module denotes «how every discovered .nu path is classified
# and counted» — pure functions over paths and rows, no git, find, clock or IO.
# The script edge supplies discovery; this core decides canonical vs
# inventory-only, dedupes, and projects the summary.
#
# Two universes, never mixed: canonical owner source is editable; worktrees,
# installed symlinks, vendored copies, generated trees, clean caches, archives
# and backups are inventory-only. A path outside every known root is
# unclassified until the owner places it.

export type NuPath = string
export type RepoLabel = string
export type FileKind = string
export type TrackedState = string
export type ScopeName = string
export type LineTotal = int
export type FileCount = int

export type NuFile = record<path: NuPath, repo: RepoLabel, kind: FileKind, tracked: TrackedState, lines: LineTotal, scope: ScopeName>
export type KindRule = record<kind: FileKind, pattern: string>
export type RootSpec = record<path: string, repo: string, mode: string>
export type SummaryRow = record<scope: ScopeName, kind: FileKind, files: FileCount, lines: LineTotal>

# Priority order: the FIRST matching row wins. The source row is last.
export const KIND_RULES: list<KindRule> = [
    {kind: 'worktree', pattern: '/\.worktrees/'}
    {kind: 'ephemeral', pattern: '/\.zcode/(workspace|tmp)/'}
    {kind: 'vendor', pattern: '/(node_modules|official|venv|\.cache|\.vscode|plugins/cache)/'}
    {kind: 'generated', pattern: '/(build|target|dist|\.gradle)/'}
    {kind: 'archive', pattern: '/(\.nu-orphans-archive|Backups|/archive/|disabled-graveyard)/'}
    {kind: 'installed', pattern: '/\.zcode/hooks/'}
    {kind: 'config', pattern: '/(config|env)\.nu$'}
    {kind: 'test', pattern: '/tests?/'}
    {kind: 'example', pattern: '/examples?/'}
    {kind: 'source', pattern: '.*'}
]

export const CANONICAL_KINDS: list<FileKind> = ['source' 'test' 'example' 'config']

export def kind-of [path: NuPath]: nothing -> FileKind {
    let hit: KindRule = ($KIND_RULES | where {|rule| $path =~ $rule.pattern} | first)
    $hit.kind
}

export def scope-of [kind: FileKind, tracked: TrackedState]: nothing -> ScopeName {
    if $tracked == 'ignored' { return 'inventory' }
    if $tracked == 'stray' { return 'unclassified' }
    if ($kind in $CANONICAL_KINDS) { return 'canonical' }
    'inventory'
}

# Discovery can see the same canonical file twice: a symlinked root, a nested
# git repo, or a tree scan that crosses a repo. Path identity is the key.
export def dedupe [files: list<NuFile>]: nothing -> list<NuFile> {
    $files | sort-by path | uniq-by path
}

export def summary-rows [files: list<NuFile>]: nothing -> list<SummaryRow> {
    $files
    | each {|f|
        let bucket: string = $"($f.scope)|($f.kind)"
        {bucket: $bucket, files: 1, lines: $f.lines}
    }
    | group-by bucket
    | transpose bucket rows
    | each {|g|
        let parts: list<string> = ($g.bucket | split row '|')
        {
            scope: ($parts | get 0)
            kind: ($parts | get 1)
            files: ($g.rows | get files | math sum)
            lines: ($g.rows | get lines | math sum)
        }
    }
    | sort-by scope kind
}

export def scope-count [files: list<NuFile>, scope: ScopeName]: nothing -> FileCount {
    ($files | where {|f| $f.scope == $scope} | length)
}

export def total-lines [files: list<NuFile>, scope: ScopeName]: nothing -> LineTotal {
    let lines: list<LineTotal> = ($files | where {|f| $f.scope == $scope} | get lines)
    if ($lines | is-empty) { return 0 }
    $lines | math sum
}

# The canonical paths the executor is allowed to edit. Unclassified paths are
# deliberately absent: they need an owner decision first.
export def editable [files: list<NuFile>]: nothing -> list<NuFile> {
    $files | where {|f| $f.scope == 'canonical'}
}
