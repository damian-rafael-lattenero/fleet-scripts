# fleet.nu — the door's pure core: discovery (file list -> verbs), the one
# explicit alias row (healthcheck, which lives outside the hub), the union
# table and the TOTAL resolver. No filesystem here: the caller hands the file
# list in, so every case is a literal fixture.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/fleet.nu *

# 1. verbs: one row per file, verb = stem, and the door itself is not a verb.
let files: ScriptPaths = [
    "/hub/scripts/brain.nu"
    "/hub/scripts/deploy-bot.nu"
    "/hub/scripts/fleet.nu"
    "/hub/scripts/wt-done.nu"
]
let rows: Commands = (verbs $files)
assert equal ($rows | length) 3 "fleet.nu must not appear as a verb"
assert equal ($rows | get verb | sort) [brain deploy-bot wt-done]
assert equal ($rows | where {|r| $r.verb == 'brain'} | get 0.script) "/hub/scripts/brain.nu"

# 2. aliases: ONLY healthcheck (27/11: the deploy wrappers carry their verb
#    in the file name — one name per command, the alias twins are dead).
let a: Commands = (aliases "/skills/healthcheck.nu")
assert equal ($a | length) 1
assert equal ($a | where {|r| $r.verb == 'healthcheck'} | get 0.script) "/skills/healthcheck.nu"

# 3. verb-table: the union of both sources, sorted by verb (the listing order).
let t: Commands = (verb-table $a $rows)
assert equal ($t | length) 4
assert equal ($t | get verb) ($t | get verb | sort)
assert equal ($t | where {|r| $r.verb == 'brain'} | length) 1 "no verb may appear twice"

# 4. resolve is TOTAL: a hit answers exactly one row, a miss answers [] — the
#    refusal is the edge's decision, never the table's.
assert equal ((resolve "deploy-bot" $t) | get 0.script) "/hub/scripts/deploy-bot.nu"
assert equal ((resolve "brain" $t) | get 0.script) "/hub/scripts/brain.nu"
assert equal ((resolve "healthcheck" $t) | get 0.script) "/skills/healthcheck.nu"
assert equal (resolve "nope" $t) []

# 5. arguments-of: the SIGNATURE is the source. A multi-line signature with
#    flags, a defaulted flag, an optional positional and a rest parameter is
#    rendered compactly; the inline comments inside it never leak. The params
#    are newline-separated on purpose — the house style, and what the real
#    scripts (brain.nu, ram-clean.nu) do.
let src: SourceText = ([
    '#!/usr/bin/env nu'
    '# thing.nu — a thing that does the thing with the stuff and more words here'
    '# and the paragraph continues on this line.'
    'def main ['
    '    repo?: path                # where the thing lives (never checked)'
    '    --k: int = 5               # how many'
    '    --fix                     # bool flag, no type'
    '    ...extra: string'
    ']: nothing -> nothing {'
    '    print 1'
    '}'
] | str join (char nl))
assert equal (arguments-of $src) '[repo] <path> · --k <int> · --fix · ...extra <string>'
assert equal (description-of $src) 'a thing that does the thing with the stuff and more words here and the paragraph continues on this line.'
assert equal (arguments-of 'def main []: nothing -> nothing { }') '-'
assert equal (arguments-of 'print 1') '-'

# 6. split-params: a comma inside a record type never splits; the newline is a
#    separator too (that is how the house writes signatures).
assert equal (split-params 'a: int, b: record<x: int, y: int>, c: string') ['a: int' 'b: record<x: int, y: int>' 'c: string']
assert equal (split-params 'a: int, b: int') ['a: int' 'b: int']

# 7. render-param: each shape has one label, and a typed value carries <type>.
assert equal (render-param 'question?: string') '[question] <string>'
assert equal (render-param 'repo: path') '"repo" <path>'
assert equal (render-param '--k: int = 5') '--k <int>'
assert equal (render-param '--fix') '--fix'
assert equal (render-param '...scopes: string') '...scopes <string>'

# 8. description-of and arguments-of agree with the kind discipline: a script
#    row and an alias row are both complete Commands (the listing needs no
#    extra lookup).
assert equal ($a | get kind | uniq) ['alias']
assert equal ($rows | get kind | uniq) ['script']

# ── the deterministic catalogue matcher ────────────────────────────────────
let cat: CatalogRows = [
    {name: 'deploy-bot', kind: 'script', script: '/h/scripts/deploy-bot.nu', arguments: '-', description: 'the ZCode MIRROR bot ONLY: gradle build and restart'}
    {name: 'deploy-all', kind: 'script', script: '/h/scripts/deploy-all.nu', arguments: '--dry-run · --complete', description: 'THE one command: a PARALLEL WAVE of the four legs'}
    {name: 'healthcheck', kind: 'alias', script: '/skills/healthcheck.nu', arguments: '--fix', description: 'the fleet battery, one shot (read-only by default)'}
    {name: 'wt-done', kind: 'script', script: '/h/scripts/wt-done.nu', arguments: '"slug" <string>', description: 'audit-then-clean a merged worktree and its branch'}
]

# 9. words-of: lowercase words, 1-char and stopwords dropped, uniq sorted.
assert equal (words-of 'Deploy the BOT, now!') ['bot' 'deploy']
assert equal (words-of 'run fix check test the a') []
assert equal (words-of 'deploy-bot') ['deploy-bot']

