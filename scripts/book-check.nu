#!/opt/homebrew/bin/nu
# book-check.nu — the book's maintenance law, mechanically: the route sheet is
# the contract (a listed id without a card is pending, a card it does not list
# is a finding), the card template gives the eight stops and the minimum path,
# and every written card must keep them in order — under the line cap, with no
# paragraph over the word cap, in English, with no clinical language, every
# cited path on disk, and no term used before the card that introduces it.
# The answers live in G-answers.md, one `## <id>` block per written card.
#
#   nu ~/Scripts/scripts/book-check.nu <book-dir> [--max-lines 150] [--max-words 100] [--json]
#
# aliases: strict
use ../lib/kb-check.nu [headings prose blocks]
use ../lib/lang-detect.nu [spanish-line?]

export type FileName = string
export type FileNames = list<string>
export type BookDir = path
export type SheetPath = path
export type TemplatePath = path
export type AnswersPath = path
export type FileArg = string
export type TextArg = string
export type BlockText = string
export type PlainText = string
export type NoteText = string
export type MarkText = string
export type TermText = string
export type CiteText = string
export type CardId = string
export type SectionName = string
export type PatternText = string
export type ProjectsDir = string
export type HomeDir = string
export type ResolvedPath = string
export type Count = int
export type Index = int
export type Indexes = list<int>
export type Flag = bool
export type Lines = list<string>
export type Words = list<string>
export type Files = list<string>
export type CardIds = list<CardId>

type Card = record<id: CardId, index: int, done: bool, title: string>
type Finding = record<card: string, problem: string>
type Term = record<term: string, card: string>

export type Cards = list<Card>
export type Findings = list<Finding>
export type Terms = list<Term>
export type CardSheetRow = record<mark: string, id: string, title: string>
export type CardSheetRows = list<CardSheetRow>
export type WrittenCard = record<file: string, stem: string, text: string, missing: list<string>>
export type WrittenCards = list<WrittenCard>

const SHEET: FileName = '00-route-sheet.md'
const TEMPLATE: FileName = '_CARD_TEMPLATE.md'
const GLOSSARY: FileName = 'glossary.tsv'
const ANSWERS: FileName = 'G-answers.md'

# The book's own documents are not cards.
const NOT_CARDS: FileNames = ['00-route-sheet.md' '_CARD_TEMPLATE.md' 'G-answers.md' 'README.md']

# The words that would turn the book into clinical advice. The book names none of this.
const CLINICAL: PatternText = '(?i)(?<w>\b(adhd|bipolar|hypomani[a-z]*|manic|depress[a-z]*|disorder[s]?|diagnos[a-z]*|symptom[s]?|medicat[a-z]*|clinical|psychiatr[a-z]*|therap[a-z]*|mental illness)\b)'

# A code span read as a citation: repo-relative, home-relative or absolute — never a URL, a glob or an example.
const PATHISH: PatternText = '^(~/|/|[A-Za-z0-9_.-]+/)'

# The cards the route sheet lists, in study order. The answer key (G) is not a card.
def cards-of [text: TextArg]: nothing -> Cards {
    let rows: CardSheetRows = ($text | lines | parse -r '^- \[(?<mark>[ xX])\] (?<id>[A-Z0-9][A-Za-z0-9.]*) (?<title>.+)$')
    $rows | enumerate | each {|r|
        let mark: MarkText = ($r.item.mark | str trim)
        {id: $r.item.id, index: $r.index, done: ($mark != ''), title: ($r.item.title | str trim)}
    } | where {|c| $c.id != 'G' }
}

# The glossary: term, tab, the card that introduces it. `#` lines are the law's own notes;
# the note `# verb-homographs: a, b, c` names the terms whose -s forms are ordinary
# English verbs, exempt from plural matching (data, not code — measured 27/11:
# 12 of 18 mechanical plural findings were verbs: allows, turns, stops, asks, traps).
def verb-terms-of [text: TextArg]: nothing -> Words {
    $text | lines
    | where {|l| ($l | str trim | str starts-with '# verb-homographs:') }
    | first
    | default '# verb-homographs:'
    | str replace -a '# verb-homographs:' ''
    | split row ','
    | each {|t| $t | str trim | str lowercase }
    | where {|t| not ($t | is-empty) }
}

