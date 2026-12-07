# kb-check.nu core — a notes folder's maintenance law as predicates over text:
# the shape a template gives (headings, the denotation on top, the line cap),
# the paths a note cites, the quotations it puts in a mirror's mouth, the ids
# its INDEX lists. Everything here answers from its arguments alone; the
# script asks the filesystem.
#
# aliases: strict

export type PatternText = string
export type QuoteLength = int
export type LineCap = int
export type LineCount = int
export type HeadingText = string
export type Headings = list<HeadingText>
export type HeadingLine = string
export type CiteText = string
export type Cites = list<CiteText>
export type DenotesFlag = bool
export type FenceFlag = bool
export type ItemsFlag = bool
export type NoteName = string
export type NoteText = string
export type ProblemText = string
export type TopText = string
export type FlatText = string
export type BlockText = string
export type Blocks = list<BlockText>
export type LineText = string
export type Lines = list<LineText>
export type Quotes = list<FlatText>
export type IdText = string
export type Ids = list<IdText>
export type MirrorName = string
export type MirrorText = string
export type NotesDir = path
export type ProjectsDir = path
export type RootDir = path
export type RootedPath = path

# What one note says about itself before the filesystem is asked.
export type Shape = record<headings: Headings, denotes: DenotesFlag, cites: Cites>

# The reducer's accumulator: whether the read sits inside a fence, and the kept lines.
export type FenceState = record<fence: FenceFlag, rows: Lines>

# One broken law, readable.
export type Finding = record<note: NoteName, problem: ProblemText>
export type Findings = list<Finding>

# One mirror: the name a note cites it by (its folder, lowercased) and its whole text, flattened.
export type Mirror = record<name: MirrorName, text: MirrorText>
export type Mirrors = list<Mirror>

# A citation is a code span that starts as one of three families, each relative
# to the note that cites it: this KB's mirror (`../../official/…`), this repo's
# laws (`../laws/…`), or another KB's mirror under the projects dir.
const MINE: PatternText = '^\.\./(.*/)?(official|laws)/'
const OTHERS: PatternText = '^[\w-]+-kb/official/'

# The shortest span read as a quotation: below it a quoted word is a term, not a claim.
const QUOTE_MIN: QuoteLength = 20

# The line that opens a block of its own: a list item or a heading.
const OPENER: PatternText = '^(-|\*|\d+\.|#+)\s'

# The `## ` headings of a text, in order.
export def headings [text: NoteText]: nothing -> Headings {
    $text | lines | where {|l| $l =~ '^## ' } | each {|l| $l | str substring 3.. | str trim }
}

# The lines outside fenced code blocks: a path inside an example is not a citation.
export def prose [text: NoteText]: nothing -> Lines {
    $text | lines | reduce --fold {fence: false, rows: []} {|line, acc|
        let edge: FenceFlag = ($line | str trim | str starts-with '```')
        let kept: Lines = (if ($edge or $acc.fence) { $acc.rows } else { $acc.rows | append $line })
        let next: FenceState = {fence: ($acc.fence xor $edge), rows: $kept}
        $next
    } | get rows
}

# The prose as blocks, the unit a quotation may wrap in: a paragraph broken
# over several lines is one block; a list item and a heading are each their own.
export def blocks [text: NoteText]: nothing -> Blocks {
    prose $text | each {|l| $l | str trim } | str join "\n"
    | split row "\n\n"
    | each {|chunk| $chunk | str trim }
    | where {|chunk| not ($chunk | is-empty) }
    | each {|chunk|
        let rows: Lines = ($chunk | split row "\n")
        let items: ItemsFlag = (($rows | first) =~ $OPENER)
        if $items { $rows | where {|r| not ($r | is-empty) } } else { [($rows | str join ' ')] }
    }
    | flatten
}

# The paths one prose line cites: its code spans of the three families, anchors dropped.
export def cites-in [line: LineText]: nothing -> Cites {
    $line | split row '`' | enumerate | where {|t| ($t.index mod 2) == 1 } | get item
    | where {|span| ($span =~ $MINE) or ($span =~ $OTHERS) }
    | each {|span| $span | str replace -r '#.*$' '' }
}

# Where a cited path is rooted: another KB's mirror under the projects dir, the rest under the note's own folder.
export def rooted [cite: CiteText, notes: NotesDir, projects: ProjectsDir]: nothing -> RootedPath {
    let base: RootDir = (if ($cite =~ $OTHERS) { $projects } else { $notes })
    $base | path join $cite
}

