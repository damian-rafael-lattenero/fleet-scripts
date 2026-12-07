# newscript-units.nu — the stamp's pure half: the verb-name grammar and the
# exact text a new script lands with. The write path stays in newscript's e2e
# test; nothing here touches the filesystem.
# covers: /Users/lattenero/Scripts/scripts/newscript.nu
# kind: unit
use std/assert
use ../../scripts/newscript.nu [valid-name? stamp-text]

type VerbName = string
type VerbNames = list<VerbName>
type StampText = string
type StampLines = list<StampText>

# 1. the grammar: the verb is lowercase kebab-case, nothing else.
let good: VerbNames = ['demo-verb' 'a' 'a1-b2' 'new-script']
assert equal ($good | all {|n| valid-name? $n }) true 'kebab-case names pass'
let bad: VerbNames = ['Demo Verb' 'demo_verb' 'demo.verb' 'demo/verb' 'verbé' 'Demo']
assert equal ($bad | all {|n| not (valid-name? $n) }) true 'spaces, underscores, dots, slashes, accents and capitals refuse'

# 2. the stamp: the house shape, line by line. Eight lines: shebang, header,
# rule, two notes, the typed main and its two lines.
let text: StampText = (stamp-text 'demo-verb')
let lines: StampLines = ($text | lines)
assert equal ($lines | length) 8 'the stamp is exactly the eight house lines'
assert equal ($lines | first) '#!/opt/homebrew/bin/nu' 'the shebang opens the file'
assert ($lines.1 | str contains 'demo-verb.nu — WHAT IT DOES') 'the header names the verb and its job'
assert equal ($lines.2) '#'
assert equal ($lines.3 | str starts-with '# The pure half') true
assert equal ($lines | where {|l| $l == 'def main []: nothing -> nothing {'} | length) 1 'exactly one typed main'
assert equal ($lines | last) '}' 'the main closes the file'

# 3. the stamp is the requested verb's, deterministically — no stale header.
let other: StampText = (stamp-text 'other-verb')
assert ($other | str contains '# other-verb.nu —') 'the header follows the name'
assert equal (stamp-text 'demo-verb') $text 'the same verb stamps the same text'

print 'scripts/newscript ok — the name grammar and the eight-line stamp'
