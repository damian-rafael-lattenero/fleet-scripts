#!/usr/bin/env nu
# run-nu.nu — the SHARED compile gate + brain-suggest runner.
#
# One source of truth for humans (the zsh run-nu delegates here) and for
# ZCode agents (call it directly, or with --json for machine-readable
# output). Everything happens BEFORE execution when possible:
#
#   1. PARSE gate  — nu-check read BY VALUE (the process exits 0 while
#                    returning false — measured); parse traps die here.
#   2. LINT        — static rules over the source, ALL findings
#                    accumulated (never one-at-a-time):
#                      self-truncate   open X | ... | save -f X (literal X)      ERROR (data loss, measured)
#                      self-overwrite  open X | ... | save -f X same line, ANY token incl. $var — ERROR (the gate-invisible variant, audit 17/11)
#                      path-type-bug   `path type` compared to ""                WARN  (0.117 type error, measured on retire-python)
#                      midword-$       bare token like gui/$uid    WARN  (no interpolation mid-word)
#                      quoted-tilde    '~/path' strings            WARN  (no expansion inside strings; print labels exempt)
#                      blind-sleep     sleep >= 10sec              WARN  (the reactive law)
#   3. RUN         — unless blocked or --no-run; timed, stderr captured.
#   4. SUGGEST     — brain RAG (hybrid retrieval) for the fatal error and
#                    up to two lint findings; the curated KB surfaces the
#                    fix pattern. Silence when the brain is down.
#   5. RENDER      — human report on stderr, or --json on stdout (for
#                    agents); --keep retains the temp script.
#
# Usage:
#   fleet run-nu [file.nu] [--json] [--no-run] [--keep]
#   run-nu <<'NU' ... NU            (zsh delegate: heredoc via stdin)
#   cat script.nu | fleet run-nu
#
# Deliberately dependency-free (pure nu): this is infrastructure — it must
# run even if nushell-fp moves. Exit code: the script's own, or 1 on gate.
#
# aliases: strict

use ../lib/run-nu.nu *

export type BrainPath = path
export type SignatureText = string
export type Suggestions = list<string>
export type ParseErrors = list<string>
export type FileArg = string
export type SourceText = string
export type TempDir = path
export type ScriptFile = path
export type KeptPath = path
export type StartInstant = datetime
export type Flag = bool
export type Tag = int
export type JobId = int
export type Captured = record<exit_code: int, stdout: string, stderr: string>
export type LintFindings = list<LintFinding>
export type SuggestionBlock = record<gate: Suggestions, runtime: Suggestions>
export type Report = record<ok: bool, parse_ok: bool, parse_errors: ParseErrors, lint: LintFindings, ran: bool, exit: oneof<int, nothing>, duration: string, runtime_error: string, suggestions: SuggestionBlock, script: KeptPath, stdout: string, stderr: string>

# boundary: the brain CLI's query answer is untrusted JSON; only each hit's uri and title are read.
export type BrainAnswer = any

const BRAIN: BrainPath = '/Users/lattenero/Projects/agent-brain/core/build/install/agent-brain/bin/agent-brain'

# ── lint rules ───────────────────────────────────────────────────────────
# The rules, the shapes and the headline extractor live in lib/run-nu.nu
# (tested: tests/test_run_nu.nu) — one source of truth, no local copy.



# ── brain suggestions (hybrid retrieval, JSON parsed natively) ───────────
# Returns [] on any failure — suggestions are a bonus, never a blocker.

def brain-suggest [sig: SignatureText]: nothing -> Suggestions {
    if ($sig | str trim | is-empty) { return [] }
    if not ($BRAIN | path exists) { return [] }
    # hard deadline (fleet audit 17/11): suggestions are a bonus — a wedged
    # brain must never stall the shared gate. Tagged mailbox + job kill
    # (stale-mailbox law: the tag isolates this call's message).
    let tag: Tag = (random int 1..100000)
    let id: JobId = (job spawn --description 'run-nu brain suggest' {
        ^$BRAIN query $"nushell: ($sig)" --k 2 | complete | job send 0 --tag $tag
    })
    let r: Captured = (try { job recv --tag $tag --timeout 4sec } catch {
        job kill $id
        {exit_code: 124, stdout: '', stderr: 'deadline exceeded'}
    })
    if $r.exit_code != 0 { return [] }
    let parsed: BrainAnswer = (try { $r.stdout | from json } catch { return [] })
    if ($parsed.hits? | is-empty) { return [] }
    $parsed.hits | each {|h| $"- ($h.uri) — ($h.title)"}
}

# The headline extractor moved below the brain block (imported from the lib).

# The source under test: a file, or stdin when none is named. Guard returns
# keep the read flat (the file's own presence check never nests).
def read-source [file: FileArg]: nothing -> SourceText {
    if ($file == null) {
        return (open --raw /dev/stdin)
    }
    if not ($file | path exists) { error make {msg: $"run-nu: file not found: ($file)"} }
    open --raw $file
}

# The gate's one signature: the real parse headline first, then the lint
# kind, else nothing — guard returns, never an else-if chain.
def gate-signature [parses: Flag, caret: Captured, errors: LintFindings]: nothing -> SignatureText {
    if not $parses { return (headline $caret.stderr) }
    if not ($errors | is-empty) { return (($errors | first).kind) }
    ''
}

# The runtime failure block, extracted so the report never nests an if.
def print-runtime [run: Captured, runtimeHits: Suggestions]: nothing -> nothing {
    print -e '── runtime error ──'
    print -e ($run.stderr | str trim)
    if not ($runtimeHits | is-empty) {
        print -e '── brain suggests (runtime) ──'
        $runtimeHits | each {|h| print -e $"  ($h)"}
    }
}

