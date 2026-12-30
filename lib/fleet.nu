# fleet.nu core — THE hub's verb table, pure: the caller hands in the file
# list (the script globs scripts/*.nu at its edge), so every def here answers
# from its arguments alone.
#
# aliases: strict
# purity: strict
#
# One Command per verb. Discovery is the file list itself (verb = file stem,
# 27/11: the deploy wrappers renamed to their verbs, the alias twins dead —
# one name per command, no row twice); the only explicit row is healthcheck,
# which lives outside the hub, in the skills tree.
#
# resolve is TOTAL: it answers 0 or 1 row. The decision to refuse an unknown
# verb belongs to the edge (main), never to the table.

export type Verb = string
export type ScriptPath = string
export type ScriptPaths = list<ScriptPath>
export type KindText = string
export type Text = string
export type Texts = list<Text>
export type Flag = bool
export type Depth = int
export type Index = int
export type Indexes = list<Index>
export type QuoteChar = string
export type DeclText = string
export type ParamText = string
export type ParamLabel = string
export type ParamLabels = list<ParamLabel>
export type ArgumentsText = string
export type DescriptionText = string
export type SourceText = string
export type Lines = list<Text>

export type Command = record<verb: Verb, script: ScriptPath, kind: KindText>
export type Commands = list<Command>

# healthcheck is the fleet-healthcheck skill's script (the 11-leg battery the
# phone's /fleet_healthcheck also runs) — one copy, not a second script.
# pure
export def aliases [healthcheck: ScriptPath]: nothing -> Commands {
    [
        {verb: 'healthcheck', script: $healthcheck, kind: 'alias'}
    ]
}

# The door itself is not a verb.
# pure
export def verbs [files: ScriptPaths]: nothing -> Commands {
    $files
    | where {|p| ($p | path basename) != 'fleet.nu'}
    | each {|p| {verb: ($p | path parse | get stem), script: $p, kind: 'script'}}
}

# pure
export def verb-table [alias_rows: Commands, file_rows: Commands]: nothing -> Commands {
    ($alias_rows | append $file_rows | sort-by verb)
}

# pure
export def resolve [verb: Verb, table: Commands]: nothing -> Commands {
    $table | where {|c| $c.verb == $verb}
}

# ── the listing: what a verb TAKES and WHAT IT IS ─────────────────────────
# Both answers come from the script's own SOURCE TEXT (string in, string out):
# the table is generated from the file that runs, so there is no hand-kept
# argument list to drift from the signature.

export type Param = record<depth: Depth, quote: QuoteChar, parts: Texts, cur: Text>
export type Scan = record<depth: Depth, quote: QuoteChar, out: Text, done: Flag>

# pure
def in-quote [c: Text, acc: Scan]: nothing -> Scan {
    if $c == $acc.quote { return {depth: $acc.depth, quote: '', out: ($acc.out + $c), done: false} }
    {depth: $acc.depth, quote: $acc.quote, out: ($acc.out + $c), done: false}
}

# The `[` of the bracket scan: the OUTER bracket is dropped, a nested one kept.
# pure
def scan-open [c: Text, acc: Scan]: nothing -> Scan {
    let out: Text = (if $acc.depth == 0 { '' } else { $acc.out + $c })
    {depth: ($acc.depth + 1), quote: '', out: $out, done: false}
}

# The `]` of the bracket scan: depth zero means the outer body closed.
# pure
def scan-close [c: Text, acc: Scan]: nothing -> Scan {
    let depth: Depth = ($acc.depth - 1)
    if $depth == 0 { return {depth: 0, quote: '', out: $acc.out, done: true} }
    {depth: $depth, quote: '', out: ($acc.out + $c), done: false}
}

# One character of the bracket scan: nested lists must not close the signature.
# pure
def scan-step [c: Text, acc: Scan]: nothing -> Scan {
    if $acc.done { return $acc }
    if ($acc.quote | is-not-empty) { return (in-quote $c $acc) }
    if ($c == "'" or $c == '"') { return {depth: $acc.depth, quote: $c, out: ($acc.out + $c), done: false} }
    if $c == '[' { return (scan-open $c $acc) }
    if $c == ']' { return (scan-close $c $acc) }
    if $acc.depth == 0 { return $acc }
    {depth: $acc.depth, quote: '', out: ($acc.out + $c), done: false}
}