# The glossary: term, tab, the card that introduces it. `#` lines are the law's own notes.
def glossary-of [text: TextArg]: nothing -> Terms {
    $text | lines
    | where {|l| not ($l | str trim | str starts-with '#') }
    | where {|l| not ($l | str trim | is-empty) }
    | parse -r '^(?<term>[^\t]+)\t(?<card>[A-Z0-9][A-Za-z0-9.]*)\s*$'
    | each {|r| {term: ($r.term | str trim), card: $r.card}}
}

# The lines under one `## ` heading, up to the next heading.
def section-of [text: TextArg, name: SectionName]: nothing -> Lines {
    let rows: Lines = ($text | lines)
    let heads: Indexes = ($rows | enumerate | where {|r| $r.item | str starts-with '## ' } | get index)
    let start: Index = ($rows | enumerate | where {|r| ($r.item | str trim) == ('## ' + $name) } | get index | first | default (-1))
    if $start < 0 { return [] }
    let after: Indexes = ($heads | where {|i| $i > $start })
    let stop: Index = ($after | first | default ($rows | length))
    $rows | skip ($start + 1) | first (($stop - $start) - 1)
}

# The words of one block, whitespace-collapsed.
def word-count [block: BlockText]: nothing -> Count {
    $block | split row -r '\s+' | where {|w| not ($w | is-empty) } | length
}

# The paths one card cites: its code spans outside fences, filtered to the path families.
def cites-of [text: TextArg]: nothing -> Words {
    prose $text
    | each {|l| $l | split row '`' | enumerate | where {|t| ($t.index mod 2) == 1 } | get item }
    | flatten
    | where {|span| ($span =~ $PATHISH) and (not ($span =~ '^https?:')) and (not ($span =~ '[*<>{}]')) }
    | uniq
}

# Where a cited path is rooted: `~/` at home, `Scripts/…` at home, anything else under the projects dir.
def resolve-cite [cite: CiteText, projects: ProjectsDir, home: HomeDir]: nothing -> ResolvedPath {
    if ($cite | str starts-with '~/') { return ($home + ($cite | str substring 1..)) }
    if ($cite | str starts-with '/') { return $cite }
    if ($cite | str starts-with 'Scripts/') { return ($home + '/' + $cite) }
    ($projects + '/' + $cite)
}

# Whether a term appears in the card's prose (code spans and quotes are not read).
# The PLURAL LAW (27/11, closing U3's documented hole): a plural slips the
# singular's boundary check — `hook` never matches inside `hooks` — so the
# term's mechanical plurals (s, es, y→ies) count as the term too. Bounded on
# purpose: compounds like `tooling` or `gatekeeper` still never match.
def term-used? [text: TextArg, term: TermText, exempt: Words]: nothing -> Flag {
    let plain: PlainText = ($text
        | str replace -a -r '`[^`]*`' ''
        | str replace -a -r '"[^"]*"' ''
        | str replace -a -r "(?<![A-Za-z0-9])'[^']*'(?![A-Za-z0-9])" '')
    # The verb-homograph terms never plural-match: their -s forms are ordinary
    # English verbs (the turn stops, which allows, the question asks, it never
    # traps), not the concept. The list is DATA in the glossary file, not code.
    let forms: Words = (
        [$term, ($term + 's'), ($term + 'es')]
        | append (if ($term | str ends-with 'y') { ($term | str substring 0..(($term | str length) - 2)) + 'ies' } else { '' })
        | where {|f| $f != '' }
        | uniq
    )
    let checked: Words = (if ($term | str lowercase) in $exempt { [$term] } else { $forms })
    $checked | any {|form|
        let pattern: PatternText = ('(?i)(?<![A-Za-z0-9_-])' + ($form | str replace -a ' ' '\\s+') + '(?![A-Za-z0-9_-])')
        ($plain =~ $pattern)
    }
}