# What one note says about itself.
export def shape [text: NoteText]: nothing -> Shape {
    let outside: Lines = (prose $text)
    let top: TopText = ($text | lines | first 6 | str join "\n")
    let cites: Cites = ($outside | each {|l| cites-in $l } | flatten | uniq)
    let seen: Shape = {headings: (headings $text), denotes: ($top | str contains '**Denotes.**'), cites: $cites}
    $seen
}

# A text as one line for comparison. What a quotation is NOT checked for —
# markup, quote marks, dashes, spacing, capitalisation — is dropped; what is
# left is its words in their order.
export def flat [text: NoteText]: nothing -> FlatText {
    $text
    | str replace -a -r '</?[a-zA-Z][^<>]{0,200}>' ''
    | str replace -a '`' ''
    | str replace -a '[' ''
    | str replace -a ']' ''
    | str replace -a '"' ''
    | str replace -a "'" ''
    | str replace -a '“' ''
    | str replace -a '”' ''
    | str replace -a '‘' ''
    | str replace -a '’' ''
    | str replace -a '—' ' '
    | str replace -a '–' ' '
    | str replace -a -r '\s+' ' '
    | str trim
    | str lowercase
}

# The quotations one block of prose puts in a source's mouth: its
# double-quoted spans, the long pieces only. An elision (`...`) splits a span;
# an editorial bracket (`suppl[ies]`) declares a change, so the piece it ends
# is dropped and the rest is still checked.
export def quotes-in [block: BlockText]: nothing -> Quotes {
    $block | str replace -a '`' '' | split row '"' | enumerate | where {|t| ($t.index mod 2) == 1 } | get item
    | each {|span| $span | split row '...' } | flatten
    | each {|span|
        let pieces: Quotes = ($span | split row -r '\[[^\]]*\]')
        let kept: Quotes = (if ($pieces | length) > 1 { $pieces | skip 1 } else { $pieces })
        $kept
    }
    | flatten
    | each {|seg| flat $seg } | where {|seg| ($seg | str length) >= $QUOTE_MIN }
}

# The quotations a note puts in a mirror's mouth that the mirror does not say.
# Only a block that names a mirror is read as a claim about it.
export def misquotes [text: NoteText, mirrors: Mirrors]: nothing -> Quotes {
    blocks $text
    | each {|block|
        let named: Mirrors = ($mirrors | where {|m| ($block | str lowercase) | str contains $m.name } )
        let unheard: Quotes = (if ($named | is-empty) { [] } else { quotes-in $block | where {|q| not ($named | any {|m| $m.text | str contains $q }) } })
        $unheard
    }
    | flatten
}

# The laws one note breaks, given the template's headings and the line cap;
# `missing` is what the filesystem said about its cited paths and `misquoted`
# what the mirrors said about its quotations. The headings are compared in
# order and in case.
export def findings [note: NoteName, text: NoteText, expected: Headings, max_lines: LineCap, missing: Cites, misquoted: Quotes]: nothing -> Findings {
    let seen: Shape = (shape $text)
    let count: LineCount = ($text | lines | length)
    let found: HeadingLine = ($seen.headings | str join ' / ')
    let too_long: Findings = (if $count > $max_lines { [{note: $note, problem: $"($count) lines, the cap is ($max_lines)"}] } else { [] })
    let no_denotation: Findings = (if not $seen.denotes { [{note: $note, problem: 'no one-sentence denotation on top'}] } else { [] })
    let drifted: Findings = (if $seen.headings != $expected { [{note: $note, problem: $"headings differ from the template — ($expected | str join ' / '); found ($found)"}] } else { [] })
    let broken: Findings = ($missing | each {|p| {note: $note, problem: $"cites a missing path: ($p)"} })
    let unheard: Findings = ($misquoted | each {|q| {note: $note, problem: $"quotes what the mirror does not say: ($q | str substring 0..90)"} })
    [$too_long $no_denotation $drifted $broken $unheard] | flatten
}

# The ids an INDEX lists: the first cell of each table row.
export def index-ids [text: NoteText]: nothing -> Ids {
    $text | parse -r '(?m)^\| `(?<id>[a-z0-9-]+)` \|' | get id
}
