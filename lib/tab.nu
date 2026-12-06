# lib/tab.nu — the pure core of `fleet tab`: the label parse (the only string
# that reaches the AppleScript or the filesystem, so it is validated once), the
# run's fixed paths, the Ghostty surface configuration as AppleScript, the
# control-code filter and the run-state classifier. The scripts keep the
# edges: osascript, the tee, the filesystem.
#
# The denotation: a run is a command in a named Ghostty tab whose files live
# together — the tab owns the process, the files carry the outcome.
use ./deploy-all.nu status-parse

# The label parse is a total verdict with concrete strings: no generic Result
# payload, no any.
export type LabelVerdict = record<ok: bool, value: string, error: string>
export type LabelMatch = record<l: string>

export const BASE: path = '/Users/lattenero/.fleet/tabs'
export const NU: path = '/Users/lattenero/.local/bin/nu-nightly'
export const RUNNER: path = '/Users/lattenero/Scripts/scripts/tab-run.nu'

# A run's files: one directory per label, five files with fixed names.
export type RunPaths = record<dir: path, cmd: path, log: path, status: path, pid: path, started: path, env: path>

# The run state as a tagged record: exited carries code + seconds; running and
# lost carry the pid; none means the label never ran.
export type RunState = record<state: string, code: int, secs: int, pid: int>

# The label is the ONLY string that enters the AppleScript and the filesystem,
# so it is validated here once: lowercase kebab, 1..64 chars.
export def parse-label [raw: string]: nothing -> LabelVerdict {
    let hit: list<LabelMatch> = ($raw | parse -r '^(?<l>[a-z0-9][a-z0-9-]{0,63})$')
    if ($hit | is-empty) {
        {ok: false, value: '', error: 'the label must be lowercase kebab: a-z, digits and dashes, 1..64 chars'}
    } else {
        {ok: true, value: $hit.0.l, error: ''}
    }
}

# One directory per label, five files: command, log, status, pid, started.
export def paths-for [label: string]: nothing -> RunPaths {
    let dir: path = ($BASE | path join $label)
    {
        dir: $dir
        cmd: ($dir | path join 'command.txt')
        log: ($dir | path join 'run.log')
        status: ($dir | path join 'run.status')
        pid: ($dir | path join 'run.pid')
        started: ($dir | path join 'run.started')
        env: ($dir | path join 'run.env')
    }
}

# The caller's environment as plain string pairs — the tab must run the
# command the tool would have run, secrets included (the file is 0600 and the
# runner deletes it the moment it is loaded). Session bookkeeping is dropped:
# the tab owns its PWD and SHLVL. PATH is a LIST in nu, so it is joined here
# and split back by the runner — a dropped PATH is a tab where nothing runs.
export def env-record [vars: record]: nothing -> record {
    let drop: list<string> = ['PWD' 'OLDPWD' 'SHLVL' '_' 'LAST_EXIT_CODE' 'CURRENT_FILE' 'FILE_PWD' 'CMD_DURATION']
    let strs: record = ($vars | items {|k, v| {k: $k, v: $v} } | where {|r| not ($r.k in $drop) and (($r.v | describe) == 'string')} | reduce --fold {} {|r, acc| $acc | upsert $r.k $r.v})
    let p: any = ($vars | get -o PATH | default null)
    let pathstr: string = (match ($p | describe) {
        'list<string>' => ($p | str join ':')
        'string' => $p
        _ => ''
    })
    if ($pathstr | is-empty) { $strs } else { $strs | upsert PATH $pathstr }
}

# One AppleScript string-literal body: the backslash first, then the quote, so
# an escape can never be escaped twice.
export def apple-quote [s: string]: nothing -> string {
    ($s | str replace -a '\' '\\' | str replace -a '"' '\"')
}

# The tab's shell line: the pinned interpreter runs the runner, which reads the
# command from the file. The user's command never enters the AppleScript.
export def input-line [label: string]: nothing -> string {
    ($NU | into string) + ' ' + ($RUNNER | into string) + ' --label ' + $label
}

# The surface configuration: cwd, the typed input, a window when none exists
# (a new tab needs a window), and the title so the tab is findable.
export def apple-script [label: string, cwd: string, input: string]: nothing -> string {
    let dir: string = (apple-quote $cwd)
    let typed: string = (apple-quote $input)
    let lines: list<string> = [
        'tell application "Ghostty"'
        '  set cfg to new surface configuration'
        ('  set initial working directory of cfg to "' + $dir + '"')
        ('  set initial input of cfg to "' + $typed + '" & linefeed')
        '  if (count windows) is 0 then'
        '    set w to new window with configuration cfg'
        '  else'
        '    set w to front window'
        '    set t to new tab in w with configuration cfg'
        '  end if'
        '  set t to selected tab of w'
        ('  perform action "set_tab_title:' + $label + '" on focused terminal of t')
        'end tell'
    ]
    ($lines | str join (char nl))
}

# Close every tab titled with the label: the snapshot list is collected FIRST,
# because closing while iterating shifts the collection under the loop.
export def close-script [label: string]: nothing -> string {
    let lines: list<string> = [
        'tell application "Ghostty"'
        '  set hits to {}'
        '  repeat with w in windows'
        '    repeat with t in (tabs of w)'
        ('      if name of t is "' + $label + '" then set end of hits to t')
        '    end repeat'
        '  end repeat'
        '  set n to (count of hits)'
        '  repeat with t in hits'
        '    close tab t'
        '  end repeat'
        '  return n'
        'end tell'
    ]
    ($lines | str join (char nl))
}

# Remove ANSI/OSC escapes and the remaining C0 controls (newline and tab stay):
# control codes are an agent injection vector, not just noise.
export def strip-control [text: string]: nothing -> string {
    $text
    | str replace -a --regex '\x1b\[[0-9;?]*[ -/]*[@-~]' ''
    | str replace -a --regex '\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)' ''
    | str replace -a --regex '[\x00-\x08\x0b-\x1f\x7f]' ''
}

# The tail of a list; n <= 0 answers empty, n beyond the list answers it whole.
export def tail-lines [lines: list<string>, n: int]: nothing -> list<string> {
    if $n <= 0 { [] } else { $lines | last $n }
}

# The four states, in precedence order — a priority table with thunk payloads
# (the result-ap pattern): a written status means the run ended, a live pid
# means it still owns the tab, a started marker without either means the
# runner died, and nothing at all means the label never ran.
export def status-of [status: string, pid: int, alive: bool, started: bool]: nothing -> RunState {
    let ended: bool = (not ((($status | str trim) | is-empty)))
    let rows: list<record<when: closure, keep: closure>> = [
        {when: {|| $ended}, keep: {||
            let s: record = (status-parse $status)
            {state: 'exited', code: $s.code, secs: $s.secs, pid: $pid}
        }}
        {when: {|| $alive}, keep: {|| {state: 'running', code: -1, secs: 0, pid: $pid}}}
        {when: {|| $started}, keep: {|| {state: 'lost', code: -1, secs: 0, pid: $pid}}}
        {when: {|| true}, keep: {|| {state: 'none', code: -1, secs: 0, pid: $pid}}}
    ]
    ($rows | where {|row| do $row.when } | first | get keep | do $in)
}

# One human line per state — the CLI's answer, never a raw record.
export def state-line [s: RunState]: nothing -> string {
    match $s.state {
        'exited' => $"exited ($s.code) in ($s.secs)s"
        'running' => $"running, pid ($s.pid)"
        'lost' => "lost — the run started and never wrote a status"
        _ => "none — this label never ran"
    }
}
