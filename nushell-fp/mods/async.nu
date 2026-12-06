# async.nu — ONE deferred process under a hard deadline.
#
# Denotation: `run-capped` denotes «the completed process, or nothing when
# the budget expired». It is the process edge only: the body must produce the
# ProcessResult record, so no caller can hide an arbitrary value behind a
# weak type.
#
# The child job mails its result under a per-call random tag: the process
# mailbox is shared, and a killed job's dying catch can still send a stale
# message; the tag keeps it away from every later call. On expiry the job is
# killed and the answer is null; a gradle daemon may outlive the kill until
# its own idle exit, the caller's thread is free either way.

type ProcessResult = record<exit_code: int, stdout: string, stderr: string>
type CappedResult = oneof<ProcessResult, nothing>
type Tag = int
type JobId = int

export def run-capped [budget: duration, body: closure]: nothing -> CappedResult {
    let tag: Tag = (random int 1..1000000000)
    let id: JobId = (job spawn --description 'nushell-fp run-capped' {
        do $body | job send 0 --tag $tag
    })
    let received: CappedResult = (try {
        job recv --tag $tag --timeout $budget
    } catch {
        job kill $id
        null
    })
    if $received == null { return null }
    {
        exit_code: ($received | get -o exit_code | default 1 | into int)
        stdout: ($received | get -o stdout | default '' | into string)
        stderr: ($received | get -o stderr | default '' | into string)
    }
}
