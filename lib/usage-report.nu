# usage-report.nu core — WHICH scripts actually run, as data. Two honest
# questions, two answers: the AGENT (the CLI's own tool calls, last N days,
# one SQL scan) and the OWNER (his terminal history and the phone's command
# ledger — both all-time, because neither carries dates).
#
# Pure: SQL built from the hub's names, text counted into rows, rows ranked.
# The JSON boundary parses into CountPairs at the script edge; this core never
# sees an open record.
#
# aliases: strict
# purity: strict

export type ScriptName = string
export type ScriptNames = list<ScriptName>
export type SqlText = string
export type CommandSql = string
export type PathNeedle = string
export type VerbNeedle = string
export type WindowSql = string
export type BashFilterSql = string
export type SqlColumn = string
export type SqlColumns = list<SqlColumn>
export type EpochSeconds = int
export type Count = int
export type AutoFlag = bool
export type PlistText = string
export type HistoryText = string
export type HistoryLine = string
export type HistoryLines = list<HistoryLine>
export type RegexText = string
export type LedgerKey = string
export type CountValue = oneof<int, string>
export type CountPair = record<key: LedgerKey, value: CountValue>
export type CountPairs = list<CountPair>
export type CountRow = record<name: ScriptName, count: Count>
export type CountRows = list<CountRow>
export type Use = record<name: ScriptName, agent: Count, terminal: Count, phone: Count, auto: AutoFlag>
export type Uses = list<Use>

# One scan, one column per name, counting EXECUTIONS: only the Bash tool's
# calls are commands, and only their `state.input.command` is read — the part
# also carries tool OUTPUT and file CONTENTS, so a grep over the scripts dir
# or a Write of a file would count as a run (measured 24/11: ram-clean showed
# 405 mentions and 111 real commands).
# Each script is counted by its path (`/name.nu`) and by its verb (`fleet
# name`), whichever the agent typed. The command text is padded with a space
# on BOTH edges, so a bare `fleet <verb>` at the very end of a command
# counts too (measured 29/11: the trailing-space needle missed it), while
# the prefix law still holds — `fleet brain` inside `fleet brain-eval`
# never matches, because the needle demands the delimiter after the verb.
# pure
export def count-query [names: ScriptNames, since: EpochSeconds]: nothing -> SqlText {
    let cmd: CommandSql = "' ' || json_extract(data,'$.state.input.command') || ' '"
    let cols: SqlColumns = ($names | each {|n|
        let path: PathNeedle = "sum(instr(" + $cmd + ", '/" + $n + ".nu') > 0)"
        let verb: VerbNeedle = "sum(instr(" + $cmd + ", ' fleet " + $n + " ') > 0)"
        "(" + $path + " + " + $verb + ") as \"" + $n + "\""
    })
    let window: WindowSql = "from part where time_created > " + ($since | into string)
    let only_bash: BashFilterSql = " and json_extract(data, '$.type') = 'tool' and json_extract(data, '$.tool') = 'Bash'"
    ("select " + ($cols | str join ', ') + " " + $window + $only_bash)
}

# The one count value behind an already-extracted pair (absent -> 0).
# pure
def count-of [pairs: CountPairs]: nothing -> Count {
    if ($pairs | is-empty) { return 0 }
    let value: CountValue = (($pairs | first).value)
    ($value | into int)
}

# The CLI's single answer row, already transposed into pairs by the edge,
# becomes one concrete row per name: a column the query did not answer is
# zero, never null.
# pure
export def agent-counts [pairs: CountPairs, names: ScriptNames]: nothing -> CountRows {
    $names | each {|n|
        {name: $n, count: (count-of ($pairs | where key == $n))}
    }
}

# Count how many lines of a text mention the name (history lines are commands).
# The verb match needs a BOUNDARY: `fleet brain` is a substring of `fleet
# brain-eval` (measured 24/11 — brain counted its sibling's runs).
# pure
export def text-counts [text: HistoryText, names: ScriptNames]: nothing -> CountRows {
    let lines: HistoryLines = ($text | lines)
    $names | each {|n|
        let verb_re: RegexText = ('fleet ' + $n + '(\s|$)')
        let path_re: RegexText = ('/' + $n + '\.nu')
        let hits: HistoryLines = ($lines | where {|l| ($l =~ $verb_re) or ($l =~ $path_re)})
        {name: $n, count: ($hits | length)}
    }
}

# The phone's ledger, already transposed into pairs by the edge: palette names
# (`ram_clean`, `fleet_healthcheck`) map onto verbs (`ram-clean`,
# `healthcheck`) — the fleet-prefixed key first, the bare one as the fallback
# (the pre-fleet commands).
# pure
export def phone-counts [pairs: CountPairs, names: ScriptNames]: nothing -> CountRows {
    $names | each {|n|
        let key: LedgerKey = ($n | str replace --all '-' '_')
        let fleet_key: LedgerKey = ('fleet_' + $key)
        let fleet: CountPairs = ($pairs | where key == $fleet_key)
        if not ($fleet | is-empty) { return {name: $n, count: (count-of $fleet)} }
        {name: $n, count: (count-of ($pairs | where key == $key))}
    }
}

# Scheduled = a LaunchAgent plist runs it (automatic: a phone command adds
# nothing). The plist text is the evidence, so the check stays pure.
# pure
export def scheduled? [plist_text: PlistText, name: ScriptName]: nothing -> AutoFlag {
    ($plist_text | str contains ("/" + $name + ".nu")) or ($plist_text | str contains ("fleet " + $name))
}

# pure
export def join-uses [
    names: ScriptNames
    agent: CountRows
    terminal: CountRows
    phone: CountRows
    scheduled: ScriptNames
]: nothing -> Uses {
    $names | each {|n|
        {
            name: $n
            agent: (($agent | where name == $n | get -o 0.count) | default 0)
            terminal: (($terminal | where name == $n | get -o 0.count) | default 0)
            phone: (($phone | where name == $n | get -o 0.count) | default 0)
            auto: ($n in $scheduled)
        }
    } | sort-by -r {|u| $u.agent + $u.terminal * 10 + $u.phone * 20}
}
