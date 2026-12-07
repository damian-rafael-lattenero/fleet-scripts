#!/opt/homebrew/bin/nu
# rag-english-check.nu — the language inventory of the brain's RAG store, and
# the gate that keeps it English (ADR-009; the twin word lists live in
# agent-brain's `English.kt` — a word added here is added there).
#
# Reads what the brain's database exports — one JSON object per line with the
# fields id, source, uri, bytes and sample (the first characters of the
# document) — and classifies every document by its stopwords:
#
#   spanish  eight or more Spanish stopwords and more of them than English ones
#   mixed    eight or more Spanish stopwords, but as many English ones or more
#   lean     three to seven Spanish stopwords and more of them than English ones
#            (code with a Spanish comment, a short note)
#   english  everything else with English prose in it
#   noprose  too few stopwords of either language to tell (config, data)
#
# Prints one row per source, one per area (repository plus two folders, only the
# areas holding something that is not English) and one per file extension (the
# same filter); writes every non-English document to --out as
# `language<TAB>uri`. Read-only: nothing is opened but the export.
#
# `--check` turns the report into the gate: exit 1 when any document is
# `spanish`, or when a PROSE file (md txt adoc rst) is `mixed` — the corpus
# law (ADR-009) forbids Spanish prose in the store; a code file carrying a
# Spanish comment is reported, never failed (rule 5: code is code).
#
# `--memories` judges memory rows instead of documents: one line of text needs
# one stopword to tell its language, not eight.
#
# Usage:
#   nu rag-english-check.nu /tmp/rag-docs.jsonl --out /tmp/rag-non-english.tsv
#   nu rag-english-check.nu /tmp/rag-docs.jsonl --check
# The export, run against the database container:
#   select row_to_json(t) from (select id, source, uri, length(content) as bytes,
#     left(content, 40000) as sample from documents order by id) t
#
# aliases: strict

use ../lib/json-lines.nu *

export type WordPattern = string
export type HomePrefix = string
export type VerdictTable = list<string>
export type TextArg = string
export type SampleText = string
export type CommentText = string
export type UriText = string
export type AreaText = string
export type ExtName = string
export type LangName = string
export type LineText = string
export type PatternArg = string
export type Count = int
export type CapCount = int
export type MbValue = float
export type Bits = int
export type Flag = bool
export type ShortFlag = bool
export type MaybeExt = oneof<string, nothing>
export type Flags = list<bool>
export type PathParts = list<string>
export type CodeExts = list<string>
export type ProseExts = list<string>
export type LinesOut = list<string>
export type DocsFile = path
export type OutFile = path

type Doc = record<id: int, source: string, uri: string, bytes: int, sample: string>
type Judged = record<source: string, uri: string, bytes: int, lang: string, es: int, sample: string>
type Item = record<group: string, bytes: int, lang: string>
type Row = record<group: string, docs: int, mb: float, spanish: int, mixed: int, lean: int>
type CodeRow = record<uri: string, es: int, en: int>

export type Docs = list<Doc>
export type JudgedDocs = list<Judged>
export type Items = list<Item>
export type Rows = list<Row>
export type CodeRows = list<CodeRow>

const ES: WordPattern = '\b(que|del|las|los|para|con|por|una|como|mas|más|pero|sus|cuando|muy|sin|sobre|también|hasta|hay|donde|desde|durante|todos|contra|otros|ese|eso|este|esto|antes|algunos|unos|otro|otra|tanto|esa|estos|mucho|nada|muchos|cual|poco|algo|esta|cómo|qué|será|sera|fueron|tiene|tienen|puede|pueden|debe|deben|cada|entre|hacia|según|segun|así|asi|entonces|porque|aunque|luego|siempre|nunca|aquí|aqui)\b'

const EN: WordPattern = '\b(the|and|for|with|that|this|from|are|not|you|have|has|was|were|will|which|their|would|about|there|when|what|where|then|them|these|those|can|into|only|also|other|than|your|should|because|each|such|some|more|most|over|under|after|before|between|through|does|been|being)\b'

# The verdict for each value of the key: the four flags (es >= 8, es >= 3,
# en >= 3, es > en) read as one binary number. A table, not a chain of else-if.
const VERDICT: VerdictTable = ['noprose' 'noprose' 'english' 'english' 'english' 'lean' 'english' 'lean' 'mixed' 'spanish' 'mixed' 'spanish' 'mixed' 'spanish' 'mixed' 'spanish']

const HOME: HomePrefix = '/Users/lattenero/Projects/'

def count [text: TextArg, pattern: PatternArg]: nothing -> Count {
  ($text | split row -r $pattern | length) - 1
}

def language [sample: SampleText, short: ShortFlag]: nothing -> LangName {
  let low: TextArg = ($sample | str lowercase)
  let es: Count = (count $low $ES)
  let en: Count = (count $low $EN)
  # A document needs eight Spanish stopwords to count; a one-line memory (short) needs one.
  let heavy: Count = (if $short { 1 } else { 8 })
  let some: Count = (if $short { 1 } else { 3 })
  let floor: Count = (if $short { 1 } else { 3 })
  let flags: Flags = [($es >= $heavy) ($es >= $some) ($en >= $floor) ($es > $en)]
  let bits: Bits = ($flags | into int | reduce --fold 0 {|bit, acc| ($acc * 2) + $bit })
  $VERDICT | get $bits
}

def cut [text: TextArg, cap: CapCount]: nothing -> TextArg {
  if ($text | str length) > $cap { $text | str substring 0..($cap - 1) } else { $text }
}