# The card index the term law reads: the LAST listing of an id wins (the
# sheet's own duplicate finding names the doubles; the law keeps one index).
def listed-index [cards: Cards, id: CardId]: nothing -> Index {
    let same: Cards = ($cards | where {|c| $c.id == $id })
    if ($same | is-empty) { return 9999 }
    $same | last | get index
}

# The laws one card breaks. `missing` is what the filesystem said about its paths.
def findings-of [file: FileArg, text: TextArg, card: Card, expected: Words, cards: Cards, terms: Terms, verb_terms: Words, maxLines: Count, maxWords: Count, missing: Words]: nothing -> Findings {
    let note: NoteText = ($file | path basename)
    let seen: Words = (headings $text)
    let top: TextArg = ($text | lines | first 6 | str join "\n")
    let lines: Count = ($text | lines | length)
    let long: Words = (blocks $text | where {|b| (word-count $b) > $maxWords } | each {|b| $b | str substring 0..60 })
    let spanish: Words = (prose $text | each {|l| $l | str replace -a -r '`[^`]*`' '' | str replace -a -r '"[^"]*"' '' } | where {|l| spanish-line? $l } | each {|l| $l | str trim | str substring 0..60 })
    let clinical: Words = ($text | str lowercase | parse -r $CLINICAL | get -o w | default [] | uniq)
    # The term law reads the card's PROSE: fenced examples and the template's own
    # headings are furniture, not teaching (the mandatory "Retrieval questions"
    # heading must not push a card past the glossary that introduces `retrieval`).
    let body: TextArg = (prose $text | where {|l| not ($l | str starts-with '#') } | str join "\n")
    let later: Words = ($terms | where {|t| ((listed-index $cards $t.card) > $card.index) and (term-used? $body $t.term $verb_terms) } | each {|t| $t.term })
    let minimum: TextArg = (section-of $text 'Minimum path' | str join ' ' | str lowercase)
    let stops: Words = (['aha' 'signature' 'checkpoint'] | where {|w| not ($minimum | str contains $w) })
    let questions: Count = (section-of $text '7 · Retrieval questions' | each {|l| $l | str trim } | where {|t| ($t =~ '^[123]\. ') } | length)
    let shape: Findings = (if $seen == $expected { [] } else { [{card: $note, problem: ($"headings differ from the template — ($expected | str join ' / '); found ($seen | str join ' / ')")}] })
    let cap: Findings = (if $lines > $maxLines { [{card: $note, problem: ($"($lines) lines, the cap is ($maxLines)")}] } else { [] })
    let denotes: Findings = (if ($top | str contains '**Denotes.**') { [] } else { [{card: $note, problem: 'no one-sentence denotation on top'}] })
    let paragraphs: Findings = ($long | each {|b| {card: $note, problem: ($"a paragraph over ($maxWords) words: ($b)")} })
    let language: Findings = ($spanish | each {|l| {card: $note, problem: ($"reads Spanish: ($l)")} })
    let advice: Findings = ($clinical | each {|w| {card: $note, problem: ($"clinical language: ($w)")} })
    let cites: Findings = ($missing | each {|p| {card: $note, problem: ($"cites a missing path: ($p)")} })
    let early: Findings = ($later | each {|t| {card: $note, problem: ($"uses a term before its card: ($t)")} })
    let path: Findings = (if ($stops | is-empty) { [] } else { [{card: $note, problem: ($"the minimum path does not name: ($stops | str join ' / ')")}] })
    let ask: Findings = (if $questions == 3 { [] } else { [{card: $note, problem: ($"($questions) retrieval questions, the law wants 3")}] })
    [$shape $cap $denotes $paragraphs $language $advice $cites $early $path $ask] | flatten
}

