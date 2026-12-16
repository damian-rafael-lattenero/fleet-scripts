# lib/deploy-all.nu — the pure core of deploy-all.nu: the POSIX
# quote, the per-leg bash body, the scheduling plan as data (pnpm solo tracks
# + one chained gradle track, with the totality guard) and the status-file
# parse. The script keeps the mkdir/rm/bash effects.
#
# aliases: strict
# purity: strict

export type LegName = string
export type LegLabel = string
export type ScriptText = string
export type Args = list<string>
export type ArgText = string
export type LegKind = string
export type LegKinds = list<LegKind>
export type LogDir = path
export type NuBin = string
export type LogFile = string
export type ShellText = string
export type LogPath = string
export type StatusPath = string
export type PrefixText = string
export type AwkProgram = string
export type Parts = list<string>
export type WaveText = string
export type WaveTexts = list<WaveText>
export type UnknownLegs = list<LegName>
export type Code = int
export type Secs = int
export type MarkText = string
export type ExitNote = string
export type CompleteFlag = bool
export type StatusText = string
export type VerdictLine = string

export type DeployLeg = record<name: LegName, label: LegLabel, script: ScriptText, args: Args, kind: LegKind>
export type DeployWave = list<DeployLeg>
export type LegVerdict = record<leg: LegName, ok: bool, code: Code, secs: Secs, log: LogPath, tail: list<string>>
export type LegVerdicts = list<LegVerdict>
export type StatusRecord = record<code: Code, secs: Secs>
export type StatusParseRow = record<code: string, secs: string>
export type StatusParseRows = list<StatusParseRow>

# POSIX single-quote so a path/arg can never split or interpolate in the sh.
# pure
export def sh-quote [s: ScriptText]: nothing -> ShellText {
    "'" + ($s | str replace -a "'" "'\\''") + "'"
}

# One bash group per leg: the leg's stream goes to its log (raw) AND to this
# script's stdout (prefixed). `< /dev/null` is the SIGTTIN cure: a subshell is
# a background process group on the session TTY, and gradle's terminal probe
# (Jansi ioctl) would freeze the leg "Stopped" on a read (measured 15/11).
# NO trailing `&` — the caller owns the scheduling.
# pure
export def leg-body [leg: DeployLeg, logdir: LogDir, nu_bin: NuBin, log_file: LogFile]: nothing -> ShellText {
    let log: LogPath = (($logdir | path join $"($leg.name).log") | into string)
    let status: StatusPath = (($logdir | path join $"($leg.name).status") | into string)
    let prefix: PrefixText = $"[($leg.name)] "
    let awk: AwkProgram = '{printf "%s%s\n", p, $0; fflush()}'
    let args: ArgText = ($leg.args | each {|a| sh-quote $a} | str join ' ')
    let parts: Parts = [
        '('
        't0=$(date +%s);'
        (sh-quote $nu_bin)
        (sh-quote $leg.script)
        $args
        '> >('
        'tee -a' (sh-quote $log)
        '|'
        'awk' '-v' (sh-quote $"p=($prefix)") (sh-quote $awk)
        '|'
        'tee -a' (sh-quote $log_file)
        ')'
        '2>&1'
        '< /dev/null;'
        'code=$?; t1=$(date +%s);'
        'printf "%s %s\n" "$code" "$((t1-t0))" >' (sh-quote $status)
        ')'
    ]
    $parts | str join ' '
}

# The scheduling policy as data: the pnpm legs run each in their own
# background group; the gradle legs CHAIN inside ONE background group (the
# journal lock serialized them anyway — the chain removes the contention and
# the saturation timeouts without giving up the fork's parallelism).
# pure
export def wave-body [legs: DeployWave, logdir: LogDir, nu_bin: NuBin, log_file: LogFile]: nothing -> WaveText {
    # Totality: `kind` is data, so a typo'd kind would fall through both
    # tracks and the leg would never run — the plan says 4, the wave runs 3.
    let kinds: LegKinds = ["pnpm" "gradle"]
    let unknown: UnknownLegs = ($legs | where {|l| $l.kind not-in $kinds} | get name)
    if not ($unknown | is-empty) {
        error make {msg: $"unknown leg kind — not scheduled by any track: ($unknown | str join ', ')"}
    }
    let solo: WaveTexts = ($legs | where kind == "pnpm" | each {|leg| (leg-body $leg $logdir $nu_bin $log_file) + ' &' })
    let gradle: WaveTexts = ($legs | where kind == "gradle" | each {|leg| leg-body $leg $logdir $nu_bin $log_file })
    let parts: WaveTexts = ($solo
        | append (if ($gradle | is-empty) { [] } else { ['(' ] ++ $gradle ++ [') &'] }))
    $parts | flatten | str join (char nl)
}

# The fork-only --complete flag as a pure plan transform: fast is the
# default, so the other legs have no such concept and exactly the fork row
# changes; the plan order stays.
# pure
export def with-complete [legs: DeployWave, complete: CompleteFlag]: nothing -> DeployWave {
    if not $complete { return $legs }
    $legs | each {|leg| if $leg.name == "fork" { $leg | update args ["--quit" "--complete"] } else { $leg } }
}

# The status file's own format (code + secs): a named parse; anything
# malformed answers the never-finished sentinel (code -1, secs 0).
# pure
export def status-parse [text: StatusText]: nothing -> StatusRecord {
    let hit: StatusParseRows = ($text | parse -r '^\s*(?<code>-?\d+)\s+(?<secs>\d+)\s*$')
    if ($hit | is-empty) { return {code: -1, secs: 0} }
    {code: ($hit.0.code | into int), secs: ($hit.0.secs | into int)}
}

# One leg's summary line: the mark, the leg in its fixed column, the elapsed,
# and — only on a failure — the exit code AFTER the column. The code never
# enters the leg slot: a failed line reads "❌ bot      20s (exit 1)", never
# "❌ exit 1 bot" (the 5.8.0 wave's report, where the columns broke).
# pure
export def verdict-line [v: LegVerdict]: nothing -> VerdictLine {
    let mark: MarkText = (if $v.ok { "✅" } else { "❌" })
    # NOTE: never interpolate `(exit …)` — nushell evaluates it as the `exit`
    # command and kills the wave (measured while writing this helper).
    let exitnote: ExitNote = (if $v.ok { "" } else { " (exit " + ($v.code | into string) + ")" })
    $"($mark) ($v.leg | fill -a left -w 9)($v.secs)s($exitnote) — log: ($v.log)"
}