# The text INSIDE the first [...] of the given source (the def main signature).
# pure
export def bracket-body [text: SourceText]: nothing -> Text {
    let scanned: Scan = ($text | split chars | reduce --fold {depth: 0, quote: '', out: '', done: false} {|c, acc| scan-step $c $acc})
    $scanned.out
}

# One character while the parameter scanner is inside a quoted default.
# pure
def quoted-param [c: Text, acc: Param]: nothing -> Param {
    if $c == $acc.quote { return {depth: $acc.depth, quote: '', parts: $acc.parts, cur: ($acc.cur + $c)} }
    {depth: $acc.depth, quote: $acc.quote, parts: $acc.parts, cur: ($acc.cur + $c)}
}

# pure
def param-step [c: Text, acc: Param]: nothing -> Param {
    if ($acc.quote | is-not-empty) { return (quoted-param $c $acc) }
    if ($c == "'" or $c == '"') { return {depth: $acc.depth, quote: $c, parts: $acc.parts, cur: ($acc.cur + $c)} }
    if ($c in ['<', '(', '[', '{']) { return {depth: ($acc.depth + 1), quote: '', parts: $acc.parts, cur: ($acc.cur + $c)} }
    if ($c in ['>', ')', ']', '}']) { return {depth: ($acc.depth - 1), quote: '', parts: $acc.parts, cur: ($acc.cur + $c)} }
    if ($c == ',' and $acc.depth == 0) { return {depth: 0, quote: '', parts: ($acc.parts | append ($acc.cur | str trim)), cur: ''} }
    if ($c == (char nl) and $acc.depth == 0) { return {depth: 0, quote: '', parts: ($acc.parts | append ($acc.cur | str trim)), cur: ''} }
    {depth: $acc.depth, quote: '', parts: $acc.parts, cur: ($acc.cur + $c)}
}

# Split a signature body on its TOP-LEVEL commas (record<..>, list<..>,
# defaults and quoted text never split).
# pure
export def split-params [body: SourceText]: nothing -> Texts {
    let st: Param = ($body | split chars | reduce --fold {depth: 0, quote: '', parts: [], cur: ''} {|c, acc| param-step $c $acc})
    ($st.parts | append $st.cur | each {|p| $p | str trim} | where {|p| $p | is-not-empty})
}

# The short type of a declaration: `--k: int = 5` -> int, `--fix` -> ''.
# The type is the FIRST word after the colon, so a trailing default of any
# shape (`= 5`, `= ['a']`, `= "x"`) never leaks into the label.
# pure
def type-of [decl: DeclText]: nothing -> Text {
    if not ($decl | str contains ':') { return '' }
    let after: Text = ($decl | str replace --regex '^[^:]*:\s*' '')
    if ($after | is-empty) { return '' }
    ($after | split row ' ' | first | str trim)
}

# One parameter as the table shows it: flags keep their --name, positionals are
# quoted (optional in brackets, rest with the ...), and a typed one carries
# <type>.
# pure
export def render-param [token: ParamText]: nothing -> ParamLabel {
    let decl: ParamText = ($token | str replace --regex '\s+=' '' | str replace --regex '=.*$' '')
    let name: Text = (if ($decl | str contains ':') { $decl | str replace --regex ':.*$' '' } else { $decl })
    let ty: Text = (type-of $decl)
    let typed: Text = (if ($ty | is-empty) { '' } else { ' <' + $ty + '>' })
    if ($name | str starts-with '--') { return ($name + $typed) }
    if ($name | str starts-with '...') { return ($name + $typed) }
    if ($name | str ends-with '?') { return ('[' + ($name | str replace --regex '\?$' '') + ']' + $typed) }
    ('"' + $name + '"' + $typed)
}

# Every parameter of the script's `def main`, in order, as one line. The
# signature's own `# comments` are stripped FIRST: they carry apostrophes and
# parentheses that would poison the bracket/quote scan (measured 24/11 — the
# scan ran past the closing bracket and swallowed the whole file).
# pure
export def arguments-of [src: SourceText]: nothing -> ArgumentsText {
    let lines: Lines = ($src | lines)
    let hits: Indexes = ($lines | enumerate | where {|it| $it.item =~ 'def (--wrapped )?main\s*\['} | get index)
    if ($hits | is-empty) { return '-' }
    let head: Text = (
        $lines
        | skip ($hits | first)
        | each {|l| $l | str replace --regex '\s+#.*$' ''}
        | str join (char nl)
    )
    let open: Index = ($head | str index-of '[')
    if $open < 0 { return '-' }
    let body: Text = (bracket-body ($head | str substring $open..))
    let labels: ParamLabels = (split-params $body | each {|p| render-param $p} | where {|l| $l | is-not-empty})
    if ($labels | is-empty) { return '-' }
    ($labels | str join ' · ')
}

