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
    {id: 'weak-any', severity: 'high', pattern: '\bany\b', disposition: 'generic-elimination', applies: 'all'}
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
    let chars: list<SourceLine> = ($line | split chars)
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

export def findings-of [path: SourcePath, source: SourceText]: nothing -> list<NuFinding> {
    code-lines $source
    | each {|row| line-findings $path $row}
    | flatten
}

export def count-by [findings: list<NuFinding>, rule: RuleId]: nothing -> FindingCount {
    ($findings | where {|f| $f.rule == $rule} | length)
}
