# book-check-units.nu — the book's maintenance law as pure predicates over
# literal text: the route sheet's cards, the glossary (terms and the verb
# homographs), a card's section, its prose word count, the paths it cites, the
# term-before-its-card check and the last-listing-wins index. The filesystem
# half stays in book-check's e2e test; nothing here reads a file.
# covers: /Users/lattenero/Scripts/scripts/book-check.nu
# kind: unit
use std/assert

type SelfPath = path
type SheetText = string
type GlossText = string
type DocText = string
type CardText = string
type CardRow = record<id: string, index: int, done: bool, title: string>
type CardRows = list<CardRow>
type TermRow = record<term: string, card: string>
type TermRows = list<TermRow>
type Words = list<string>
type Cites = list<string>
type Index = int

const SELF: SelfPath = (path self)

# book-check keeps its pure helpers private; the do block scopes the sourced
# module so its main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'book-check.nu')

    # 1. the route sheet: only `- [x] ID TITLE` rows are cards, the answer key
    # (G) is not one, and a space mark means not done. `index` counts LISTED
    # cards, never sheet lines: the term law orders cards by this number.
    let sheet: SheetText = ([
        '# Route sheet'
        '- [x] U1 A first card'
        'some prose that is not a card'
        '- [ ] U2 A second card'
        '- [x] U3.1 A dotted id'
        '- [x] G The answer key'
        '- [?] U4 not a mark'
    ] | str join (char nl))
    let cards: CardRows = (cards-of $sheet)
    assert equal ($cards | get id) ['U1' 'U2' 'U3.1'] 'listed cards only: the key and the unmarked row drop'
    assert equal ($cards | get index) [0 1 2] 'the index counts cards, not sheet lines'
    assert equal ($cards | get done) [true false true] 'a space mark is not done; x and X are'
    assert equal ($cards | get title) ['A first card' 'A second card' 'A dotted id']

    # 2. the glossary: `#` notes and blank lines are not terms; a malformed
    # line never becomes a term. A missing note answers no terms, never an error.
    let gloss: GlossText = ([
        '# Glossary: term<TAB>card'
        ''
        $"hook(char tab)U1"
        $"retrieval(char tab)U2"
        'a line with no tab'
        $"gate(char tab)U3   "
    ] | str join (char nl))
    let terms: TermRows = (glossary-of $gloss)
    assert equal $terms [
        {term: 'hook', card: 'U1'}
        {term: 'retrieval', card: 'U2'}
        {term: 'gate', card: 'U3'}
    ] 'terms keep their card; comments, blanks and malformed rows drop'
    let verbTerms: Words = (verb-terms-of ([
        $"hook(char tab)U1"
        '# verb-homographs: Turns, stops ,asks'
        $"gate(char tab)U2"
    ] | str join (char nl)))
    assert equal $verbTerms ['turns' 'stops' 'asks'] 'the note is split, trimmed and lowercased'
    assert equal (verb-terms-of 'hook U1') [] 'no note means no exemptions'

    # 3. a card's sections: the lines under `## NAME`, up to the next heading.
    let doc: DocText = ([
        '# Top'
        'intro'
        '## Minimum path'
        'aha'
        'signature'
        'checkpoint'
        '## 7 · Retrieval questions'
        '1. one'
        '2. two'
        '3. three'
        '## Trailing'
        'nothing'
    ] | str join (char nl))
    assert equal (section-of $doc 'Minimum path') ['aha' 'signature' 'checkpoint']
    assert equal (section-of $doc '7 · Retrieval questions') ['1. one' '2. two' '3. three']
    assert equal (section-of $doc 'Trailing') ['nothing'] 'the last section runs to the end'
    assert equal (section-of $doc 'Missing') [] 'an unknown section is empty, never an error'
    assert equal (word-count 'one two  three') 3
    assert equal (word-count $"one(char nl)two(char nl)(char nl)three") 3 'newlines are whitespace too'
    assert equal (word-count '   ') 0

    # 4. the cites: code spans outside fences only; URLs, globs and
    # placeholders are not paths; a repeated cite collapses.
    let card: CardText = ([
        'See `lib/versions.nu` and `~/Scripts/scripts/trace.nu`.'
        'A URL `https://example.com/x` is not a cite.'
        'A glob `src/*.kt` is not one.'
        'A placeholder `<path>` is not one.'
        '```'
        '`/fenced/out.nu`'
        '```'
        'Repeat `lib/versions.nu`.'
    ] | str join (char nl))
    let cites: Cites = (cites-of $card)
    assert equal $cites ['lib/versions.nu' '~/Scripts/scripts/trace.nu'] 'fenced, URL, glob and placeholder spans drop; the duplicate collapses'
    assert equal (resolve-cite '~/x/y.md' '/Projects' '/Users/u') '/Users/u/x/y.md' 'the tilde roots at home'
    assert equal (resolve-cite '/abs/y.md' '/Projects' '/Users/u') '/abs/y.md' 'an absolute path is already rooted'
    assert equal (resolve-cite 'Scripts/z.nu' '/Projects' '/Users/u') '/Users/u/Scripts/z.nu' 'Scripts/ roots at home'
    assert equal (resolve-cite 'agent-brain/a.md' '/Projects' '/Users/u') '/Projects/agent-brain/a.md' 'anything else roots under the projects dir'

    # 5. the term law: a whole word in prose counts, its mechanical plurals
    # count too (s, es, y->ies), compounds never do, and code spans or
    # quotations are not prose. An exempt verb homograph matches only its
    # singular.
    assert (term-used? 'the hook fires' 'hook' [])
    assert (term-used? 'the hooks fire' 'hook' []) 'a plural is the same term'
    assert (term-used? 'it queries the store' 'query' []) 'y becomes ies'
    assert (term-used? 'all entries' 'entry' []) 'y becomes ies on entry'
    assert (not (term-used? 'hookable code' 'hook' [])) 'a compound never matches'
    assert (not (term-used? 'a tooling detail' 'tool' [])) 'a longer word never matches'
    assert (not (term-used? 'see `hook` here' 'hook' [])) 'an inline code span is not prose'
    assert (not (term-used? 'the "hook" word' 'hook' [])) 'a quotation is not prose'
    assert (term-used? 'the Gate opens' 'gate' []) 'matching is case-insensitive'
    assert (not (term-used? 'it allows this' 'allow' ['allow'])) 'an exempt verb homograph matches only its singular'
    assert (term-used? 'it allows this' 'allow' []) 'without the exemption the plural matches'

    # 6. the index the term law reads: the LAST listing of an id wins; an id
    # the sheet does not list sorts after every card.
    let indexCards: CardRows = [
        {id: 'U1', index: 0, done: true, title: 'a'}
        {id: 'U2', index: 1, done: true, title: 'b'}
        {id: 'U1', index: 2, done: true, title: 'duplicate'}
    ]
    let listed: Index = (listed-index $indexCards 'U1')
    assert equal $listed 2 'the last listing wins'
    assert equal (listed-index $indexCards 'U2') 1
    assert equal (listed-index $indexCards 'U9') 9999 'an unlisted id sorts after every card'
}

print 'scripts/book-check ok — cards, glossary, sections, cites, term law, index'
