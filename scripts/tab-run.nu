#!/opt/homebrew/bin/nu
# tab-run.nu — the in-tab edge of `fleet tab`: it announces itself (run.started
# + run.pid), runs the command from command.txt with the pinned interpreter,
# copies the live stream into run.log while the tab keeps showing it, and
# writes the outcome as run.status in deploy-all's own "<code> <secs>" format.
#
# The user's command never enters the AppleScript: this script reads it from
# the run directory, so quoting stops at the shell that typed `fleet tab`.
#
# aliases: strict
use ../lib/tab.nu *
use ../lib/log.nu [log-step]

export type LabelArg = string
export type CommandText = string
export type Stamp = string
export type ExitCode = int
export type Seconds = int
export type StartInstant = datetime
export type EnvItem = record<k: string, v: string>
export type EnvItems = list<EnvItem>

# boundary: the caller's saved environment is an untrusted JSON object; only its string-valued entries are loaded, one at a time.
export type SavedEnv = any

def main [--label: LabelArg = '']: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok {
        print -e $"⛔ ($parsed.error)"
        exit 1
    }
    let p: RunPaths = (paths-for $parsed.value)
    if not ($p.cmd | path exists) {
        print -e $"⛔ no command recorded for ($label)"
        exit 1
    }
    let command: CommandText = (open --raw $p.cmd | str trim)
    # the caller's env, loaded once and then deleted: the tab runs what the
    # tool would have run, secrets included, and keeps no copy at rest
    if ($p.env | path exists) {
        let vars: SavedEnv = (open --raw $p.env | from json)
        let items: EnvItems = ($vars | items {|k, v| {k: ($k | into string), v: ($v | into string)}})
        # PATH was joined for the file; nu wants the list back. It is set
        # before the rest: the entries are independent, and PATH is the one
        # automatic var that must never travel through load-env.
        let path_items: EnvItems = ($items | where k == 'PATH')
        for {$v} in $path_items {
            $env.PATH = ($v | split row ':')
        }
        # one variable at a time: nu refuses to set its OWN automatic vars
        # (CURRENT_FILE, FILE_PWD, PWD, …) and one refusal must not drop the rest.
        # A `for` loop, never `each`: a closure runs in a scoped env, so a
        # load-env inside `each` disappears with it (measured 2026-12-05).
        let other_items: EnvItems = ($items | where k != 'PATH')
        for {$k, $v} in $other_items {
            try { load-env {($k): $v} } catch { }
        }
        rm --force $p.env
    }
    log-step $"run ($label): announcing start in the tab"
    (date now | format date '%FT%T%:z') | save --force $p.started
    $nu.pid | into string | save --force $p.pid
    print $"== ($label): ($command) =="
    let t0: StartInstant = (date now)
    # a successful child does NOT overwrite the code, so it is reset first —
    # otherwise the env loader's last caught failure leaks into the verdict
    $env.LAST_EXIT_CODE = 0
    # The log is truncated ONCE and every chunk APPENDS: `--force` inside the
    # tee closure would rewrite the file per chunk and keep only the last one.
    log-step $"run ($label): truncating the log, starting the child under a pty"
    '' | save --raw --force $p.log
    # `script` gives the child a pty: a piped child block-buffers its stdout,
    # so a long step shows nothing for minutes; on a tty it flushes per line.
    # A non-zero child raises in the pipeline; the catch keeps the runner alive
    # so the status is ALWAYS written — the code is still in LAST_EXIT_CODE.
    try { ^/usr/bin/script -q /dev/null /Users/lattenero/.local/bin/nu-nightly -l -c $command o+e>| tee { save --raw --append $p.log } } catch { }
    let code: ExitCode = ($env.LAST_EXIT_CODE? | default (-1))
    let secs: Seconds = ((((date now) - $t0) / 1sec) | into int)
    log-step $"run ($label): writing status ($code) ($secs)"
    $"($code) ($secs)" | save --force $p.status
    print $"== ($label) exit ($code) in ($secs)s — log ($p.log) =="
}