# The header's prose paragraph starting at line N: consecutive comment lines,
# joined (a description cut at the first line reads like a telegram —
# "the ergonomics layer over the" — so the whole paragraph rides). No clipping:
# `commands` shows full doc comments, and this table is its twin.
# pure
def paragraph [lines: Lines, start: Index]: nothing -> DescriptionText {
    let window: Lines = ($lines | skip $start | take 4)
    let parts: Texts = ($window | where {|l| $l | str starts-with '#'} | each {|l| $l | str replace --regex '^#+\s*' ''})
    let joined: DescriptionText = ($parts | str join ' ')
    ($joined | str replace --regex '^\S+\.nu [—-] ' '')
}

# The script's own one-liner: the header's `<name>.nu — ...` paragraph, or the
# first comment paragraph when the header does not use the convention.
# pure
export def description-of [src: SourceText]: nothing -> DescriptionText {
    let lines: Lines = ($src | lines)
    let tagged: Indexes = ($lines | enumerate | where {|it| $it.item =~ '^# \S+\.nu [—-] '} | get index)
    if not ($tagged | is-empty) {
        return (paragraph $lines ($tagged | first))
    }
    let plain: Indexes = ($lines | enumerate | where {|it| ($it.item | str starts-with '# ') and ($it.item | str length) > 3} | get index)
    if ($plain | is-empty) { return '-' }
    (paragraph $lines ($plain | first))
}

# ── the deterministic catalogue matcher: rows in, ranked rows out ─────────
export type Score = int
export type TopCount = int
export type Tokens = list<Text>
export type ClipText = Text
export type CatalogRow = record<name: Verb, kind: KindText, script: ScriptPath, arguments: ArgumentsText, description: DescriptionText>
export type CatalogRows = list<CatalogRow>
export type MatchRow = record<name: Verb, kind: KindText, arguments: ArgumentsText, description: DescriptionText, score: Score, why: Text>
export type MatchRows = list<MatchRow>
export type TokenHit = record<score: Score, tag: Text>
export type MatchAcc = record<score: Score, tags: Tokens>

# Words that carry no signal: articles/prepositions, quantifiers/determiners
# and generic command verbs that appear in prompts without naming a verb.
const STOP_TOKENS: Texts = [
    the a an and or of to for in on at is are be do does did i you we my your
    it its this that with from by as if then than so no not can could should
    would will just now
    all any each every some more most other same current running
    fleet
    run find fix check test list show make get use new add create update delete
    file files script scripts tests
]

# pure: light singular fold — strip one trailing s from long tokens (guards: ss/us/is)
export def fold-of [token: Text]: nothing -> Text {
    if (($token | str length -g) < 5) { return $token }
    if (($token | str ends-with 'ss') or ($token | str ends-with 'us') or ($token | str ends-with 'is')) { return $token }
    if not ($token | str ends-with 's') { return $token }
    ($token | str substring 0..(($token | str length -g) - 2))
}

# pure: lowercase alphanumeric-hyphen words; 1-char words and stopwords dropped
export def words-of [text: Text]: nothing -> Tokens {
    $text
    | str lowercase
    | str replace --all --regex '[^a-z0-9-]+' ' '
    | split row ' '
    | where {|t| (($t | str length) >= 2) and (not ($t in $STOP_TOKENS)) }
    | uniq
    | sort
}

# pure: hyphen-aware folded token set for argument/description matching:
# `audit-then-clean` also yields `audit` and `clean`, `--dry-run` yields `dry`.
export def folded-tokens [text: Text]: nothing -> Tokens {
    let raw: Tokens = (words-of $text)
    let parts: Tokens = ($raw | each {|t| $t | split row '-' | where {|p| (($p | str length -g) >= 2) and (not ($p in $STOP_TOKENS)) } } | flatten)
    ($raw | append $parts | each {|t| fold-of $t} | uniq | sort)
}

