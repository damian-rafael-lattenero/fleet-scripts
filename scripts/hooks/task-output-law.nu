#!/opt/homebrew/bin/nu
# PreToolUse(TaskOutput) — FETCH GUARD: the blocking fetch is forbidden.
#
# The event already exists. A foreground Bash is auto-backgrounded after 15 s
# (the fork's ASSISTANT_BLOCKING_BUDGET_MS) and its answer says "you will be
# notified when it completes": the <task-notification> re-invokes the session
# when the task exits. A TaskOutput call with block=true (the schema default)
# waits inside the turn instead: the prompt line freezes for the whole run and
# the notification was already carrying the answer.
#
# Measured 2026-12-08: one `./gradlew :kap-kotest:compileTestKotlin` fetch held
# a session 23 minutes. A run that large is declared long and belongs in
# `fleet tab` (nushell-law's 2-minute row), where `fleet tab await <label>` is
# the event.
#
# This gate allows one non-blocking read (block=false). The wait is the event:
# the task's completion notification, or `fleet tab await <label>`.
#
# Fail-open by contract: a missing or unreadable payload exits 0 — a guard
# never breaks a legitimate call.
#
# aliases: strict
# purity: strict

use /Users/lattenero/Scripts/lib/log.nu [log-step]
use /Users/lattenero/Scripts/lib/hook-trace.nu [trace-event]

export type HookInput = string
export type LogPath = path
export type SessionId = string
export type TaskId = string
export type ToolName = string
export type HookName = string
export type RuleName = string
export type Language = string
export type TargetText = string
export type Line = string
export type Reason = string
export type BlockValue = oneof<bool, string, nothing>
export type KindText = string
export type VerdictFlag = bool

# boundary: the PreToolUse event is JSON on stdin; only tool_name, tool_input.block and tool_input.task_id are read.
export type HookPayload = any

const DENIALS: LogPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: a deny is a decision the model must obey, so the prompt
# timeline records the exact text.

# ---------------------------------------------------------------------------
# Pure core
# ---------------------------------------------------------------------------

# The tools that read a background task. The matcher routes them here; this
# check keeps the hook safe if a matcher is ever widened.
# pure
export def watched [tool: ToolName]: nothing -> VerdictFlag {
    $tool in ['TaskOutput' 'AgentOutputTool' 'BashOutputTool' 'AgentOutput' 'BashOutput']
}

# block=true is the schema default, so an absent field still means "wait".
# pure
export def waits [block: BlockValue]: nothing -> VerdictFlag {
    let kind: KindText = ($block | describe)
    if $kind == 'bool' { return ($block == true) }
    if $kind == 'string' { return ($block == 'true') }
    true
}

# The model-visible reason: one next action, the event named, no ambiguity.
# pure
export def reason []: nothing -> Reason {
    '⛔ Blocking fetch is forbidden (owner law, 2026-12-08): it freezes the prompt line and this task already has an event. Its <task-notification> re-invokes you when it exits — end the turn or keep working, do not wait. Use block=false for a one-shot status read; a run that may exceed 2 minutes belongs in `fleet tab <label> "<command>"`, with `fleet tab await <label>` as its event.'
}

# ---------------------------------------------------------------------------
# Effects at the edges
# ---------------------------------------------------------------------------

# effect: filesystem, stderr — appends ONE denial row to the shared ledger
def log-denial [log: LogPath, sid: SessionId, hook: HookName, rule: RuleName, language: Language, target: TargetText]: nothing -> nothing {
    try {
        mkdir ($log | path dirname)
        let line: Line = ([(date now | format date '%FT%T') $sid $hook $rule $language ($target | str replace -a "\t" ' ' | str replace -a "\n" ' ')] | str join "\t")
        log-step $"($hook): denied ($rule) for ($target)"
        ($line + "\n") | save --append $log
    } catch { }
}

# effect: stdin, filesystem, trace, stderr — the hook contract
def main [--log: LogPath = $DENIALS]: HookInput -> nothing {
    let raw: HookPayload = (try { $in | from json } catch { null })
    let kind: KindText = ($raw | describe)
    if not ($kind starts-with 'record') { exit 0 }

    let tool: ToolName = ($raw | get -o tool_name | default '')
    if not (watched $tool) { exit 0 }

    let block: BlockValue = ($raw | get -o tool_input.block)
    if not (waits $block) { exit 0 }

    let sid: SessionId = ($raw | get -o session_id | default '')
    let task: TaskId = ($raw | get -o tool_input.task_id | default '')
    let msg: Reason = (reason)

    log-denial $log $sid 'task-output-law' 'blocking-fetch' 'tool' $task
    trace-event $sid 'task-output-law' 'deny' $task --tool $tool --failed --text $msg
    print -e $msg
    exit 2
}
