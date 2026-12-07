# nu-code-laws.nu — the scanner's laws: comments and strings are masked,
# named aliases are exempt from the inline-shape rules but not from weak or
# nested-alias rules, and every mechanical debt family is counted.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/nu-code-laws.nu *

export type MaskedLine = string
export type FixtureSource = string
export type Findings = list<NuFinding>

# 1. masking: a comment and a quoted payload never contribute a finding, while
# the code around them stays visible.
let masked: MaskedLine = (mask-line 'print "any mut record" # any mut record')
assert (not ($masked | str contains 'any')) 'string and comment contents are masked'
assert (not ($masked | str contains 'mut')) 'comment mut is masked'
assert ($masked | str contains 'print') 'code outside the string stays visible'
let escaped: MaskedLine = (mask-line 'print "a \" any"')
assert (not ($escaped | str contains 'any')) 'an escaped quote does not reopen code'
let rawString: MaskedLine = (mask-line "let y = r#'any mut'#")
assert (not ($rawString | str contains 'any')) 'a single-line raw string is masked'
let hashInString: MaskedLine = (mask-line 'let x = "# not a comment"')
assert (not ($hashInString | str contains '#')) 'hash inside a string is masked'

# 2. the fixture source: every family once, plus decoys that must stay silent.
let source: FixtureSource = ([
    'let value: any = read'
    'let shape: record = {a: 1}'
    'type Shape = record<a: int>'
    'type Bad = any'
    'type Nested = record<data: record<a: int>>'
    'type Rows = list<record<a: int>>'
    'mut total = 0'
    '$total = $total + 1'
    'for x in [1 2] { print $x }'
    '# any mut record in a comment'
    "print 'any mut record in a string'"
    'let r: record<a: int> = {a: 1}'
    '$xs | any {|x| $x > 0}'
] | str join (char nl))
let hits: Findings = (findings-of '/x/a.nu' $source)
assert equal (count-by $hits 'weak-any') 2 'two executable any occurrences'
assert equal (count-by $hits 'record-bare') 1 'one bare record annotation'
assert equal (count-by $hits 'record-inline') 1 'one inline record annotation'
assert equal (count-by $hits 'alias-weak') 1 'one weak alias definition'
assert equal (count-by $hits 'alias-nested') 1 'one nested record alias'
assert equal (count-by $hits 'alias-list-record') 1 'one list-of-record alias'
assert equal (count-by $hits 'mutation') 1 'one mut declaration'
assert equal (count-by $hits 'reassignment') 1 'one scalar reassignment'
assert equal (count-by $hits 'for-loop') 1 'one imperative for'

# 3. the named alias is the fix: line 3 must not appear under the inline rules.
let shapeHits: Findings = ($hits | where {|f| $f.line == 3})
assert equal ($shapeHits | length) 0 'a named record alias is not inline debt'

# 4. decoys: the comment and the quoted string carry no structural finding.
let decoys: Findings = ($hits | where {|f| ($f.line == 10) or ($f.line == 11)})
assert equal ($decoys | length) 0 'comment and string decoys are silent'

# 5. every finding is a flat row with a stable disposition.
assert equal (($hits | first).path) '/x/a.nu'
assert equal (($hits | where {|f| $f.rule == 'mutation'} | first).disposition) 'purity'
assert equal (($hits | where {|f| $f.rule == 'weak-any'} | first).disposition) 'generic-elimination'

# 6. purity classification: only a file that opts in is checked, and every def
# needs the adjacent marker that says what it denotes.
let puritySource: FixtureSource = ([
    '# purity: strict'
    'def open-one []: nothing -> nothing { }'
    '# pure'
    'def pure-one [x: int]: nothing -> int { $x }'
    '# effect: filesystem — reads a file'
    'def edge-one [p: string]: nothing -> nothing { }'
] | str join (char nl))
let purityHits: Findings = (findings-of '/x/p.nu' $puritySource)
assert equal (count-by $purityHits 'purity-unclassified') 1 'one unclassified def'
assert equal (($purityHits | where {|f| $f.rule == 'purity-unclassified'} | first).line) 2 'the marker names the def line'
let plain: Findings = (findings-of '/x/p.nu' 'def open-one []: nothing -> nothing { }')
assert equal (count-by $plain 'purity-unclassified') 0 'a file without the opt-in is not purity-checked'

# 7. the boundary exemption: the gate's sanctioned untrusted-data entry is not
# debt, while an executable weak binding stays flagged even under a boundary
# comment.
let boundarySource: FixtureSource = ([
    '# boundary: one untrusted payload from an external process'
    'type Payload = any'
    'def use-it [p: Payload]: nothing -> nothing { }'
] | str join (char nl))
let boundaryHits: Findings = (findings-of '/x/b.nu' $boundarySource)
assert equal (count-by $boundaryHits 'weak-any') 0 'a boundary alias is exempt'
assert equal (count-by $boundaryHits 'alias-weak') 0 'the alias rule agrees with the gate'
let executableWeak: FixtureSource = ([
    '# boundary: irrelevant above a binding'
    'let x: any = 1'
] | str join (char nl))
let executableHits: Findings = (findings-of '/x/b.nu' $executableWeak)
assert equal (count-by $executableHits 'weak-any') 1 'an executable any is never exempt'

print 'lib/nu-code-laws ok — masking, alias exemptions, purity classification and every debt family hold'
