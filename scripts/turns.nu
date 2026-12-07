#!/opt/homebrew/bin/nu
# turns.nu — the database of turns: every turn ZCode recorded, with the files
# each one wrote, read straight from the app's own checkpoint store.
#
# Denotation (the ADR line): this script denotes «what every turn wrote» —
# turn windows (turn_usage) × the workspace checkpoints the app persisted for
# each, through diff-ask's tested pure layer. No panel, no MCP server,
# nothing else to break: when the Diff Ask panel is dead this still answers,
# which is exactly the night it was born (the 2026-11-29 loss scare).
#
# usage:
#   fleet turns                       # today, local midnight → now
#   fleet turns --since 2026-11-29T20:00
#   fleet turns --session improving_kap
#   fleet turns --json                # machine output (turns[] + totals)

# The core lives in the diff-ask repo next to its unit laws
# (tests/tools-turns.test.mjs); this verb is the console door.
#
# aliases: strict

export type NodeTool = string
export type SinceText = string
export type UntilText = string
export type SessionText = string
export type JsonFlag = bool
export type Clock = datetime
export type ToolArgs = list<string>

const TOOL: NodeTool = "/Users/lattenero/Projects/zcode-diff-ask/diff-ask/tools/turns.mjs"

# The default slice opens at local midnight; an explicit --since passes through.
export def since-arg [since: SinceText, now: Clock]: nothing -> SinceText {
    if $since == "" { $now | format date "%Y-%m-%dT00:00" } else { $since }
}

# The tool's argv: --since always, then the optional filters, --json last.
export def tool-args [sinceArg: SinceText, until: UntilText, session: SessionText, json: JsonFlag]: nothing -> ToolArgs {
    let base: ToolArgs = ["--since" $sinceArg]
    let withUntil: ToolArgs = (if $until != "" { $base | append ["--until" $until] } else { $base })
    let withSession: ToolArgs = (if $session != "" { $withUntil | append ["--session" $session] } else { $withUntil })
    if $json { $withSession | append "--json" } else { $withSession }
}

def main [--since: SinceText = "", --until: UntilText = "", --session: SessionText = "", --json]: nothing -> nothing {
    let sinceArg: SinceText = (since-arg $since (date now))
    let args: ToolArgs = (tool-args $sinceArg $until $session $json)
    ^node $TOOL ...$args
}
