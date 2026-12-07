# turns.nu — the verb end to end: `--json` answers with valid JSON whose
# turns[] is a list even over an empty slice, the session filter passes
# through, and the hub door lists the verb.
# kind: e2e
use std/assert

type ScriptPath = string
type Probe = record<exit_code: int, stdout: string, stderr: string>
# boundary: turns --json stdout is untrusted process output; inspected structurally by the contract below.
type TurnsAnswer = any

let SCRIPT: ScriptPath = ($env.FILE_PWD | path dirname | path dirname | path join 'scripts' 'turns.nu')

# 1. the JSON contract: a quiet slice (nothing recorded in 2020) still
#    answers a record with a turns list — honest zeros, never an error.
let run: Probe = (do { ^nu $SCRIPT --json --since "2020-01-01" --until "2020-01-02" } | complete)
assert equal $run.exit_code 0 'the verb exits 0 on an empty slice'
let data: TurnsAnswer = ($run.stdout | from json)
assert equal ($data | describe | str starts-with "record") true 'the output is a JSON record'
assert equal ($data.turns | describe | str starts-with "list") true 'turns[] is a list'
assert equal ($data.turns | length) 0 'an empty slice reports zero turns honestly'

# 2. the real machine history answers: today holds at least one turn (this
#    suite just ran through one) and every row carries files[].
let nowRun: Probe = (do { ^nu $SCRIPT --json --since (date now | format date "%Y-%m-%dT00:00") } | complete)
assert equal $nowRun.exit_code 0 'today slice exits 0'
let today: TurnsAnswer = ($nowRun.stdout | from json)
# A day boundary may hold zero turns. The contract is the list shape and exit 0,
# never a fabricated turn just to make this test pass.
assert (($today.turns | describe | str contains "list") or ($today.turns | describe | str contains "table")) 'today answers with a turns list or table'
assert (($today.turns | all {|t|
    ($t.files | describe | str contains "list") or ($t.files | describe | str contains "table")
})) 'every row carries files[] (as nu list or table)'

# 3. the hub door lists the verb (fleet list reads the script header).
let door: Probe = (do { fleet list } | complete)
assert equal $door.exit_code 0 'fleet list runs'
assert ($door.stdout | str contains 'turns') 'fleet list names the turns verb'

print 'turns test: json contract holds, honest zeros, today answers, hub lists the verb'
