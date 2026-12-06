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
