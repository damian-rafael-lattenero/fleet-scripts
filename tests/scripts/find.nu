# find.nu test — the deterministic verb lookup: the e2e exit codes and JSON
# contract (0 match, 1 none, 2 usage), the top-ranked verb for a two-word
# query, and --json as the machine leg.
# kind: unit
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = string
type Run = record<exit_code: int, stdout: string, stderr: string>
type Row = record<score: int, name: string, kind: string, arguments: string, description: string, why: string>
type Rows = list<Row>

const SELF: SelfPath = (path self)
let SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'find.nu')

let hit: Run = (do { ^nu $SCRIPT deploy bot } | complete)
assert equal $hit.exit_code 0 'a matching query exits 0'
assert ($hit.stdout | str contains 'deploy-bot') 'the top match names the verb'
assert ($hit.stdout | str contains 'run: fleet <verb> --help') 'the footer teaches the help verb'

let none: Run = (do { ^nu $SCRIPT zzzznothing } | complete)
assert equal $none.exit_code 1 'no match exits 1'
assert ($none.stdout | str contains 'no fleet verb matches') 'the miss is spoken'

let bare: Run = (do { ^nu $SCRIPT } | complete)
assert equal $bare.exit_code 2 'no words exits 2'
assert ($bare.stderr | str contains 'usage: fleet find') 'usage speaks on stderr'

let js: Run = (do { ^nu $SCRIPT deploy bot --json } | complete)
assert equal $js.exit_code 0 '--json match exits 0'
# boundary: find --json stdout is process output; parsed into Rows immediately.
let rows: Rows = ($js.stdout | from json)
assert equal ($rows | get 0.name) 'deploy-bot' 'the json carries the ranked rows in order'
assert equal ($rows | get 0.score) 20 'the score is the deterministic lexical score'
assert (($rows | get 0.why) | str contains 'name:deploy') 'the why names the matched evidence'
let jsNone: Run = (do { ^nu $SCRIPT zzzznothing --json } | complete)
assert equal $jsNone.exit_code 1 '--json no-match exits 1'
assert equal (($jsNone.stdout | from json) | length) 0 'the no-match json is the empty list'

print 'scripts/find ok — exit codes, ranking, json and usage hold'
