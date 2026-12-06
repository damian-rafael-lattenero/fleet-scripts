# nu-code-laws.nu — the pure scanner for the Nushell modernization backlog.
#
# Denotation: this module denotes «the mechanical findings in one source
# text» — line in, tagged finding rows out, with no filesystem, git, clock or
# process effect. The hook and the audit consume the same rule table, so the
# report and the gate cannot drift.
#
# Scope of the guarantee: the line lexer masks comments and quoted string
# contents, and handles backslash escapes in double quotes. Nushell raw
# strings and interpolated code inside $"..." are not yet parsed; those are
# documented Phase 1 gaps and never silently claimed clean.

export type SourcePath = string
export type SourceText = string
export type SourceLine = string
export type LineNumber = int
export type RuleId = string
export type Severity = string
export type Disposition = string
export type Pattern = string
export type AppliesTo = string
export type Snippet = string
export type FindingCount = int

export type NuFinding = record<path: SourcePath, line: LineNumber, rule: RuleId, severity: Severity, text: Snippet, disposition: Disposition>
export type CodeLine = record<line: LineNumber, raw: SourceLine, masked: SourceLine>
export type MaskState = record<quote: string, escaped: bool, out: SourceLine>
export type Rule = record<id: RuleId, severity: Severity, pattern: Pattern, disposition: Disposition, applies: AppliesTo>

# A line-level rule table. `applies` is 'all' or 'non-alias': a named alias
# definition is the FIX for an inline shape, so the record-inline rules skip
# those lines while weak/nested alias rules still inspect them.
export const RULES: list<Rule> = [
    {id: 'weak-any', severity: 'high', pattern: '(:|->|=|<)\s*any\b', disposition: 'generic-elimination', applies: 'all'}
    {id: 'record-inline', severity: 'high', pattern: '(->|:)\s*(record|table)\s*<|\blist\s*<\s*record\s*<', disposition: 'design-review', applies: 'non-alias'}
    {id: 'record-bare', severity: 'high', pattern: '(->|:)\s*(record|table|list)\b(?!\s*<)', disposition: 'design-review', applies: 'non-alias'}
    {id: 'alias-weak', severity: 'high', pattern: '^\s*(export\s+)?type\s+\w+\s*=\s*(any|record|table|list)\s*$', disposition: 'design-review', applies: 'all'}
    {id: 'alias-nested', severity: 'high', pattern: '^\s*(export\s+)?type\s+.*\brecord\s*<.*\brecord\s*<', disposition: 'design-review', applies: 'all'}
    {id: 'alias-list-record', severity: 'high', pattern: '^\s*(export\s+)?type\s+.*\blist\s*<\s*record\s*<', disposition: 'design-review', applies: 'all'}
    {id: 'mutation', severity: 'medium', pattern: '^\s*mut\s+', disposition: 'purity', applies: 'all'}
    {id: 'reassignment', severity: 'medium', pattern: '^\s*\$[\w.-]+\s*=\s', disposition: 'purity', applies: 'all'}
    {id: 'for-loop', severity: 'medium', pattern: '^\s*for\s+', disposition: 'purity', applies: 'all'}
    {id: 'polling', severity: 'medium', pattern: '^\s*(while|loop)\b', disposition: 'reactive', applies: 'all'}
    {id: 'sleep', severity: 'medium', pattern: '(^|[|;]\s*)sleep\s', disposition: 'reactive', applies: 'all'}
    {id: 'ambient-effect', severity: 'low', pattern: '(^|[|(;]\s*)(date\s+now|random\s+(int|uuid)|http\s+(get|post|put|patch|delete)|save\s|open\s|mkdir\s|rm\s|mv\s|cp\s|job\s+(spawn|send|recv|kill)|watch\s|print\s)(?=\s|$|\()', disposition: 'effects', applies: 'all'}
    {id: 'error-throw', severity: 'low', pattern: '\berror\s+make\b', disposition: 'edge-review', applies: 'all'}
    {id: 'process-exit', severity: 'low', pattern: '^\s*exit\s+[0-9]+|;\s*exit\s+[0-9]+', disposition: 'edge-review', applies: 'all'}
]

def mask-step [c: SourceLine, state: MaskState]: nothing -> MaskState {
    if $state.quote == 'comment' {
        return {quote: 'comment', escaped: false, out: ($state.out + ' ')}
    }
    if $state.escaped {
        return {quote: $state.quote, escaped: false, out: ($state.out + ' ')}
    }
    if ($state.quote == '"') and ($c == '\') {
        return {quote: $state.quote, escaped: true, out: ($state.out + ' ')}
    }
    if ($state.quote != '') and ($c == $state.quote) {
        return {quote: '', escaped: false, out: ($state.out + $c)}
    }
    if $state.quote != '' {
        return {quote: $state.quote, escaped: false, out: ($state.out + ' ')}
    }
    if ($c in ["'" '"' '`']) {
        return {quote: $c, escaped: false, out: ($state.out + $c)}
    }
    if $c == '#' {
        return {quote: 'comment', escaped: false, out: ($state.out + ' ')}
    }
    {quote: '', escaped: false, out: ($state.out + $c)}
}

