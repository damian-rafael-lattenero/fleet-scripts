# translation-check-units.nu — the pure core the parity rules ride: the
# extractors that lost a second match per line (links, numbers — the 29/11
# fix), and the text splitter beneath every rule: fences, prose, inline code,
# the comments (whole-line and trailing), the numbered original, headings,
# GitHub slugs, the mask, the literal-backtick fold and the two language
# classifiers.
# covers: /Users/lattenero/Scripts/scripts/translation-check.nu
# kind: unit
use std/assert

type SelfPath = path
type Link = record<file: string, anchor: string>
type Links = list<Link>
type NumberText = string
type NumberTexts = list<NumberText>
type SplitText = record<prose: list<string>, fenced: list<string>, inline: list<string>, comments: list<string>>
type NumberedRow = record<n: int, text: string>
type NumberedRows = list<NumberedRow>
type HeadingCounts = list<int>
type Slugs = list<string>
type PlainText = string
type Spans = list<string>
type LineText = string
type LineTexts = list<LineText>
type Flag = bool

const SELF: SelfPath = (path self)

# translation-check keeps its rules private; the do block scopes the sourced
# module so its main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'translation-check.nu')

    # 1. links: two targets on ONE line both survive.
    let l: Links = (links ["see [a](x/y.md) and [b](z#w.md) end"])
    assert equal ($l | get file) ["x/y.md" "z"]
    assert equal ($l | get anchor) ["" "w.md"] 'the anchor is everything after the first #'
    # one link per line still resolves, and no links stays empty
    assert equal ((links ["only [one](solo.md)"]) | get file) ["solo.md"]
    assert equal ((links ["no links here"]) | get file) []

    # 2. numbers: two on one line survive; versions, dates and bare digits.
    assert equal (numbers ["v1.2 and 3.4 ship 2026/11/29"]) ["1.2" "2026/11/29" "3.4"]
    assert equal (numbers ["nothing numeric here"]) []
    # plain-of already stripped inline code: a number inside a span does not count
    assert equal (numbers ["keep `v9.9` untouched"]) []

    # 3. the splitter: prose outside the fence, fenced blocks joined, inline
    # spans without their comment-only siblings, comments from both a fenced
    # trailing comment and the notes inline code carries.
    let split: SplitText = (split-text ([
        '# Title'
        'prose `span` here'
        '```nu'
        'let x = 1 // comentario'
        '```'
        'after `code // nota` tail'
        '`// solo comentario`'
        '# Second'
        '"quoted"'
        '```'
        'code'
        '```'
    ] | str join (char nl)))
    assert equal $split.prose ['# Title' 'prose `span` here' 'after `code // nota` tail' '`// solo comentario`' '# Second' '"quoted"'] 'fence edges and fenced lines never reach the prose'
    assert equal $split.fenced ['let x = 1' 'code'] 'the fenced code without its trailing comment, in order'
    assert equal $split.inline ['span' 'code'] 'a comment-only span is prose, not code'
    assert equal $split.comments ['// comentario' '// nota' '// solo comentario'] 'a fenced trailing comment and the inline notes are both comments'

    # 4. the numbered original: outside the fence, each line keeps its number.
    let numberedRows: NumberedRows = (numbered ([
        '# Title'
        'prose'
        '```nu'
        'code'
        '```'
        'tail'
        '# Sub title'
        'more'
    ] | str join (char nl)))
    assert equal $numberedRows [
        {n: 1, text: '# Title'}
        {n: 2, text: 'prose'}
        {n: 6, text: 'tail'}
        {n: 7, text: '# Sub title'}
        {n: 8, text: 'more'}
    ] 'fence lines and fenced content drop; the numbers are the original ones'

    # 5. headings count per level, and every heading yields its GitHub slug.
    let headingLines: LineTexts = ['# Title' '## Sub title' 'text' '### Deep']
    let counts: HeadingCounts = (headings $headingLines)
    assert equal $counts [1 1 1 0 0 0] 'one heading at each of the three levels'
    let slugged: Slugs = (slugs ['# Title' '## Sub title' '### A_B C'])
    assert equal $slugged ['title' 'sub-title' 'a_b-c'] 'lowercase, punctuation gone, spaces to hyphens, underscore kept'

    # 6. the mask: a link target and the verified tag may differ between the
    # two versions; everything else is compared byte for byte.
    assert equal (mask 'see [a](b.md) [verificado 2026] <versión>') 'see [a](link) [verified 2026] <version>'
    assert equal (mask 'plain text') 'plain text'
    assert equal (collapse '  a   b  ') 'a b'

    # 7. the span reading: a double-backtick run is a literal, not code of one
    # backtick — folding it first keeps every later span in phase.
    let plain: PlainText = (plain-of 'this ``a`b`` end')
    assert equal $plain 'this CODE end'
    let spans: Spans = (spans-of 'this ``a`b`` end')
    assert equal $spans [] 'the folded literal is not an inline span'
    assert equal (spans-of 'a `b` c `d`') ['b' 'd'] 'two spans on one line both survive'

    # 8. the English protection: an English line is protected; a Spanish line
    # is not, and a Spanish comment inside inline code makes the line Spanish
    # while the code itself never does.
    assert (english? 'The hook writes a value for the gate.')
    assert (not (english? 'por que no funciona el correo'))
    assert (spanish? 'por que no funciona')
    assert (not (spanish? 'The hook writes a value.'))
    assert (not (spanish? 'val x = 1')) 'code alone reads as neither language'
    let commentOnly: Flag = (spanish? '`code // por que`')
    assert $commentOnly 'a comment-only span reads as its note'
}

print 'translation-check-units ok — links, numbers, splitter, numbered, headings, slugs, mask, spans, language'
