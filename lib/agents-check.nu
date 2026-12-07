# agents-check.nu core — an instruction file's citations as predicates over
# its text. A citation is a code span outside a fenced block; its shape alone
# names its family — a hook or hub script, an absolute or home-rooted path, a
# path relative to the projects dir, a `fleet` verb, an MCP tool — and the
# family says what would satisfy it. Nothing here asks the disk or the client:
# the script hands in two predicates, so the core is proven on literals.
#
# Born 27/11 on the owner's AGENTS.md: a throwaway checker had read ONE code
# span per line (`parse --regex` stops at the first match) and called the file
# proven. This core reads every span, and tests/lib/agents-check.nu pins it.
#
# aliases: strict

export type KindName = string
export type RefText = string
export type SpanText = string
export type Spans = list<SpanText>
export type Parts = list<SpanText>
export type TextBody = string
export type LineText = string
export type Lines = list<LineText>
export type LineNo = int
export type WordCount = int
export type ByteCount = int
export type BulletCount = int
export type SectionCount = int
export type DuplicateCount = int
export type PatternText = string
export type AppliedFlag = bool
export type InsideFlag = bool
export type OkFlag = bool
export type VerbName = string
export type VerbNames = list<VerbName>
export type ToolName = string
export type ToolNames = list<ToolName>
export type LookupDir = string
export type LookupDirs = list<LookupDir>
export type ProjectDir = string
export type HubDir = string
export type TargetPath = string
export type TargetPaths = list<TargetPath>
export type OnDiskThunk = closure
export type ServedThunk = closure

# One citation: the family it was read as, and what it names.
export type Cite = record<kind: KindName, ref: RefText>
export type Cites = list<Cite>
export type MaybeCite = oneof<Cite, nothing>

# A citation with its verdict.
export type Verdict = record<kind: KindName, ref: RefText, ok: OkFlag>
export type Verdicts = list<Verdict>

# The size of a file — the budget every session pays to read it.
export type Stats = record<lines: LineNo, words: WordCount, bytes: ByteCount, bullets: BulletCount, sections: SectionCount, duplicates: DuplicateCount>

# Where the file families resolve: the dirs a hook or script name is looked
# up in, the dir a repo-relative path is rooted at, and the dir the `fleet`
# verbs are scripts in.
export type Roots = record<lookups: LookupDirs, projects: ProjectDir, hub: HubDir>

# The `fleet` verbs that are not a script in the hub: fleet.nu answers them.
export const EXPLICIT_VERBS: VerbNames = ['healthcheck' 'list' 'help']

# The MCP tools an instruction file may name — DATA, kept by hand in step with
# the client's servers. A tool the file names and the client no longer serves
# is exactly what the check must catch.
export const MCP_TOOLS: ToolNames = [
    'mcp__plugin_brain-mcp_brain__rag_query'
    'mcp__plugin_brain-mcp_brain__memory_search'
    'mcp__serper__search_web'
    'mcp__serper__search_many'
    'mcp__serper__scrape'
    'mcp__serper__search_news'
]

# How a code span names a file: each family by its shape. A bare `.md` name is
# not a citation — `canon-map.md` is named for the reader and lives under two
# KBs at once.
type Family = record<kind: KindName, shape: PatternText>
type Families = list<Family>

# One candidate reading of a span: whether it applies, and to what.
type Reading = record<applies: AppliedFlag, kind: KindName, ref: RefText>
type Readings = list<Reading>

const FAMILIES: Families = [
    {kind: 'hook-or-script', shape: '^[a-z0-9-]+\.nu$'}
    {kind: 'path', shape: '^(/.+/.+|/.+\.[a-z]+|~/.*)$'}
    {kind: 'repo-relative', shape: '^[a-z0-9-]+(/[A-Za-z0-9._-]+)+$'}
]

# A span carrying one of these is prose around a citation, never one.
const PLACEHOLDER: PatternText = '[<>…* ]'

const VERB: PatternText = '^fleet (?P<verb>[a-z-]+)'

# The fence fold: whether the line being read is inside a block, and the lines kept.
type Fence = record<inside: InsideFlag, kept: Lines>