# pure: the parts of a verb name (deploy-bot -> [bot, deploy]), folded
export def name-parts [name: Verb]: nothing -> Tokens {
    $name
    | str replace --all --regex '[^a-z0-9]+' ' '
    | split row ' '
    | where {|t| ($t | str length -g) >= 2 }
    | each {|t| fold-of $t}
    | uniq
    | sort
}

# pure: text clipped to width characters; the last char is an ellipsis when cut
export def clip [text: Text, width: TopCount]: nothing -> ClipText {
    if ($text | str length -g) <= $width { return $text }
    let cut: Text = ($text | str substring 0..($width - 2))
    $cut + '…'
}

# pure: one query word's contribution against one row
export def score-token [row: CatalogRow, token: Text, nameParts: Tokens, argTokens: Tokens, descTokens: Tokens]: nothing -> TokenHit {
    if $token == $row.name { return {score: 20, tag: ('name:' + $token)} }
    let folded: Text = (fold-of $token)
    if ($folded in $nameParts) { return {score: 10, tag: ('name:' + $folded)} }
    if (($folded | str length -g) >= 5) and ($row.name | str contains $folded) { return {score: 8, tag: ('name:' + $folded)} }
    if ($folded in $argTokens) { return {score: 2, tag: ('args:' + $folded)} }
    if ($folded in $descTokens) { return {score: 1, tag: ('desc:' + $folded)} }
    {score: 0, tag: ''}
}

# pure: one row's full match record for the query tokens (score 0 when nothing hit)
export def score-row [row: CatalogRow, query: Tokens]: nothing -> MatchRow {
    let nameParts: Tokens = (name-parts $row.name)
    let argTokens: Tokens = (folded-tokens $row.arguments)
    let descTokens: Tokens = (folded-tokens $row.description)
    let acc: MatchAcc = ($query | reduce --fold {score: 0, tags: []} {|token, a|
        let hit: TokenHit = (score-token $row $token $nameParts $argTokens $descTokens)
        let nextTags: Tokens = (if ($hit.tag | is-empty) { $a.tags } else { $a.tags | append $hit.tag })
        {score: ($a.score + $hit.score), tags: $nextTags}
    })
    {name: $row.name, kind: $row.kind, arguments: $row.arguments, description: $row.description, score: $acc.score, why: ($acc.tags | str join ' ')}
}

# pure: the ranked rows for a free-text query; deterministic order (score desc, name asc)
export def match-catalog [rows: CatalogRows, query: Text]: nothing -> MatchRows {
    let q: Tokens = (words-of $query)
    if ($q | is-empty) { return [] }
    let hits: MatchRows = ($rows | each {|r| score-row $r $q } | where {|m| $m.score > 0 })
    ($hits | sort-by name | sort-by {|m| 0 - $m.score})
}

# pure: the prompt-hook hint block; '' unless a strong match exists
export def hint-block [matches: MatchRows, limit: TopCount]: nothing -> Text {
    if $limit <= 0 { return '' }
    let strong: MatchRows = ($matches | where {|m| ($m.why | str contains 'name:') or ($m.score >= 8) } | first $limit)
    if ($strong | is-empty) { return '' }
    let body: Texts = ($strong | each {|m| ('• ' + $m.name + ' — ' + (clip $m.description 70)) })
    let lines: Texts = (['🎯 fleet verbs matching this prompt (deterministic token match — fleet <verb> --help for flags):'] | append $body | append 'run: fleet <verb> --help')
    ($lines | str join (char nl))
}

# pure: the session catalogue — one line per verb, name and clipped description
export def catalog-block [rows: CatalogRows]: nothing -> Text {
    $rows
    | sort-by name
    | each {|r| ($r.name + ' — ' + (clip $r.description 90)) }
    | str join (char nl)
}

# pure: existing verbs sharing a name part with the candidate (reuse gate)
export def near-verbs [rows: CatalogRows, verb: Verb]: nothing -> MatchRows {
    let parts: Tokens = (name-parts $verb)
    if ($parts | is-empty) { return [] }
    $rows
    | where {|r| $r.name != $verb }
    | each {|r|
        let shared: Tokens = (name-parts $r.name | where {|t| $t in $parts })
        {name: $r.name, kind: $r.kind, arguments: $r.arguments, description: $r.description, score: (($shared | length) * 10), why: ($shared | each {|t| 'name:' + $t } | str join ' ')}
    }
    | where {|m| $m.score > 0 }
    | sort-by name
    | sort-by {|m| 0 - $m.score}
}
