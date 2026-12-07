#!/opt/homebrew/bin/nu
# rag-english-check.nu — the inventory classifies the store's export by its
# stopwords (spanish / mixed / lean / english / noprose), and --check is the
# ADR-009 gate: exit 1 on a `spanish` document or a `mixed` PROSE file, never
# on a code file's stray Spanish comment. The child runs under `complete` so
# its exit code and output are values, never inherited streams.
# covers: /Users/lattenero/Scripts/scripts/rag-english-check.nu
# kind: e2e

type ScriptPath = string
type FixturePath = string
type RowText = string
type Rows = list<RowText>
type UriText = string
type SampleText = string
type Text = string
type Cond = bool
type Message = string
type ShellRun = record<exit_code: int, stdout: string, stderr: string>

const SCRIPT: ScriptPath = '/Users/lattenero/Scripts/scripts/rag-english-check.nu'
const FIXTURE: FixturePath = '/tmp/rag-english-check-fixture.jsonl'

# One row of the fixture, as the export line the script reads.
def row [uri: UriText, sample: SampleText]: nothing -> RowText {
  {id: 1, source: 'fixture', uri: $uri, bytes: ($sample | str length), sample: $sample} | to json -r
}

const ES_TEXT: SampleText = 'qué es este documento y por qué las cosas que tiene no están aquí del resto para con una como más pero muy sin sobre también hasta todos'
const EN_TEXT: SampleText = 'the quick brown agent writes documents about types and functions because that is what this store keeps under its source trees for every row'
const MIXED_TEXT: SampleText = 'este documento mezcla los dos idiomas del store que con una como más pero muy sin sobre también the and for with that this from are not you have has was were will which their would'

def write-fixture [rows: Rows]: nothing -> nothing {
  $rows | str join "\n" | save --force $FIXTURE
}

def main []: nothing -> nothing {
  # The fixture: one row per verdict the gate cares about.
  write-fixture [
    (row '/x/kb/docs/en.md' $EN_TEXT)
    (row '/x/kb/docs/es.md' $ES_TEXT)
    (row '/x/kb/docs/mixed.md' $MIXED_TEXT)
    (row '/x/kb/src/Mixed.kt' $MIXED_TEXT)
    (row '/x/kb/config.json' '{"a": 1}')
  ]

  # Report mode: the summary line names all the verdicts.
  let report: Text = (nu $SCRIPT $FIXTURE --out /tmp/rag-english-check-out.tsv | complete | get stdout)
  let summary: Text = ($report | lines | where {|l| $l =~ 'documents: spanish' } | first)
  assert ($summary =~ 'spanish 1') 'exactly one spanish document'
  assert ($summary =~ 'mixed 2') 'two mixed documents (the md and the kt)'
  assert ($summary =~ 'english 1') 'one english document'
  assert ($summary =~ 'noprose 1') 'one noprose document'

  # Check mode: the spanish md fails the gate.
  let red: ShellRun = (nu $SCRIPT $FIXTURE --check --out /tmp/rag-english-check-out.tsv | complete)
  assert ($red.exit_code == 1) 'check exits 1 on a spanish document'
  assert ($red.stdout =~ 'ENGLISH CHECK: FAIL') 'the failure names the law'

  # Only a code file carrying Spanish: the gate passes.
  write-fixture [
    (row '/x/kb/docs/en.md' $EN_TEXT)
    (row '/x/kb/src/Mixed.kt' $MIXED_TEXT)
    (row '/x/kb/config.json' '{"a": 1}')
  ]
  let green: ShellRun = (nu $SCRIPT $FIXTURE --check --out /tmp/rag-english-check-out.tsv | complete)
  assert ($green.exit_code == 0) 'check exits 0 when only a code file carries Spanish'
  assert ($green.stdout =~ 'ENGLISH CHECK: PASS') 'the pass says the store reads English'

  # Memories mode: an English row quoting a Spanish label passes; a Spanish
  # prose memory (eight stopwords) fails.
  write-fixture [
    (row 'mem/1' 'The user asks for the events button and its label reads eventos-del-ano in the product; the row itself is English prose.')
    (row 'mem/2' 'qué es este registro del store que tiene las palabras muy comunes que del las los para con una como más pero muy sin sobre también')
  ]
  let memRed: ShellRun = (nu $SCRIPT $FIXTURE --memories --check --out /tmp/rag-english-check-out.tsv | complete)
  assert ($memRed.exit_code == 1) 'memories mode fails a Spanish prose memory'
  write-fixture [(row 'mem/1' 'The user asks for the events button and its label reads eventos-del-ano in the product; the row itself is English prose.')]
  let memGreen: ShellRun = (nu $SCRIPT $FIXTURE --memories --check --out /tmp/rag-english-check-out.tsv | complete)
  assert ($memGreen.exit_code == 0) 'memories mode passes an English row quoting a Spanish label'

  print 'rag-english-check: all verdicts and both gate outcomes verified.'
}

# The tiny assertion the scripts tests share.
def assert [cond: Cond, msg: Message]: nothing -> nothing {
  if not $cond { print $"FAIL: ($msg)"; exit 1 }
}
