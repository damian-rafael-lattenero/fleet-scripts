# worktree-sweep.nu end to end in its READ-ONLY default: the real script audits
# every direct ~/Projects repo plus the orphan fixtures, prints the candidate
# table and STOPS before any removal — no "sweep complete", no removed fixture,
# no branch -d. Exit is 0 whether or not candidates exist.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'worktree-sweep.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT } | complete
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the audit must not error: ($run.stderr)"
assert equal $run.exit_code 0 'the read-only audit exits 0'
let plain: Text = ($run.stdout | ansi strip)
let lines: Lines = ($plain | lines)
assert (($lines | first) | str starts-with '== worktree-sweep ') 'the header names the sweep'
assert (($lines | first) | str contains 'clean=false remote=false ==') 'the bare form pins both flags false'
let reposLine: Text = ($lines | where {|l| $l | str starts-with 'fleet repos: '} | first)
let repos: Count = ($reposLine | str replace 'fleet repos: ' '' | into int)
assert ($repos >= 1) 'at least the hub repo is audited'
assert (($plain | str contains 'keeps — not merged or dirty: ')) 'the keeps count is printed'
let last: Text = ($lines | last)
assert ((($last == 'nothing to sweep') or ($last =~ '^\d+ candidates — re-run with --clean to execute$'))) 'the audit closes on nothing-to-sweep or the candidate count'
assert (not ($plain | str contains 'sweep complete')) 'the read-only form never executes'
assert (not ($plain | str contains 'orphan fixture removed')) 'no orphan fixture is removed'
print $"scripts/worktree-sweep ok — ($repos) repos audited, read-only close, nothing swept"