# Mask comments and quoted contents while keeping columns: a finding's text is
# still the raw line, but no word inside a string or comment triggers a rule.
export def mask-line [line: SourceLine]: nothing -> SourceLine {
    # Raw strings are literal even when they contain quote characters. Mask a
    # single-line raw payload first; multi-line raw strings remain a stated
    # Phase 1 limit.
    let noRaw: SourceLine = ($line | str replace --regex "r#+['\"][^'\"]*['\"]#+" ' ')
    let chars: list<SourceLine> = ($noRaw | split chars)
    let state: MaskState = ($chars | reduce --fold {quote: '', escaped: false, out: ''} {|c, acc| mask-step $c $acc})
    $state.out
}

export def code-lines [source: SourceText]: nothing -> list<CodeLine> {
    $source
    | lines
    | enumerate
    | each {|row| {
        line: ($row.index + 1)
        raw: $row.item
        masked: (mask-line $row.item)
    }}
}

def alias-line? [masked: SourceLine]: nothing -> bool {
    let t: SourceLine = ($masked | str trim)
    (($t | str starts-with 'type ') or ($t | str starts-with 'export type '))
}

def rule-applies [rule: Rule, causalLine: bool]: nothing -> bool {
    if $rule.applies == 'all' { return true }
    not $causalLine
}

def line-findings [path: SourcePath, row: CodeLine]: nothing -> list<NuFinding> {
    let causal: bool = (alias-line? $row.masked)
    $RULES
    | where {|rule| rule-applies $rule $causal}
    | each {|rule|
        let hits: FindingCount = ($row.masked | parse -r $rule.pattern | length)
        if $hits == 0 {
            []
        } else {
            [{
                path: $path
                line: $row.line
                rule: $rule.id
                severity: $rule.severity
                text: ($row.raw | str trim | str substring 0..160)
                disposition: $rule.disposition
            }]
        }
    }
    | flatten
}

def marker-line? [line: SourceLine, marker: string]: nothing -> bool {
    (($line | str trim) == $marker)
}

def purity-mode? [source: SourceText]: nothing -> bool {
    $source | lines | any {|line| marker-line? $line '# purity: strict'}
}

def classified? [lines: list<SourceLine>, index: LineNumber]: nothing -> bool {
    if $index <= 0 { return false }
    let prior: SourceLine = (($lines | get ($index - 1)) | str trim)
    (($prior | str starts-with '# pure') or ($prior | str starts-with '# effect:'))
}

# Report-only purity classification: in a `# purity: strict` file every def
# must carry the adjacent marker that says what it denotes. Body effects are a
# later, syntactic pass; this rung catches the unclassified definition.
def purity-findings [path: SourcePath, source: SourceText]: nothing -> list<NuFinding> {
    if not (purity-mode? $source) { return [] }
    let lines: list<SourceLine> = ($source | lines)
    $lines
    | enumerate
    | each {|row|
        let line: SourceLine = ($row.item | str trim)
        if not ($line =~ '^(export\s+)?def\s') { return [] }
        if (classified? $lines $row.index) { return [] }
        [{
            path: $path
            line: ($row.index + 1)
            rule: 'purity-unclassified'
            severity: 'high'
            text: ($row.item | str trim | str substring 0..160)
            disposition: 'purity'
        }]
    }
    | flatten
}

def boundary-line? [lines: list<SourceLine>, line: LineNumber]: nothing -> bool {
    if $line <= 1 { return false }
    let prior: SourceLine = ($lines | get ($line - 2) | str trim)
    ($prior | str starts-with '# boundary:')
}

# The hook already treats `# boundary: reason` + `type Payload = any` as the
# ONE sanctioned entry for untrusted data; the scanner must agree, or the
# backlog reports the gate's accepted mechanism as debt.
def boundary-finding? [lines: list<SourceLine>, f: NuFinding]: nothing -> bool {
    if not (($f.rule == 'weak-any') or ($f.rule == 'alias-weak')) { return false }
    let raw: SourceLine = (($lines | get ($f.line - 1)) | str trim)
    let isAlias: bool = (($raw | str starts-with 'type ') or ($raw | str starts-with 'export type '))
    $isAlias and (boundary-line? $lines $f.line)
}

export def findings-of [path: SourcePath, source: SourceText]: nothing -> list<NuFinding> {
    let lines: list<SourceLine> = ($source | lines)
    let raw: list<NuFinding> = ((code-lines $source | each {|row| line-findings $path $row} | flatten) ++ (purity-findings $path $source))
    $raw | where {|f| not (boundary-finding? $lines $f) }
}

export def count-by [findings: list<NuFinding>, rule: RuleId]: nothing -> FindingCount {
    ($findings | where {|f| $f.rule == $rule} | length)
}