# The text without its fenced blocks: a line of code is never a citation.
export def unfenced [text: TextBody]: nothing -> TextBody {
    let state: Fence = ($text | split row "\n" | reduce --fold {inside: false, kept: []} {|line, acc|
        let keep: LineText = (if $acc.inside { '' } else { $line })
        if ($line =~ '^\s*(```|~~~)') {
            {inside: (not $acc.inside), kept: $acc.kept}
        } else {
            {inside: $acc.inside, kept: ($acc.kept | append $keep)}
        }
    })
    $state.kept | str join "\n"
}

# Every code span of a text, in order: the odd parts of each line split on
# the backtick, only where the backticks pair up.
export def spans [text: TextBody]: nothing -> Spans {
    unfenced $text
    | split row "\n"
    | each {|line|
        let parts: Parts = ($line | split row '`')
        if (($parts | length) mod 2) == 1 {
            $parts | enumerate | where {|part| ($part.index mod 2) == 1 } | get item
        } else {
            []
        }
    }
    | flatten
}

# The file family a span's shape names, or an empty string when it names none.
def family-of [span: SpanText]: nothing -> KindName {
    $FAMILIES | where {|family| $span =~ $family.shape } | get -o kind.0 | default ''
}

# The `fleet` verb a span opens with, or an empty string.
def verb-of [span: SpanText]: nothing -> VerbName {
    $span | parse --regex $VERB | get -o verb.0 | default ''
}

# A span read as a citation, or null when it is prose: the first reading that
# applies wins.
export def cite-of [span: SpanText]: nothing -> MaybeCite {
    let verb: VerbName = (verb-of $span)
    let family: KindName = (family-of $span)
    let readings: Readings = [
        {applies: ($span | str starts-with 'mcp__'), kind: 'mcp-tool', ref: $span}
        {applies: ($verb | is-not-empty), kind: 'fleet-verb', ref: $verb}
        {applies: (($family | is-not-empty) and (not ($span =~ $PLACEHOLDER))), kind: $family, ref: $span}
    ]
    $readings | where applies | select kind ref | first | default null
}

# Every citation of a text, each named once.
export def cites [text: TextBody]: nothing -> Cites {
    spans $text | each {|span| cite-of $span } | where {|cite| $cite != null } | uniq
}

# The paths that would satisfy a file citation, in lookup order.
def file-targets [cite: Cite, roots: Roots]: nothing -> TargetPaths {
    match $cite.kind {
        'hook-or-script' => ($roots.lookups | each {|dir| $dir | path join $cite.ref })
        'path' => [($cite.ref | path expand --no-symlink)]
        'repo-relative' => [($roots.projects | path join $cite.ref)]
        _ => []
    }
}

# Whether one citation holds, under the two predicates the caller supplies:
# `onDisk` for a path, `served` for an MCP tool name.
export def holds [cite: Cite, roots: Roots, onDisk: OnDiskThunk, served: ServedThunk]: nothing -> OkFlag {
    match $cite.kind {
        'fleet-verb' => (($cite.ref in $EXPLICIT_VERBS) or (do $onDisk ($roots.hub | path join ($cite.ref + '.nu'))))
        'mcp-tool' => (do $served $cite.ref)
        _ => (file-targets $cite $roots | any {|p| do $onDisk $p })
    }
}

# Every citation of a text with its verdict.
export def verdicts [text: TextBody, roots: Roots, onDisk: OnDiskThunk, served: ServedThunk]: nothing -> Verdicts {
    cites $text | each {|cite| {kind: $cite.kind, ref: $cite.ref, ok: (holds $cite $roots $onDisk $served)} }
}

# The citations that do not hold, in order.
export def broken [all: Verdicts]: nothing -> Verdicts {
    $all | where {|one| not $one.ok }
}

# The size of a text: lines, words and bytes; the bullets a reader must follow,
# the sections they sit in, and the bullets written twice.
export def stats [text: TextBody]: nothing -> Stats {
    let rows: Lines = ($text | split row "\n")
    let last: LineText = ($rows | last | default '')
    let lines: LineNo = (if $last == '' { ($rows | length) - 1 } else { $rows | length })
    let bullets: Lines = ($rows | where {|row| $row =~ '^\s*- ' })
    {
        lines: $lines
        words: ($text | split row --regex '\s+' | where {|word| ($word | str length) > 0 } | length)
        bytes: ($text | into binary | bytes length)
        bullets: ($bullets | length)
        sections: ($rows | where {|row| $row =~ '^## ' } | length)
        duplicates: ($bullets | each {|bullet| $bullet | str trim } | uniq -d | length)
    }
}