# The human report as ONE edge: every block is a flat guard, and the tail is
# three mutually exclusive facts (no else-if chain, no nested if).
def render-human [parses: Flag, caret: Captured, parseErrors: ParseErrors, lint: LintFindings, gateHits: Suggestions, ran: Flag, run: Captured, failed: Flag, runtimeHits: Suggestions, kept: KeptPath, noRun: Flag]: nothing -> nothing {
    if not $parses {
        print -e '── PARSE GATE FAILED ──'
        print -e ($caret.stderr | str trim)
    }
    if not ($parseErrors | is-empty) {
        print -e '── all parse errors ──'
        $parseErrors | each {|e| print -e $"  ($e)"}
    }
    if not ($lint | is-empty) {
        print -e '── lint ──'
        $lint | each {|f| print -e $"  ($f.severity) line ($f.line) [($f.kind)] ($f.msg)\n      fix: ($f.hint)"}
    }
    if not ($gateHits | is-empty) {
        print -e '── brain suggests (gate) ──'
        $gateHits | each {|h| print -e $"  ($h)"}
    }
    if $ran {
        print -e '── output ──'
        print -e ($run.stdout | str trim)
    }
    if $failed {
        print-runtime $run $runtimeHits
    }
    let cleanPass: Flag = ($ran and (not $failed))
    if ($kept != '') {
        print -e $"── kept: ($kept) — re-run: nu ($kept) ──"
    }
    if ($kept == '') and $cleanPass {
        print -e '── ok — temp cleaned ──'
    }
    if ($kept == '') and (not $cleanPass) and $noRun {
        print -e '── gate ok — nothing ran (--no-run) ──'
    }
}

# ── main ─────────────────────────────────────────────────────────────────

def main [
    file?: FileArg               # a .nu file; omit to read the script from stdin
    --json                       # machine-readable report on stdout (for agents)
    --no-run                     # gate only: parse + lint + suggest, never execute
    --keep                       # always keep the temp script (default: keep only on failure)
]: nothing -> nothing {
    let src: SourceText = (read-source $file)
    if ($src | str trim | is-empty) { error make {msg: 'run-nu: empty script (pass a file or pipe code via stdin)'} }

    let dir: TempDir = (mktemp -d --tmpdir run-nu.XXXXXX)
    let script: ScriptFile = ($dir | path join 'script.nu')
    $src | save --raw $script

    # layer 1: parse gate (nu-check BY VALUE — inside nu it IS a value).
    # File mode gates the ORIGINAL file: relative use/source imports break
    # once copied to a temp dir (measured on the agent-brain drills).
    let gateFile: ScriptFile = (if $file != null { $file } else { $script })
    let parses: Flag = (nu-check $gateFile)

    # layer 2: lint (always runs, accumulates everything)
    let lint: LintFindings = (lint-lines $src)
    let errors: LintFindings = ($lint | where severity == ERROR)
    let warns: LintFindings = ($lint | where severity == WARN)
    let blocked: Flag = (not $parses) or (not ($errors | is-empty))

    # layer 4 (pre-run): suggestions for gate findings — the PARSE case
    # queries the brain with the REAL error headline (re-running a
    # parse-broken script executes nothing, it only shows the caret)
    let caret: Captured = (if not $parses {
        do { nu $script } | complete
    } else {
        {exit_code: 0, stdout: '', stderr: ''}
    })
    let gateSig: SignatureText = (gate-signature $parses $caret $errors)
    let gateHits: Suggestions = (brain-suggest $gateSig)

    # every parse error, located (28/11: nu-check gates, ide-check lists ALL
    # diagnostics with line:col — the caret alone showed only the first)
    let parseErrors: ParseErrors = (if not $parses { ide-errors $gateFile } else { [] })

    # layer 3: run unless blocked / --no-run
    let ran: Flag = (not $blocked) and (not $no_run)
    let run: Captured = (if $ran {
        let t0: StartInstant = (date now)
        let out: Captured = (do { nu $script } | complete)
        $out | insert duration ((date now) - $t0)
    } else {
        {exit_code: -1, stdout: '', stderr: ''}
    })
    let failed: Flag = ($ran and ($run.exit_code != 0))

    # runtime suggestions (the error headline, external errors included)
    let runtimeSig: SignatureText = (if $failed { headline $run.stderr } else { '' })
    let runtimeHits: Suggestions = (brain-suggest $runtimeSig)

    let kept: KeptPath = (if (not $parses) or $failed or $keep { $script } else { '' })
    if $kept == '' { rm -rf $dir }

    # layer 5: render
    let report: Report = {
        ok: (not $blocked and (not $failed))
        parse_ok: $parses
        parse_errors: $parseErrors
        lint: $lint
        ran: $ran
        exit: (if $ran { $run.exit_code } else { null })
        duration: (if $ran { ($run.duration | into string) } else { '' })
        runtime_error: $runtimeSig
        suggestions: {
            gate: $gateHits
            runtime: $runtimeHits
        }
        script: $kept
        stdout: (if $ran { $run.stdout } else { '' })
        stderr: (if $ran { $run.stderr } else { '' })
    }
    if $json {
        print ($report | to json)
    } else {
        render-human $parses $caret $parseErrors $lint $gateHits $ran $run $failed $runtimeHits $kept $no_run
    }
    if $blocked or $failed { exit 1 }
}