def area-of [uri: UriText]: nothing -> AreaText {
  let parts: PathParts = ($uri | str replace -a $HOME '' | split row /)
  $parts | first 3 | str join '/'
}

def extension-of [uri: UriText]: nothing -> ExtName {
  let ext: MaybeExt = ($uri | path parse | get extension?)
  if ($ext | is-empty) { 'none' } else { $ext }
}

const CODE: CodeExts = ['kt' 'kts' 'java' 'py' 'nu' 'ts' 'sh']

def comment-part [sample: SampleText]: nothing -> CommentText {
  $sample | lines | where {|l|
    let t: LineText = ($l | str trim)
    ($t | str starts-with '//') or ($t | str starts-with '*') or ($t | str starts-with '/*') or ($t | str starts-with '#')
  } | str join "\n"
}

# The Spanish that sits inside comment lines of a code file: tells a Spanish
# comment (to translate) from a Spanish string literal (the bot's own words).
def code-report [judged: JudgedDocs]: nothing -> CodeRows {
  $judged | where {|j| ($j.lang in ['mixed' 'lean']) and ((extension-of $j.uri) in $CODE) } | each {|j|
    let low: CommentText = (comment-part $j.sample | str lowercase)
    {uri: (cut ($j.uri | str replace -a $HOME '') 100), es: (count $low $ES), en: (count $low $EN)}
  } | where {|r| $r.es > 0 } | sort-by es --reverse
}

def foreign [row: Row]: nothing -> Flag {
  ($row.spanish + $row.mixed + $row.lean) > 0
}

def tally [items: Items]: nothing -> Rows {
  $items | group-by --to-table group | each {|g|
    let mine: Items = $g.items
    let size: Count = ($mine | length)
    let bytes: Count = ($mine | get bytes | math sum)
    let es: Items = ($mine | where lang == 'spanish')
    let both: Items = ($mine | where lang == 'mixed')
    let few: Items = ($mine | where lang == 'lean')
    let mb: MbValue = ($bytes | into float) / 1048576.0 | math round --precision 1
    {group: (cut $g.group 70), docs: $size, mb: $mb, spanish: ($es | length), mixed: ($both | length), lean: ($few | length)}
  } | sort-by docs --reverse
}

# The gate itself, extracted so main carries no if inside an if.
def run-check [judged: JudgedDocs, memories: Flag]: nothing -> nothing {
  const PROSE: ProseExts = ['md' 'txt' 'adoc' 'rst']
  let proseMix: JudgedDocs = ($judged | where {|j| ($j.lang == 'mixed') and ((extension-of $j.uri) in $PROSE) })
  # In memories mode a row quoting a Spanish product label (a button, a
  # command, a WhatsApp fragment) stays English: the gate only cuts Spanish
  # PROSE, which means the document floor's eight stopwords.
  let spanishProse: JudgedDocs = ($judged | where {|j|
    if $memories { $j.es >= 8 } else { $j.lang == 'spanish' }
  })
  let failed: JudgedDocs = ($spanishProse | append $proseMix)
  if ($failed | is-not-empty) {
    print ($"ENGLISH CHECK: FAIL - ($failed | length) documents break ADR-009:")
    $failed | each {|j| print $"  ($j.lang)  ($j.uri)" }
    exit 1
  }
  print 'ENGLISH CHECK: PASS - the store reads English.'
}

def main [docs: DocsFile, --out: OutFile = '/tmp/rag-non-english.tsv', --check, --memories]: nothing -> nothing {
  # record-lines is the honest parse: a garbage or half-written export line
  # drops instead of crashing the gate on the Doc annotation (the measured
  # trufflehog/ledger trap; the record filter is the honesty).
  let judged: JudgedDocs = (record-lines (open --raw $docs) | each {|d|
    let low: TextArg = ($d.sample | str lowercase)
    {source: $d.source, uri: $d.uri, bytes: $d.bytes, lang: (language $d.sample $memories), es: (count $low $ES), sample: $d.sample}
  })
  let bySource: Items = ($judged | each {|j| {group: $j.source, bytes: $j.bytes, lang: $j.lang} })
  let byArea: Items = ($judged | each {|j| {group: (area-of $j.uri), bytes: $j.bytes, lang: $j.lang} })
  let byExtension: Items = ($judged | each {|j| {group: (extension-of $j.uri), bytes: $j.bytes, lang: $j.lang} })
  print '=== by source'
  print (tally $bySource)
  print '=== by area — only the areas holding something that is not English'
  print (tally $byArea | where {|r| foreign $r })
  print '=== by extension — the same filter'
  print (tally $byExtension | where {|r| foreign $r })
  print '=== Spanish inside comment lines — the code files above'
  print (code-report $judged | take 80)
  let listed: JudgedDocs = ($judged | where lang in ['spanish' 'mixed' 'lean'])
  let linesOut: LinesOut = ($listed | each {|j| $"($j.lang)\t($j.uri)" })
  ($linesOut | str join "\n") | save --force $out
  let es: Count = ($judged | where lang == 'spanish' | length)
  let both: Count = ($judged | where lang == 'mixed' | length)
  let few: Count = ($judged | where lang == 'lean' | length)
  let none: Count = ($judged | where lang == 'noprose' | length)
  let total: Count = ($judged | length)
  let plain: Count = ($total - $es - $both - $few - $none)
  print ($"($total) documents: spanish ($es), mixed ($both), lean ($few), english ($plain), noprose ($none). The non-English ones are listed in ($out).")
  if $check {
    run-check $judged $memories
  }
}
