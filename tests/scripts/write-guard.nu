# tests/scripts/write-guard.nu — the write-guard's pure verdict table and the
# state query against a fixture session store. The query is the regression: a
# wrong JSON path reads as "not read" and denies every existing-file write
# (measured 6/12 — the strict migration said $.status, the store says
# $.state.status, and the live guard blocked its own repair).
# kind: unit
# kind: e2e
use std/assert
use /Users/lattenero/Scripts/scripts/hooks/write-guard.nu [latest-state, decide, message, resolve-path, StateRecord]

type Text = string
type TmpDir = path
type DbPath = path
type SidText = string
type FilePathText = string
type EpochMs = int
type PartialInt = int
type StatusText = string
type JsonText = string

# ── the verdict table: allow, not-read, partial, stale ───────────────────
assert equal (decide false false false 0 0) 'allow' 'a new file is always allowed'
assert equal (decide true false false 0 0) 'deny_not_read'
assert equal (decide true true true 0 0) 'deny_partial'
assert equal (decide true true false 1_000_000 5_000) 'deny_stale'
assert equal (decide true true false 6_000_000 5_000) 'allow'
assert equal (decide true true false 0 5_000) 'allow' 'unknown completion never invents staleness'

# ── the message: one next action, the path and tool named ────────────────
let said: Text = (message 'deny_not_read' '/tmp/x.nu' 'Edit')
assert ($said | str contains 'Read /tmp/x.nu') 'the message names the exact fix'
assert ($said | str contains 'resend this same call') 'no recomposition'
assert equal (message 'allow' '/tmp/x.nu' 'Edit') ''

# ── path resolution: absolute stays, relative joins the event cwd ────────
assert equal (resolve-path '/a/b.nu' '/cwd') '/a/b.nu'
assert equal (resolve-path 'b.nu' '/cwd') '/cwd/b.nu'
assert equal (resolve-path 'b.nu' '') 'b.nu'

# ── the state query against a fixture store (the real SQL, a temp DB) ────
let tmp: TmpDir = (mktemp -d)
let db: DbPath = ($tmp | path join 'store.sqlite')
^sqlite3 $db 'create table part (session_id text, time_created int, data text);'

def insert-part [db: DbPath, sid: SidText, path: FilePathText, ended: EpochMs, partial: PartialInt, status: StatusText]: nothing -> nothing {
    let data: JsonText = ({
        tool: 'Read'
        state: {status: $status, time: {end: $ended}, input: {file_path: $path}}
        metadata: {readFileState: {isPartialView: ($partial == 1)}}
    } | to json -r | str replace -a "'" "''")
    ^sqlite3 $db ("insert into part values ('" + $sid + "', " + ($ended | into string) + ", '" + $data + "');")
}

insert-part $db 'sess-a' '/tmp/read.nu' 500 0 'completed'
insert-part $db 'sess-a' '/tmp/partial.nu' 600 1 'completed'
insert-part $db 'sess-a' '/tmp/error.nu' 700 0 'error'
insert-part $db 'sess-b' '/tmp/other.nu' 800 0 'completed'

let read: StateRecord = (latest-state $db 'sess-a' ['/tmp/read.nu'])
assert $read.found 'a completed Read is found'
assert (not $read.partial)
assert equal $read.end_ms 500

let partial: StateRecord = (latest-state $db 'sess-a' ['/tmp/partial.nu'])
assert $partial.found
assert $partial.partial 'the partial flag rides the state row'

let failed: StateRecord = (latest-state $db 'sess-a' ['/tmp/error.nu'])
assert (not $failed.found) 'a non-completed part is not a read'

let stranger: StateRecord = (latest-state $db 'sess-a' ['/tmp/other.nu'])
assert (not $stranger.found) 'another session does not count'

let unknown: StateRecord = (latest-state $db 'sess-a' ['/tmp/absent.nu'])
assert (not $unknown.found)

rm -rf $tmp
print 'write-guard ok — verdicts, messages, paths and the session-store query hold'