# 10. match-catalog: deterministic lexical ranking; the verb name outranks a
#     description mention; ties break by name ascending.
let m1: MatchRows = (match-catalog $cat 'deploy bot')
assert equal ($m1 | get 0.name) 'deploy-bot'
assert equal ($m1 | get 0.score) 20
assert equal ($m1 | get 0.why) 'name:bot name:deploy'
assert equal (($m1 | get name) | length) 2
let m2: MatchRows = (match-catalog $cat 'deploy')
assert equal ($m2 | get name) ['deploy-all' 'deploy-bot']
let m3: MatchRows = (match-catalog $cat 'health')
assert equal ($m3 | get 0.name) 'healthcheck'
assert equal ($m3 | get 0.score) 8 'a name-substring match is a strong match'
assert equal ($m3 | get 0.why) 'name:health' 'the substring match carries the name evidence tag'
assert equal (match-catalog $cat 'zzzznothing') []

# 11. hint-block: '' without a strong match; capped, names the verb, silent on noise.
assert equal (hint-block [] 3) ''
assert equal (hint-block (match-catalog $cat 'nothing matches here') 3) ''
let hint: Text = (hint-block (match-catalog $cat 'deploy bot') 1)
assert ($hint | str contains '🎯 fleet verbs matching this prompt')
assert ($hint | str contains '• deploy-bot — ')
assert ($hint | str contains 'run: fleet <verb> --help')
assert equal (($hint | lines) | length) 3
let healthHint: Text = (hint-block (match-catalog $cat 'run a health check') 3)
assert ($healthHint | str contains '• healthcheck — ') 'a name-substring match reaches the strong hint band'

# 12. catalog-block: one line per row, sorted by name, long descriptions clipped.
let block: Text = (catalog-block $cat)
assert equal (($block | lines) | length) 4
assert ($block | str starts-with 'deploy-all — ')
let longRow: CatalogRow = {name: 'long', kind: 'script', script: '/h/long.nu', arguments: '-', description: ('x' | fill --width 120 --character 'x')}
let clipped: Text = (catalog-block [$longRow])
assert (($clipped | str length -g) <= 98) 'description is clipped near 90 chars plus the name prefix'
assert ($clipped | str ends-with '…')

# 13. near-verbs: name-part overlap only, the candidate excluded, deterministic.
let n1: MatchRows = (near-verbs $cat 'deploy-x')
assert equal ($n1 | get name) ['deploy-all' 'deploy-bot']
assert equal ($n1 | get 0.score) 10
assert equal (near-verbs $cat 'demo-verb') []
assert equal ((near-verbs $cat 'deploy-bot') | get name) ['deploy-all'] 'candidate never near-matches itself'

# 14. plural fold, hyphen parts and quantifier stopwords.
assert equal (fold-of 'worktrees') 'worktree'
assert equal (fold-of 'deploys') 'deploy'
assert equal (fold-of 'boards') 'board'
assert equal (fold-of 'turns') 'turn'
assert equal (fold-of 'status') 'status' 'us-ending words keep their s'
assert equal (fold-of 'boss') 'boss' 'ss-ending words keep their s'
assert equal (fold-of 'news') 'news' 'short tokens keep their s'
assert equal (words-of 'clean all the current worktrees') ['clean' 'worktrees'] 'quantifiers are stopwords; raw tokens stay'
assert equal (words-of 'fleet health check') ['health'] 'fleet and check are stopwords'
assert ('clean' in (folded-tokens 'audit-then-clean sweep')) 'a hyphen part joins the arg/desc token set'
assert ('dry' in (folded-tokens '--dry-run · --complete')) 'a flag hyphen part joins the arg token set'

# 15. the folded matcher on a wide fixture: plurals reach name parts and
#     quantifier noise never elects deploy-all.
let wide: CatalogRows = [
    {name: 'worktree-sweep', kind: 'script', script: '/h/worktree-sweep.nu', arguments: '--clean', description: 'the audit-then-clean sweep of stale branch candidates'}
    {name: 'deploy-stop', kind: 'script', script: '/h/deploy-stop.nu', arguments: '-', description: 'the escape hatch for a wedged deploy'}
    {name: 'deploy-all', kind: 'script', script: '/h/deploy-all.nu', arguments: '-', description: 'the one command: a parallel wave'}
]
let mp: MatchRows = (match-catalog $wide 'clean all the worktrees')
assert equal ($mp | get 0.name) 'worktree-sweep' 'worktrees folds to worktree and the desc adds clean'
assert equal ($mp | get 0.why) 'args:clean name:worktree'
assert not ('deploy-all' in ($mp | get name)) 'the quantifier all never elects deploy-all'
let mp2: MatchRows = (match-catalog $wide 'stop all the deploys')
assert equal ($mp2 | get 0.name) 'deploy-stop'
assert equal ($mp2 | get 0.why) 'name:deploy name:stop'
assert ((hint-block $mp2 3) | str contains '• deploy-stop — ')
let mp3: MatchRows = (match-catalog $wide 'Did it work?')
assert equal $mp3 [] 'a 4-letter generic word never substring-matches a longer name'
assert equal (hint-block $mp3 3) ''

print "lib/fleet ok"
