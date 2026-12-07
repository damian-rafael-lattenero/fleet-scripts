# rag-english-check-units.nu — the inventory's pure core: the stopword count,
# the verdict table (documents and memories mode), the URI's area and
# extension, the comment filter, the Spanish-in-comments report and the tally.
# The export read and the exit code stay in the e2e test; nothing here opens
# the database export.
# covers: /Users/lattenero/Scripts/scripts/rag-english-check.nu
# kind: unit
use std/assert

type SelfPath = path
type SampleText = string
type Language = string
type ExtName = string
type AreaText = string
type CommentText = string
type PathText = string
type JudgedRow = record<source: string, uri: string, bytes: int, lang: string, es: int, sample: string>
type JudgedRows = list<JudgedRow>
type CodeRow = record<uri: string, es: int, en: int>
type CodeRows = list<CodeRow>
type ItemRow = record<group: string, bytes: int, lang: string>
type ItemRows = list<ItemRow>
type TallyRow = record<group: string, docs: int, mb: float, spanish: int, mixed: int, lean: int>
type TallyRows = list<TallyRow>
type ForeignFlag = bool

const SELF: SelfPath = (path self)

# The script keeps its helpers private; the do block scopes the sourced
# module so its main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'rag-english-check.nu')

    # 1. the stopword counter counts whole words, not substrings.
    assert equal (count 'que del las que' '\b(que|del|las)\b') 4
    assert equal (count 'queso del' '\b(que|del)\b') 1 'queso is not que'

    # 2. the verdict table: the four flags read as one number.
    #    documents mode: eight Spanish stopwords make it spanish; eight with at
    #    least as many English ones make it mixed; three to seven make it lean;
    #    fewer are noprose; everything else with English prose is english.
    let spanish: SampleText = 'que del las los para con por una'
    let english: SampleText = 'the and for with that this from are not'
    assert equal (language '' false) 'noprose'
    assert equal (language $spanish false) 'spanish'
    assert equal (language $"($spanish) ($english)" false) 'mixed'
    assert equal (language 'que del las' false) 'lean'
    assert equal (language 'que del' false) 'noprose' 'two stopwords sit below the lean floor'
    assert equal (language 'the and for' false) 'english'
    #    memories mode: one line needs one stopword to tell its language.
    assert equal (language 'que' true) 'spanish'
    assert equal (language 'que the' true) 'mixed'
    assert equal (language 'the and' true) 'english'
    assert equal (language '' true) 'noprose'

    # 3. cut keeps at most cap characters.
    assert equal (cut 'abcdef' 4) 'abcd'
    assert equal (cut 'abcd' 4) 'abcd' 'exactly cap is untouched'
    assert equal (cut 'abc' 4) 'abc'

    # 4. the area is the first three path parts under the projects root; a URI
    # outside it still answers the first three of its own split.
    assert equal (area-of '/Users/lattenero/Projects/zcode-bot-kotlin/docs/a.md') 'zcode-bot-kotlin/docs/a.md'
    assert equal (area-of '/Users/lattenero/Projects/zcode-bot-kotlin/src/main/A.kt') 'zcode-bot-kotlin/src/main'
    assert equal (area-of '/tmp/x/y/z.txt') '/tmp/x'
    assert equal (extension-of '/a/b.md') 'md'
    assert equal (extension-of '/a/Makefile') 'none' 'no extension is none, never an error'

    # 5. the comment filter: whole-line comments only (a trailing comment is
    # not a comment LINE, and code never reaches the report).
    let sample: SampleText = ([
        '// por que no funciona'
        '* otro comentario'
        '/* bloque'
        '# hash note'
        'val x = 1'
        'code // trailing'
        '   // indented'
    ] | str join (char nl))
    let comments: CommentText = (comment-part $sample)
    assert equal ($comments | lines | length) 5 'five whole-line comments'
    assert equal ($comments | lines | first) '// por que no funciona'
    assert equal ($comments | lines | last) '   // indented'
    assert (not ($comments | str contains 'val x = 1')) 'code never reaches the comments'

    # 6. the Spanish-in-comments report: only mixed/lean CODE files, only the
    # comment lines, home stripped, sorted by Spanish stopwords.
    let judged: JudgedRows = [
        {source: 's', uri: '/Users/lattenero/Projects/repo/src/A.kt', bytes: 10, lang: 'mixed', es: 2, sample: '// por que no funciona'}
        {source: 's', uri: '/Users/lattenero/Projects/repo/src/B.kt', bytes: 10, lang: 'lean', es: 4, sample: '// que del las para'}
        {source: 's', uri: '/Users/lattenero/Projects/repo/src/C.kt', bytes: 10, lang: 'mixed', es: 1, sample: 'val x = 1 // para que'}
        {source: 's', uri: '/Users/lattenero/Projects/repo/notes.md', bytes: 10, lang: 'mixed', es: 4, sample: '// por que no funciona'}
        {source: 's', uri: '/Users/lattenero/Projects/repo/src/D.kt', bytes: 10, lang: 'english', es: 9, sample: '// por que'}
    ]
    let report: CodeRows = (code-report $judged)
    assert equal ($report | get uri) ['repo/src/B.kt' 'repo/src/A.kt'] 'code files only, Spanish comments only, sorted by es'
    assert equal ($report | get es) [4 2] 'the comment line is counted, the trailing comment is not'
    assert equal ($report | get en) [0 0]

    # 7. the tally: docs and bytes per group, one row per language.
    let items: ItemRows = [
        {group: 'a', bytes: 1048576, lang: 'spanish'}
        {group: 'a', bytes: 0, lang: 'english'}
        {group: 'b', bytes: 524288, lang: 'mixed'}
        {group: 'c', bytes: 0, lang: 'noprose'}
    ]
    let rows: TallyRows = (tally $items)
    let a: TallyRow = ($rows | where group == 'a' | first)
    let b: TallyRow = ($rows | where group == 'b' | first)
    assert equal $a.docs 2 'both documents count'
    assert equal $a.mb 1.0 'the bytes sum, MB rounded to one decimal'
    assert equal $a.spanish 1
    assert equal $a.mixed 0
    assert equal $b.docs 1
    assert equal $b.mb 0.5
    assert equal $b.mixed 1
    assert equal ($rows | get docs) [2 1 1] 'sorted by docs, descending'

    # 8. the area filter: anything Spanish, mixed or lean is foreign; zeros
    # are not.
    let leans: TallyRow = {group: 'x', docs: 1, mb: 0.0, spanish: 0, mixed: 0, lean: 1}
    let clean: TallyRow = {group: 'x', docs: 1, mb: 0.0, spanish: 0, mixed: 0, lean: 0}
    assert (foreign $leans)
    assert (not (foreign $clean))
}

print 'scripts/rag-english-check ok — verdicts, area, extension, comments, tally'
