#!/opt/homebrew/bin/nu
# SessionStart hook: warns when the nushell-kb mirror is stale.
# stdin: hook JSON payload (ignored). stdout: strict HookJSONOutput.
# Laws: never break session start (total try/catch, always exit 0); silence on
# any failure; LOCAL check only (head committerdate — no network at boot; the
# pull + reindex stay with scripts/update-kb.nu); speak ONLY when stale.
# Gotcha law baked in: in $"..." EVERY (...) is EVALUATED — prose in parens
# inside interpolated strings is forbidden (it runs commands at runtime).
#
# aliases: strict
# purity: strict

export type MirrorRoot = string
export type StaleAfterDays = int
export type NanosPerDay = int
export type SelfPath = path
export type SessionId = string
export type HookInput = string
export type WarningText = string
export type AgeDays = int
export type HeadDate = datetime
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

# boundary: the harness's SessionStart event is JSON on stdin; only session_id is read and the whole payload may be absent.
export type HookPayload = any

const MIRROR: MirrorRoot = '/Users/lattenero/Projects/nushell-kb/official'
const STALE_DAYS: StaleAfterDays = 21
const NS_PER_DAY: NanosPerDay = 86_400_000_000_000

# The trace boundary: a freshness warning changes what the model knows at
# session start, so the exact sentence is traceable.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# pure: the freshness sentence for an age, or '' while the mirror is fresh.
# The clock and the git read stay in the edge below.
export def stale-warning [age_days: AgeDays, stale_days: StaleAfterDays]: nothing -> WarningText {
  if $age_days > $stale_days {
    $"⚖️ nushell-kb mirror is ($age_days) days old — run `nu ~/Projects/nushell-kb/notes/scripts/update-kb.nu` — pull + reindex, so rag_query keeps teaching the current release."
  } else {
    ''
  }
}

# effect: shell — one local git log of the mirror
def freshness-warning [mirror: MirrorRoot, stale_days: StaleAfterDays]: nothing -> WarningText {
  let res: ShellRun = (do { git -C $mirror log -1 '--format=%cI' } | complete)
  if $res.exit_code != 0 {
    return ''
  }
  let head_date: HeadDate = ($res.stdout | str trim | into datetime)
  let age_days: AgeDays = (((date now) - $head_date) | into int) // $NS_PER_DAY
  (stale-warning $age_days $stale_days)
}

# effect: stdin, shell, stdout — the SessionStart hook contract
def main []: HookInput -> nothing {
  let payload: HookPayload = (try { $in | from json } catch { {} })
  let sid: SessionId = ($payload | get -o session_id | default 'session-start')
  let warning: WarningText = (try { freshness-warning $MIRROR $STALE_DAYS } catch { '' })
  if ($warning | str trim) != '' {
    trace-event $sid 'kb-freshness' 'session' 'start' --chars ($warning | str length) --text $warning
    { hookSpecificOutput: { hookEventName: 'SessionStart', additionalContext: $warning } } | to json -r | print
  }
}
