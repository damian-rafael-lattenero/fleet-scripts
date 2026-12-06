#!/opt/homebrew/bin/nu
# tab-run.nu — the in-tab edge of `fleet tab`: it announces itself (run.started
# + run.pid), runs the command from command.txt with the pinned interpreter,
# copies the live stream into run.log while the tab keeps showing it, and
# writes the outcome as run.status in deploy-all's own "<code> <secs>" format.
#
# The user's command never enters the AppleScript: this script reads it from
# the run directory, so quoting stops at the shell that typed `fleet tab`.
use ../lib/tab.nu *

def main [--label: string = '']: nothing -> nothing {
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
    let command: string = (open --raw $p.cmd | str trim)
    # the caller's env, loaded once and then deleted: the tab runs what the
    # tool would have run, secrets included, and keeps no copy at rest
    if ($p.env | path exists) {
        let vars: record = (open --raw $p.env | from json)
        # one variable at a time: nu refuses to set its OWN automatic vars
        # (CURRENT_FILE, FILE_PWD, PWD, …) and one refusal must not drop the rest.
        # A `for` loop, never `each`: a closure runs in a scoped env, so a
        # load-env inside `each` disappears with it (measured 2026-12-05).
        for r in ($vars | items {|k, v| {k: $k, v: $v} }) {
            if $r.k == 'PATH' {
                # PATH was joined for the file; nu wants the list back
                $env.PATH = ($r.v | split row ':')
            } else {
                try { load-env {($r.k): $r.v} } catch { }
            }
        }
        rm --force $p.env
    }
    (date now | format date '%FT%T%:z') | save --force $p.started
    $nu.pid | into string | save --force $p.pid
    print $"== ($label): ($command) =="
    let t0: datetime = (date now)
    # a successful child does NOT overwrite the code, so it is reset first —
    # otherwise the env loader's last caught failure leaks into the verdict
    $env.LAST_EXIT_CODE = 0
    # A non-zero child raises in the pipeline; the catch keeps the runner alive
    # so the status is ALWAYS written — the code is still in LAST_EXIT_CODE.
    try { ^/Users/lattenero/.local/bin/nu-nightly -l -c $command o+e>| tee { save --raw --force $p.log } } catch { }
    let code: int = ($env.LAST_EXIT_CODE? | default (-1))
    let secs: int = ((((date now) - $t0) / 1sec) | into int)
    $"($code) ($secs)" | save --force $p.status
    print $"== ($label) exit ($code) in ($secs)s — log ($p.log) =="
}
