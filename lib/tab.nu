# lib/tab.nu — the pure core of `fleet tab`: the label parse (the only string
# that reaches the AppleScript or the filesystem, so it is validated once), the
# run's fixed paths, the Ghostty surface configuration as AppleScript, the
# control-code filter and the run-state classifier. The scripts keep the
# edges: osascript, the tee, the filesystem.
#
# The denotation: a run is a command in a named Ghostty tab whose files live
# together — the tab owns the process, the files carry the outcome.
#
# aliases: strict
# purity: strict
use ./deploy-all.nu [status-parse, StatusRecord]

export type LabelText = string
export type ErrorText = string
export type LabelMatch = record<l: string>
export type LabelMatches = list<LabelMatch>

# The label parse is a total verdict with concrete strings: no generic Result
# payload, no any.
export type LabelVerdict = record<ok: bool, value: LabelText, error: ErrorText>

export type BaseDir = path
export type NuExe = path
export type RunnerScript = path
export type RunDir = path
export type RunFile = path
export type ScriptText = string
export type CwdText = string
export type InputText = string
export type Lines = list<ScriptText>
export type ControlText = string
export type TailCount = int
export type StatusText = string

export const BASE: BaseDir = '/Users/lattenero/.fleet/tabs'
export const NU: NuExe = '/Users/lattenero/.local/bin/nu-nightly'
export const RUNNER: RunnerScript = '/Users/lattenero/Scripts/scripts/tab-run.nu'

# A run's files: one directory per label, five files with fixed names.
export type RunPaths = record<dir: RunDir, cmd: RunFile, log: RunFile, status: RunFile, pid: RunFile, started: RunFile, env: RunFile>

# The run state as a tagged record: exited carries code + seconds; running and
# lost carry the pid; none means the label never ran.
export type StateText = string
export type Code = int
export type Secs = int
export type Pid = int
export type RunState = record<state: StateText, code: Code, secs: Secs, pid: Pid>

export type EnvKey = string
export type EnvValue = string
export type EnvPair = record<key: EnvKey, value: EnvValue>
export type EnvPairs = list<EnvPair>
export type EnvDropKeys = list<EnvKey>
export type PathValue = oneof<list<string>, string, nothing>
export type Description = string

# boundary: the caller's environment is an open map owned by the shell; only its string entries are read, and the core answers concrete pairs.
export type EnvInput = any

# The label is the ONLY string that enters the AppleScript and the filesystem,
# so it is validated here once: lowercase kebab, 1..64 chars.
# pure
export def parse-label [raw: LabelText]: nothing -> LabelVerdict {
    let hit: LabelMatches = ($raw | parse -r '^(?<l>[a-z0-9][a-z0-9-]{0,63})$')
    if ($hit | is-empty) {
        {ok: false, value: '', error: 'the label must be lowercase kebab: a-z, digits and dashes, 1..64 chars'}
    } else {
        let {$l}: LabelMatch = ($hit | first)
        {ok: true, value: $l, error: ''}
    }
}

# One directory per label, five files: command, log, status, pid, started.
# pure
export def paths-for [label: LabelText]: nothing -> RunPaths {
    let dir: RunDir = ($BASE | path join $label)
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
# pure
export def env-record [vars: EnvInput]: nothing -> EnvPairs {
    let drop: EnvDropKeys = ['PWD' 'OLDPWD' 'SHLVL' '_' 'LAST_EXIT_CODE' 'CURRENT_FILE' 'FILE_PWD' 'CMD_DURATION']
    let kept: EnvPairs = (
        $vars
        | items {|k, v| {key: ($k | into string), value: $v}}
        | where {|r| not ($r.key in $drop) and (($r.value | describe) == 'string')}
        | each {|{$key, $value}| {key: $key, value: ($value | into string)}}
    )
    let path_value: PathValue = ($vars | get -o PATH | default null)
    let pathstr: EnvValue = (match ($path_value | describe) {
        'list<string>' => ($path_value | str join ':')
        'string' => $path_value
        _ => ''
    })
    if ($pathstr | is-empty) { return $kept }
    $kept | append {key: 'PATH', value: $pathstr}
}

# One AppleScript string-literal body: the backslash first, then the quote, so
# an escape can never be escaped twice.
# pure
export def apple-quote [s: ScriptText]: nothing -> ScriptText {
    ($s | str replace -a '\' '\\' | str replace -a '"' '\"')
}

# The tab's shell line: the pinned interpreter runs the runner, which reads the
# command from the file. The user's command never enters the AppleScript.
# pure
export def input-line [label: LabelText]: nothing -> ScriptText {
    ($NU | into string) + ' ' + ($RUNNER | into string) + ' --label ' + $label
}

# The surface configuration: cwd, the typed input, a window when none exists
# (a new tab needs a window), and the title so the tab is findable.
# pure
export def apple-script [label: LabelText, cwd: CwdText, input: InputText]: nothing -> ScriptText {
    let dir: ScriptText = (apple-quote $cwd)
    let typed: ScriptText = (apple-quote $input)
    let lines: Lines = [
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
# pure
export def close-script [label: LabelText]: nothing -> ScriptText {
    let lines: Lines = [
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
# pure
export def strip-control [text: ScriptText]: nothing -> ControlText {
    $text
    | str replace -a --regex '\x1b\[[0-9;?]*[ -/]*[@-~]' ''
    | str replace -a --regex '\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)' ''
    | str replace -a --regex '[\x00-\x08\x0b-\x1f\x7f]' ''
}

# The tail of a list; n <= 0 answers empty, n beyond the list answers it whole.
# pure
export def tail-lines [lines: Lines, n: TailCount]: nothing -> Lines {
    if $n <= 0 { [] } else { $lines | last $n }
}

export type EndedFlag = bool
export type AliveFlag = bool
export type StartedFlag = bool
export type Closure = closure
export type StateRule = record<when: Closure, keep: Closure>
export type StateRules = list<StateRule>
export type StateLine = string

# The four states, in precedence order — a priority table with thunk payloads
# (the result-ap pattern): a written status means the run ended, a live pid
# means it still owns the tab, a started marker without either means the
# runner died, and nothing at all means the label never ran.
# pure
export def status-of [status: StatusText, pid: Pid, alive: AliveFlag, started: StartedFlag]: nothing -> RunState {
    let ended: EndedFlag = (not ((($status | str trim) | is-empty)))
    let rows: StateRules = [
        {when: {|| $ended}, keep: {||
            let {$code, $secs}: StatusRecord = (status-parse $status)
            {state: 'exited', code: $code, secs: $secs, pid: $pid}
        }}
        {when: {|| $alive}, keep: {|| {state: 'running', code: -1, secs: 0, pid: $pid}}}
        {when: {|| $started}, keep: {|| {state: 'lost', code: -1, secs: 0, pid: $pid}}}
        {when: {|| true}, keep: {|| {state: 'none', code: -1, secs: 0, pid: $pid}}}
    ]
    ($rows | where {|row| do $row.when } | first | get keep | do $in)
}

# One human line per state — the CLI's answer, never a raw record.
# pure
export def state-line [s: RunState]: nothing -> StateLine {
    match $s.state {
        'exited' => $"exited ($s.code) in ($s.secs)s"
        'running' => $"running, pid ($s.pid)"
        'lost' => "lost — the run started and never wrote a status"
        _ => "none — this label never ran"
    }
}
