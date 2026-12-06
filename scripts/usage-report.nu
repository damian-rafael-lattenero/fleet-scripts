#!/Users/lattenero/.local/bin/nu-nightly
# usage-report.nu — which fleet scripts actually RUN, so the phone's commands
# are chosen by usage and not by taste. Three sources, each with its own
# honesty about dates:
#
#   agent     the ZCode CLI's own tool calls, last N days (one SQL scan of
#             ~/.zcode/cli/db/db.sqlite: the parts that mention a script path
#             or `fleet <verb>`)
#   terminal  the owner's nushell history.txt — ALL TIME (the file has no
#             timestamps)
#   phone     the bot's palette ledger (command-usage.json) — ALL TIME
#   auto      a LaunchAgent runs it: scheduled work needs no phone command
#
#   fleet usage-report [--days 14] [--top 12]
#
# aliases: strict
use ../lib/usage-report.nu *
use ../lib/fleet.nu *

type DbPath = string
type HistoryPath = string
type LedgerPath = string
type PlistsPath = string
type HubPath = path
type Days = int
type Top = int
type PlistTexts = list<string>
type ShellRun = record<exit_code: int, stdout: string, stderr: string>
# boundary: sqlite3 -json answers one object whose columns are the script names the query asked for, and the ledger is an open palette map; both are transposed into CountPairs before the pure core sees them.
type StoreAnswer = any

const DB: DbPath = '/Users/lattenero/.zcode/cli/db/db.sqlite'
const HISTORY: HistoryPath = '/Users/lattenero/Library/Application Support/nushell/history.txt'
const LEDGER: LedgerPath = '/Users/lattenero/.zcode/bot-kotlin/command-usage.json'
const PLISTS: PlistsPath = '/Users/lattenero/Library/LaunchAgents'

# The hub root rides the script's own path (`path self` is parse-time only;
# $env.FILE_PWD is the caller's PWD, measured 24/11 — it pointed at another
# repo and the verb table came back empty).
const SELF: HubPath = (path self)

# effect: shell + filesystem — one sqlite read, the history/ledger/plist reads, and the report print
def main [--days: Days = 14, --top: Top = 12]: nothing -> nothing {
    let hub: HubPath = (($SELF | path expand) | path dirname | path dirname)
    let commands: Commands = (verb-table (aliases ($nu.home-dir | path join '.agents/skills/fleet-healthcheck/scripts/healthcheck.nu')) (verbs (glob ($hub | path join 'scripts' '*.nu'))))
    let names: ScriptNames = ($commands | get verb)

    let since: EpochSeconds = (((date now | format date '%s' | into int)) - ($days * 86400))
    let query: SqlText = (count-query $names $since)
    # -readonly: a report never writes (a missing DB must error, not be created);
    # the parse and the empty case are shape-checked — a locked or empty store
    # is an honest exit 1, never a raw raise (the siblings' shape, unified).
    let res: ShellRun = (do { ^sqlite3 -readonly -json $DB $query } | complete)
    if $res.exit_code != 0 {
        print -e $"✗ usage-report: sqlite3 failed \(exit ($res.exit_code)\) — ($res.stderr | str substring 0..119)"
        exit 1
    }
    let store: StoreAnswer = (try { $res.stdout | from json } catch { null })
    if (($store | describe) == "nothing") or ($store | is-empty) {
        print -e "✗ usage-report: the store answered no command rows in the window"
        exit 1
    }
    let agent: CountRows = (agent-counts (($store | first) | transpose key value) $names)
    let terminal: CountRows = (text-counts (open --raw $HISTORY) $names)
    let ledger: StoreAnswer = (try { (open --raw $LEDGER | from json).counts } catch { null })
    let phone: CountRows = (phone-counts (($ledger | default {}) | transpose key value) $names)

    let plists: PlistTexts = (glob ($PLISTS | path join '*.plist') | each {|p| open --raw $p })
    let scheduled: ScriptNames = ($names | where {|n| ($plists | any {|t| scheduled? $t $n})})

    let rows: Uses = (join-uses $names $agent $terminal $phone $scheduled | first $top)

    print $"== fleet usage — last ($days) days \(agent\), all time \(terminal, phone\) =="
    print ''
    $rows | table --index false | print
    print ''
    print 'auto = a LaunchAgent already runs it (a phone command adds nothing)'
    print 'terminal and phone carry NO dates: their files have no timestamps — the columns are all-time'
}