# The human report, extracted so main's branch carries no if inside an if.
def render-human [all: Findings, dir: BookDir, cards: Cards, ids: CardIds, pending: CardIds]: nothing -> nothing {
    $all | each {|f| print $"✗ ($f.card): ($f.problem)" }
    print $"book-check ($dir): ($cards | length) cards listed · ($ids | length) written · ($all | length) findings · ($pending | length) pending"
    if not ($pending | is-empty) { print $"   pending: ($pending | str join ', ')" }
    if ($all | is-empty) { print '✓ every written card keeps its law' }
}

def main [
    dir: BookDir                       # the book folder
    --max-lines: Count = 150           # the line cap the maintenance law states
    --max-words: Count = 100           # the paragraph cap the maintenance law states
    --projects: ProjectsDir = '/Users/lattenero/Projects'
    --home: HomeDir = '/Users/lattenero'
    --json                             # the findings as JSON for a test
]: nothing -> nothing {
    let sheet: SheetPath = ($dir | path join $SHEET)
    let template: TemplatePath = ($dir | path join $TEMPLATE)
    for p in [$sheet $template] {
        if not ($p | path exists) { print -e $"book-check: missing ($p)"; exit 2 }
    }
    let cards: Cards = (cards-of (open --raw $sheet))
    let expected: Words = (headings (open --raw $template))
    let terms: Terms = (if (($dir | path join $GLOSSARY) | path exists) { glossary-of (open --raw ($dir | path join $GLOSSARY)) } else { [] })
    let verb_terms: Words = (if (($dir | path join $GLOSSARY) | path exists) { verb-terms-of (open --raw ($dir | path join $GLOSSARY)) } else { [] })
    let duplicates: Findings = ($cards | group-by id --to-table | where {|g| ($g.items | length) > 1 } | each {|g| {card: $SHEET, problem: ($"($g.id) is listed twice")} })
    let files: Files = (glob ($dir | path join '*.md') | where {|f| not (($f | path basename) in $NOT_CARDS) } | sort)
    let written: WrittenCards = ($files | each {|f|
        let stem: FileName = ($f | path parse | get stem)
        let text: TextArg = (open --raw $f)
        let missing: Words = (cites-of $text | where {|c| not ((resolve-cite $c $projects $home) | path exists) })
        {file: $f, stem: $stem, text: $text, missing: $missing}
    })
    let unlisted: Findings = ($written | where {|w| not ($w.stem in ($cards | get id)) } | each {|w| {card: ($w.file | path basename), problem: 'a card the route sheet does not list'} })
    let found: Findings = ($written | where {|w| $w.stem in ($cards | get id) } | each {|w|
        findings-of $w.file $w.text ($cards | where {|c| $c.id == $w.stem } | first) $expected $cards $terms $verb_terms $max_lines $max_words $w.missing
    } | flatten)
    let ids: CardIds = ($written | where {|w| $w.stem in ($cards | get id) } | get stem)
    let answersPath: AnswersPath = ($dir | path join $ANSWERS)
    let answers: TextArg = (if ($answersPath | path exists) { open --raw $answersPath } else { '' })
    let noKey: Findings = (if (($ids | is-not-empty) and (not ($answersPath | path exists))) { [{card: $ANSWERS, problem: 'the book has cards and no answer key'}] } else { [] })
    let unanswered: Findings = (if ($answersPath | path exists) {
        $ids | where {|id| not ($answers =~ ('(?m)^#{2,3} ' + ($id | str replace -a '.' '\.') + '\b')) } | each {|id| {card: $ANSWERS, problem: ($"no answers for ($id)")} }
    } else { [] })
    let all: Findings = ([$duplicates $unlisted $found $noKey $unanswered] | flatten)
    let pending: CardIds = ($cards | get id | where {|id| not ($id in $ids) })
    if $json {
        $all | to json -r | print
    } else {
        render-human $all $dir $cards $ids $pending
    }
    if not ($all | is-empty) { exit 1 }
}
