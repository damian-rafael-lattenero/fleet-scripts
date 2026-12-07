#!/opt/homebrew/bin/nu
# session-find.nu — find a ZCode session by ANY fragment: title, workspace
# path, or sid (the full uuid or its tail). One command from any terminal;
# the answer names the sid + workspace so the bot's attach (or a /tasks tap)
# can aim at it. READ-ONLY: the tasks-index opens mode=ro, the CLI db is
# never touched.
#
#   session-find mirror          # any session naming "mirror"
#   session-find aae68169        # the sid tail finds the session directly
#   session-find pg-base --all   # include deleted/archived rows too
#
# The index only knows what the fork's task list knows; sessions the fork
# never titled show with an empty title and their sid tail as the handle.
#
# aliases: strict
use ../lib/session-find.nu *

export type IndexPath = string
export type FragmentText = string
export type LimitCount = int
export type SqlText = string
export type SqlRun = record<exit_code: int, stdout: string, stderr: string>
export type MatchRows = list<MatchRow>

# boundary: sqlite3 -json output is untrusted rows; only the fields the SQL selects are read, once, by the lib projection.
export type QueryRows = any

const INDEX: IndexPath = "/Users/lattenero/.zcode/v2/tasks-index.sqlite"

# Render the matches as the thin table (the render laws: local theme —
# nested nu does not load config.nu — measured 21/11).
$env.config.table.mode = "thin"

def main [
    text: FragmentText  # title / workspace / sid fragment ('' lists the latest)
    --limit: LimitCount = 15  # newest N matches
    --all                    # include deleted and archived rows too
]: nothing -> nothing {
    # the text rides into a LIKE clause — the lib doubles the quotes (a local
    # read-only query, but the boundary still escapes)
    let sql: SqlText = (find-sql $text $limit $all)
    let out: SqlRun = (do { ^sqlite3 -json $"file:($INDEX)?mode=ro" $sql } | complete)
    if $out.exit_code != 0 {
        print -e $"✗ the index read failed: ($out.stderr | str trim | str substring 0..160)"
        exit 1
    }
    let raw: QueryRows = (if ($out.stdout | str trim | is-empty) { [] } else { $out.stdout | from json })
    if ($raw | is-empty) {
        print $"no sessions match '($text)' — --all widens to deleted/archived"
        return
    }
    let rows: MatchRows = (match-rows $raw)
    print ($rows | table)
    print $"($rows | length) matches — the sid is the attach handle"
}
