# test_async.nu — the process deadline primitive: a completed process record
# under budget, null on timeout, and a clean mailbox after the killed call.
# kind: e2e
use std/assert
use ../mods/async.nu *

type ProcessResult = record<exit_code: int, stdout: string, stderr: string>
type LateResult = oneof<ProcessResult, nothing>

let inTime: ProcessResult = (run-capped 30sec {|| {exit_code: 0, stdout: 'in time', stderr: ''}})
assert equal $inTime {exit_code: 0, stdout: 'in time', stderr: ""}

let late: LateResult = (run-capped 150ms {|| sleep 2sec; {exit_code: 0, stdout: 'late', stderr: ''}})
assert equal $late null

# The killed job's dying catch can still send before the thread dies; the
# per-call tag keeps that stale message out of the NEXT call.
sleep 100ms
let after: ProcessResult = (run-capped 30sec {|| {exit_code: 0, stdout: 'after', stderr: ''}})
assert equal $after.stdout 'after'

print "test_async ok"
