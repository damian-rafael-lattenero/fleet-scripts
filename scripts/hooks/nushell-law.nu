#!/opt/homebrew/bin/nu
# PreToolUse(Bash): the Bash tool's mechanical laws as ONE priority table.
# The tool itself runs Nushell (fork build 2026-11-17: nu -l -c), so plain Nu
# needs NO wrapper — and there is no bash to reach for (owner order 26/11:
# "nu only"). Every row is a pattern that is NEVER valid nushell, or a law the
# parser cannot teach; the first matching row denies and its message names the
# nu form. Row order is precedence (the anti-patterns law: chains die, the
# table lives in row order). The rows are the bash-habit translations of
# nushell-kb/notes/bash-tool-laws.md — that note is their home.
#
# Rows (2026-11-27, owner order: prevent bash in all its forms, keep the good
# habits, teach at the moment of the mistake; 2026-12-08, owner order: sleep and
# while are FORBIDDEN in every language, no exception, no race gap):
#   bash-escape      — bash/zsh -c anywhere (sh -c mid-command is a container's business)
#   bad-sleep-unit   — a bare s is not a duration unit: it is 5sec
#   any-sleep        — ANY sleep is forbidden: the event is the only clock
#   while-loop       — while/loop is a busy wait: compose over values, or watch
#   paren-let        — a paren-wrapped let is ALWAYS a parse error
#   two-lets         — a second inline binding means STOP: write a .nu file
#   bash-redirect    — 2>/dev/null, 2>&1: the nu forms are out+err>, e>|, complete
#   literal-dollar   — a double-quoted string keeps the dollar literal
#   bash-export      — export F=1: the env is $env.F = 1
#   bash-exit-code   — the bash exit-code variable: $env.LAST_EXIT_CODE
#   sort-uniq        — sort -u : sort | uniq
#   mkdir-parents    — mkdir -p : parents are implicit
#   for-do-done      — for-in-do-done : for x in [...] { ... }
#   then-fi          — then/fi blocks : if (cond) { ... }
#   test-bracket     — the bracket test : path exists
#   caret-builtin    — the caret is for external binaries only
#   0.118 traps      — all 14 nu-law verdict-0118 traps hard-DENY in Bash too
#                      (owner order 2026-12-29: harden to the max, same rule names)
#   execution-policy — default foreground holds 10 seconds, then auto-backgrounds;
#                      explicit true detaches immediately; never poll its result
#   long-command     — the 2-minute law: a command DECLARED long (the script's
#                      own `# long:` header, or a known-long external) runs in
#                      `fleet tab`, never in the tool
#
# Never silent on deny: stderr = the reason the model reads. The ledger gets
# ONE line per deny; a failed ledger write never moves the verdict.
# Proven by tests/scripts/denial-ledger.nu (the hooks run for real).
#
# aliases: strict
# purity: strict

export type DenialsPath = path
export type SelfPath = path
export type LogPath = path
export type SessionId = string
export type HookName = string
export type RuleName = string
export type Language = string
export type TargetText = string
export type Line = string
export type CommandText = string
export type ToolName = string
export type MessageText = string
export type HookInput = string
export type Closure = closure
export type DenyRule = record<name: RuleName, when: Closure, says: MessageText>
export type DenyRules = list<DenyRule>
export type WarnRule = record<name: RuleName, when: Closure, says: MessageText>
export type WarnRules = list<WarnRule>
export type SleepUnit = oneof<string, nothing>
export type SleepMatch = record<n: string, u: SleepUnit>
export type SleepMatches = list<SleepMatch>
export type Factor = float
export type Offender = string
export type ScriptsDir = path
export type AnyPath = path
export type DeclaredFlag = bool
export type HeadText = string
export type ExemptFlag = bool
export type HitFlag = bool
export type RestText = string
export type VerbText = string
export type Word = string
export type Words = list<Word>
export type FirstText = string
export type SecondText = string
export type ScriptText = string
export type ForeignPattern = string
export type ForeignPatterns = list<ForeignPattern>
export type WhenRow = record<when: Closure, pick: Closure>
export type WhenRows = list<WhenRow>
export type PayloadText = string
export type CrossedFlag = bool
export type TmpPath = path
export type ActFlag = bool
export type Transform = record<act: ActFlag, script: oneof<TmpPath, nothing>>
export type BackgroundRequest = oneof<bool, nothing>
export type BackgroundFlag = bool
export type RewriteFlag = bool
export type BackgroundPlan = record<background: BackgroundFlag, rewrite: RewriteFlag>
export type WaitBudgetMs = int
export type BackgroundInput = record<command: CommandText, run_in_background: BackgroundFlag>
export type ForegroundInput = record<command: CommandText, run_in_background: BackgroundFlag, timeout: WaitBudgetMs>
export type UpdatedInput = oneof<BackgroundInput, ForegroundInput>

# Foreground is the default path: it holds the turn for at most 10 seconds and
# then the live process moves to the background. Explicit true detaches now;
# explicit false keeps the same 10-second foreground handoff.
# pure
export def background-plan [requested: BackgroundRequest]: nothing -> BackgroundPlan {
  {background: ($requested | default false), rewrite: ($requested == null)}
}

# A foreground command keeps the prompt for 10 seconds; the Bash lifecycle's
# auto_on_timeout then moves the live process to the background.
const FOREGROUND_WAIT_MS: WaitBudgetMs = 10_000

# boundary: the harness's PreToolUse event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const DENIALS: DenialsPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: every deny, warn and shell transform is a decision the
# model sees; the prompt timeline records the exact text.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# The denial ledger: ONE tab-separated line per deny (ts, session, hook, rule,
# language, target), written right before the deny. It never moves the
# verdict: a failed write is dropped and the deny goes out unchanged.
# effect: filesystem, date — appends the denial ledger
def log-denial [log: LogPath, sid: SessionId, hook: HookName, rule: RuleName, language: Language, target: TargetText]: nothing -> nothing {
  try {
    mkdir ($log | path dirname)
    let line: Line = ([(date now | format date '%FT%T%:z') $sid $hook $rule $language ($target | str replace -a "\t" ' ' | str replace -a "\n" ' ' | str replace -a "\r" ' ' | str substring 0..119)]
      | str join "\t")
    $"($line)\n" | save --append $log
  } catch { }
}

# The owner's 2026-12-08 law made the sleep threshold moot: any-sleep denies
# every duration, so the old long-sleep classifier is gone with its exception.

# ── the 2-minute law: a run DECLARED long leaves the tool ───────────────
const SCRIPTS_DIR: ScriptsDir = '/Users/lattenero/Scripts/scripts'

# A script declares itself long in its own header: `# long: <why>`. The scan
# reads the first 60 lines only; a header it cannot read never blocks a
# command (fail-open — a guard must not break legitimate work).
# effect: filesystem — reads the candidate script's head
def long-declared [p: AnyPath]: nothing -> DeclaredFlag {
  if not ($p | path exists) { return false }
  try {
    (open --raw $p | lines | first 60 | any {|l| $l =~ '^#\s*long:' })
  } catch { false }
}

# The reason a command is declared long: `fleet <verb>` or a nu-invoked script
# whose header declares it, or a foreign pattern no script can carry. Anchored
# at the command HEAD, so `rg deploy-all.nu` is a search, not a run.
# effect: filesystem — the declared-long header check
export def long-reason [cmd: CommandText]: nothing -> ScriptText {
  let head: HeadText = ($cmd | str trim)
  let fv: VerbText = ($head | parse -r '^fleet\s+(?<v>[a-z][a-z0-9-]*)' | get -o 0.v | default '')
  if ($fv | is-not-empty) and (long-declared ($SCRIPTS_DIR | path join $"($fv).nu")) {
    return $"fleet ($fv)"
  }
  let words: Words = ($head | split row ' ' | where {|w| not ($w | is-empty) })
  # the caret only marks an external for nu; the scan sees the bare binary
  let first: FirstText = (($words | get -o 0 | default '') | str replace --regex '^\^' '')
  let second: SecondText = ($words | skip 1 | where {|w| not ($w | str starts-with '-') } | get -o 0 | default '')
  let rows: WhenRows = [
    {when: {|| ($first | path parse | get extension | default '') == 'nu'}, pick: {|| $first}}
    {when: {|| $first =~ '(^|/)nu(-nightly)?$'}, pick: {|| $second}}
    {when: {|| true}, pick: {|| ''}}
  ]
  let script: ScriptText = ($rows | where {|r| do $r.when } | first | get pick | do $in)
  if ($script | str ends-with '.nu') and (long-declared ($script | str replace --regex '^~' $env.HOME | path expand)) {
    return $script
  }
  # A foreign long run stands at a command head, never in a quoted mention:
  # `git commit -m "gradle build"` is a message, not a run. Segments split on
  # the shell separators, and each pattern is anchored at its segment start.
  let segments: Words = ($head | split row --regex '[\n;]|&&|\|\||\|' | each {|s| $s | str trim })
  let foreign: ForeignPatterns = [
    '^(?:\S*/)?gradlew?\s+(?:-\S+\s+)*[^-\s]'
    '^pnpm\s+(?:install|i|add|build)\b'
    '^docker\s+(?:compose\s+)?(?:build|up)\b'
    '^git\s+clone\b'
    '^brew\s+(?:upgrade|update)\b'
    '^ollama\s+pull\b'
    '^agent-brain\s+(?:index|index-repos)\b'
  ]
  if ($segments | any {|s| $foreign | any {|r| $s =~ $r } }) { return 'foreign long run' }
  ''
}

# 0.118 streaming self-truncation: `$in` and `drop` stream, so an external
# reader piped straight into `save -f` of the same file can truncate before
# reading finishes. A `collect` between reader and `save` materializes first.
# pure
def save-force-target [seg: Word]: nothing -> Word {
  if not ($seg =~ '\bsave\b') { return '' }
  if not ($seg =~ '\s-f(\s|$)|\s--force(\s|$)') { return '' }
  ($seg | parse -r 'save\s+(?:-f\s+|--force\s+|--raw\s+)*["\x27]?(?<p>[^"\x27\s|]+)' | get -o 0.p | default '')
}

# pure
def cat-source [seg: Word]: nothing -> Word {
  ($seg | parse -r '^\^?cat\s+["\x27]?(?<p>[^"\x27\s|]+)' | get -o 0.p | default '')
}

# pure
def pipe-self-truncates [line: CommandText]: nothing -> HitFlag {
  let segs: Words = ($line | split row '|' | each {|s| $s | str trim })
  $segs | enumerate | where {|row|
    let dst: Word = (save-force-target $row.item)
    let before: Words = ($segs | take $row.index)
    let catMatch: HitFlag = ($before | each {|s| cat-source $s } | any {|p| ($p | is-not-empty) and ($p == $dst) })
    ($dst | is-not-empty) and $catMatch and not (($before | str join '|') | str contains 'collect')
  } | is-not-empty
}

# pure
export def external-self-truncates [cmd: CommandText]: nothing -> HitFlag {
  ($cmd | split row --regex '[;\n]' | any {|l| pipe-self-truncates $l })
}

export type PatternText = string
export type SpanDiffs = list<int>

# 0.118 countdown range at a pipeline/stage/in position (not in prose like a
# commit message mention), excluding slice lines.
# pure
export def bash-descending [cmd: CommandText]: nothing -> HitFlag {
  let sliceRe: PatternText = '\b(slice|str\s+substring|bytes\s+at|drop\s+nth|str\s+index-of|detect\s+columns)\b'
  let rangeRe: PatternText = '(?:^|[|;=(]\s*|\bin\s+)(?<a>\d{1,9})\.\.(?<b>\d{1,9})(?![\d.])'
  let clean: Words = ($cmd | lines | where {|l| (not (($l | str trim) | str starts-with '#')) and (not ($l =~ $sliceRe)) })
  let diffs: SpanDiffs = ($clean | each {|l|
    $l | parse -r $rangeRe | each {|r|
      ($r.a | into int) - ($r.b | into int)
    }
  } | flatten)
  $diffs | any {|d| $d > 0 }
}

# Per-line CSV/TSV check for Bash commands: every CSV/TSV read line carries
# its own --infer or conversion; the deprecated no-infer flag is a separate row.
# pure
export def bash-csv-untyped [cmd: CommandText]: nothing -> HitFlag {
  $cmd | lines | where {|l| not (($l | str trim) | str starts-with '#') } | any {|l|
    let raw: HitFlag = ($l =~ '(?:from\s+(?:csv|tsv)|open\s+[^\s|\n]+\.(?:csv|tsv))')
    let infer: HitFlag = ($l =~ '--infer\b')
    let convert: HitFlag = ($l =~ '\binto\s+(?:int|float|decimal)\b') or ($l =~ 'detect\s+type')
    $raw and (not $infer) and (not $convert)
  }
}

# Integer literal at the start of a pipeline stage into datetime without --unit.
# pure
export def bash-int-datetime-ns [cmd: CommandText]: nothing -> HitFlag {
  $cmd =~ '(?:^|[|;(=])\s*\d[\d_]*(?:\s*[+*]\s*[\d_]+)*\s*\|\s*into\s+datetime(?![^\n]*--unit)'
}

# The deny table, row order = precedence: bash escapes first, then the laws
# the parser cannot teach, then the bash habits that are never valid nushell.
# 0.118 rows mirror nu-law verdict-0118 one-for-one (same rule names and text)
# so inline Bash commands and .nu files share one 0.118 lockdown (owner 29/12).
# Each closure takes the command as its argument.
# pure
export def deny-rules []: nothing -> DenyRules {
  [
    {name: 'bash-escape'
     when: {|c: string| $c =~ '\b(bash|zsh)\s+-c\b' or $c =~ '(^|[;&|])\s*\^?sh\s+-c\b' }
     says: "⛔ The nu-only law (owner 26/11): NEVER bash or zsh, not even the caret-escaped form. A POSIX tool is a DIRECT external (caret git, caret rg, caret python3 -c, caret psql); a block that grows becomes a .nu or .py FILE that nu runs. Retry in nushell."}
    {name: 'bad-sleep-unit'
     when: {|c: string| $c =~ '(?i)(^|[;]\s*)sleep\s+\d+s\b' }
     says: "⛔ A bare `s` is NOT a duration unit — that sleep is a parse error. And sleep itself is FORBIDDEN (owner 2026-12-08, every language): the unit lesson does not make it legal. Replace the wait with `cmd | complete`, `job spawn` + `job recv --timeout`, `watch`, or `fleet tab await <label>`."}
    {name: 'any-sleep'
     when: {|c: string| $c =~ '(?i)(^|[;]\s*)sleep\b' }
     says: "⛔ Owner law (2026-12-08): sleep is FORBIDDEN, every language, every duration — the event is the only clock. Wait on the completion instead: `cmd | complete` (a child's exit), `job spawn` + `job recv --timeout` (the timeout raises → try/catch is the error branch), `watch <dir>` + `first` (a file event), or `fleet tab await <label> [--timeout 30sec] [--max 10min]` (run.status as the completion event, exponential budgets, no sleep)."}
    {name: 'file-poll'
     when: {|c: string| $c =~ '(?i)(^|[;{]\s*)(until|for)\b[^\n]*(path\s+(exists|type))' }
     says: "⛔ Reactive subscription law (owner 2026-12-08): a file creation is an EVENT — re-checking existence in a repetition is a poll. Subscribe instead: `await-created <path> <budget>` (watch + job recv --timeout, the deadline is the failure branch), `watch <dir> | first` inside `job spawn`, `wait-for-path` for sockets, or `fleet tab await <label>`. `path exists` stays legal as a one-shot precondition, never as a wait."}
    {name: 'while-loop'
     when: {|c: string| ($c =~ '(?i)(^|[;{]\s*)(while|until)\b') or ($c =~ '(?i)(^|[;{]\s*)loop\s*\{') }
     says: "⛔ Owner law (2026-12-08): `while`/`until`/`loop` are FORBIDDEN — a predicate loop is a busy wait with the sleep removed. Compose over the value instead: `each`/`reduce`/`any`/`fold` (early exit is `any`), a stream with `first`/`take`, or an event subscription: `watch … | first` inside `job spawn` with `job recv --timeout` as the deadline."}
    {name: 'long-command'
     when: {|c: string|
        let head: HeadText = ($c | str trim)
        let exempt: ExemptFlag = (($head =~ '^fleet\s+tab\b') or ($c =~ '--dry-run'))
        (not $exempt) and ((long-reason $c) | is-not-empty)
     }
     says: "⛔ The 2-minute law (owner 2026-12-05): a run that may exceed the Bash tool's 120 s budget never runs in the tool — a ZCode hang or restart kills its child tree and the work is lost. Retry as `fleet tab <label> \"<the same command>\"` with `run_in_background=false` (the launcher returns in under a second); then subscribe with a background `fleet tab await <label>` call. Creation of `~/.fleet/tabs/<label>/run.status` is the completion event: continue other work or end the turn, and its task notification wakes you. Never poll status. A `--dry-run` may stay in-session."}
    {name: 'paren-let'
     when: {|c: string| $c =~ '(?m)\(\s*let\b' }
     says: ("⛔ Paren-wrapped `let` law: `let` is a statement in Nushell — (le" + "t x = ...) is ALWAYS a parse error. THE fix: keep `let` at top level; the moment a payload needs a second binding, STOP and write a .nu script file. Retry as a script.")}
    {name: 'two-lets'
     when: {|c: string| ($c | parse -r '(?i)(?:^|;)\s*(?:let|mut)\s' | length) >= 2 }
     says: "⛔ One top-level `let` is fine inline; the moment a SECOND binding is needed, STOP — write a .nu script file (`nu script.nu`) and run that. Retry as a script."}
    {name: 'bash-redirect'
     when: {|c: string| $c =~ '\b[012]>(&[012]|/dev/null|/dev/)' }
     says: "⛔ Bash redirects do not exist here: `cmd out+err> file` merges streams, `cmd e>|` discards stderr, and `cmd | complete` hands stdout, stderr and exit_code to you as VALUES."}
    {name: 'stream-self-truncate'
     when: {|c: string| external-self-truncates $c }
     says: "⛔ 0.118 streaming self-truncation: `$in` and `drop` now stream, so an external `cat` piped straight into `save -f` of the SAME file can empty the file before reading finishes. Insert `collect` before `save` (and check the producer's `complete.exit_code` first), or write a temp file and `mv` it over the original."}
    {name: 'env-change-pwd-case'
     when: {|c: string| ($c =~ 'env_change\.pwd\b') or ($c =~ 'env_change\s*:\s*\{[^}]*\bpwd\s*:') }
     says: '⛔ 0.118 env_change key case — environment names are case-sensitive on macOS: the lowercase `pwd` key in `env_change` never runs on directory changes and prints an error on 0.118. Use capital `PWD` (`$env.config.hooks.env_change.PWD`).'}
    {name: 'descending-range-countdown'
     when: {|c: string| bash-descending $c }
     says: '⛔ 0.118 ranges count UP only — a countdown range at command position evaluates to an EMPTY list instead of counting down. To count down, count up and reverse (`1..5 | reverse`); in a slice use the slice command explicitly.'}
    {name: 'prompt-var-unseeded'
     when: {|c: string| ($c =~ '\$env\.(?:PROMPT_[A-Z_]+|TRANSIENT_PROMPT_[A-Z_]+)(?!\w)(?!\s*[=?:])') or ($c =~ '\$env\.config\.render_right_prompt_on_last_line(?!\w)(?!\s*[=+])') }
     says: '⛔ 0.118 prompt variables are no longer seeded at startup — reading an unset legacy `PROMPT` variable fails. Read `$env.config.prompt.left` (or `.right`, `.indicator`, `.transient.*`) instead, or probe with optional access (append `?` after the variable name) when checking a user override. For right-prompt placement use `prompt.render_right_on_last_line`.'}
    {name: 'sqlite-key-cve'
     when: {|c: string| ($c =~ '\binto\s+sqlite\b') or ($c =~ '\bstor\s+update\b') }
     says: '⛔ Open SQLite SQL injection CVEs on Nushell 0.118.0 (CVE-2026-160827 in the into-sqlite path and CVE-2026-160828 in the stor-update path; upstream fix PR #20113 is not in any stable release yet). Crafted record keys rewrite the SQL statement. Hard-blocked: write via parameterized psql or the sqlite3 CLI with an explicit identifier allowlist, or exchange CSV/JSON until a patched Nushell ships.'}
    {name: 'csv-no-infer-flag'
     when: {|c: string| $c =~ ('--no' + '-infer\b') }
     says: '⛔ 0.118 deprecated CSV/TSV no-infer flag — the legacy inference opt-out flag is deprecated and prints a parser deprecation warning on every run. Drop the flag (0.118 defaults to string fields) and convert numeric columns explicitly, or pass `--infer` to opt into type inference.'}
    {name: 'csv-string-fields'
     when: {|c: string| bash-csv-untyped $c }
     says: '⛔ 0.118 CSV/TSV fields default to strings — reading CSV/TSV without explicit type intent silently breaks numeric math, sort and typed joins (join keys now require matching types). Pass `--infer` on that read line to opt into inference, or run `into int` / `into float` / `detect type` on that line; each CSV read line must state its own intent.'}
    {name: 'env-name-case'
     when: {|c: string| $c =~ '\$env\.(?:Config|Pwd|pwd|Home|home|Term|term|User|user|Lang)\b' }
     says: '⛔ 0.118 environment names are case-sensitive on macOS — wrong-case env reads fail or return nothing. Only PATH, NO_COLOR, FORCE_COLOR and CLICOLOR stay case-insensitive. Use uppercase PWD, HOME, TERM, USER, LANG and lowercase `$env.config`, spelling each environment variable in its exact defined case.'}
    {name: 'date-format-zone-abbr'
     when: {|c: string| $c =~ 'format\s+date\s+["\x27][^"\x27\n]*%Z' }
     says: '⛔ 0.118 zone abbreviation format `%Z` — on zoned dates `%Z` prints an abbreviation like EDT rather than an unambiguous offset, and `%Z` changed meaning from 0.117. Format the numeric offset with `%:z` (for example -04:00) or the IANA zone name with `%:Q` (like America/New_York).'}
    {name: 'into-datetime-ns-default'
     when: {|c: string| bash-int-datetime-ns $c }
     says: '⛔ 0.118 integer into datetime needs `--unit` — a bare integer piped into datetime is read as NANOSECONDS (off by 1000x for epoch ms and 1000000x for epoch sec). Pass `--unit sec`, `--unit ms` or `--unit ns` explicitly, pipe a duration with a unit suffix, or parse a string with `--format`.'}
    {name: 'nucheck-examples-exec'
     when: {|c: string| $c =~ '\bnu-check\s+examples(?:\s|$)' }
     says: '⛔ nu-check bare-word examples argument trap — passing that bare word to nu-check imports the target and EXECUTES its export-env blocks on import, and exits 0 even when examples fail. Pass an explicit path with a slash prefix (for example ./examples or an absolute file path) and assert example statuses in a test.'}
    {name: 'range-step-interval'
     when: {|c: string| $c =~ '\bin\s+\d+\.\.\d+\.\.\d+' }
     says: '⛔ 0.118 stepped range is not an interval — testing membership with `in` on a range that has a step fails at runtime with nu::shell::range_with_step (ranges with `in` are continuous intervals). Spread the stepped range into a list first with [...(start..end..step)] or use an unstepped interval.'}
    {name: 'cell-path-types-disabled'
     when: {|c: string| $c =~ 'cell-path-types\s*=\s*false' }
     says: '⛔ 0.118 cell-path-types opt-out is forbidden here — turning `cell-path-types` to `false` restores silent unchecked cell paths and hides missing-field and type errors. Keep the default strict typecheck and use optional cell paths (`?`) plus explicit `default` where a field can be absent.'}
    {name: 'pattern-default-non-const'
     when: {|c: string| $c =~ '\b(?:let|const|mut)\s*\{[^}\n]*=\s*\$' }
     says: '⛔ 0.118 pattern default must be a parse-time constant — a runtime variable after `=` inside a destructuring pattern fails to parse (nu::shell::not_a_constant). Bind a `const` literal value for the default, or destructure with `?` and apply `default` on the binding in the body.'}
    {name: 'def-param-pattern'
     when: {|c: string| ($c =~ 'def\s+[\w\-!]+\s*\[\s*\{\s*\$') or ($c =~ 'def\s+[\w\-!]+\s*\[[^\]\n]*,\s*\{\s*\$') }
     says: '⛔ 0.118 command parameters cannot be patterns — a destructuring pattern in a `def` parameter list is a parse error (a command parameter must be a name). Take a named parameter annotated with a record alias and destructure it in the body.'}
    {name: 'literal-dollar'
     when: {|c: string| $c =~ '"\$[A-Z({]' }
     says: "⛔ A double-quoted string keeps the dollar LITERAL: \"v=$a\" prints v=$a. Interpolation is its own syntax — dollar-bracket-quote form — and the env is `$\"($env.HOME)/x\"`; a bash command-substitution is a value you compute first into a variable."}
    {name: 'bash-export'
     when: {|c: string| $c =~ '\bexport\s+[A-Za-z_][A-Za-z0-9_]*=' }
     says: "⛔ `export F=1` is bash: here the environment is `$env.F = 1` (and it dies with the call — pass what a child needs explicitly)."}
    {name: 'bash-exit-code'
     when: {|c: string| $c =~ '\$\?' }
     says: "⛔ The bash exit-code variable does not exist here: the code is `$env.LAST_EXIT_CODE` — or better, `cmd | complete` and read `.exit_code`."}
    {name: 'sort-uniq'
     when: {|c: string| $c =~ '\bsort\s+-[a-zA-Z]*u' }
     says: "⛔ `sort -u` is bash: nushell dedupes with `sort | uniq` (or `sort-by` first for keyed sorts)."}
    {name: 'mkdir-parents'
     when: {|c: string| $c =~ '\bmkdir\s+-[a-zA-Z]*p' }
     says: "⛔ `mkdir -p` is bash: nushell's `mkdir` makes parents implicitly and takes several dirs at once — `mkdir a/b c`."}
    {name: 'for-do-done'
     when: {|c: string| $c =~ '\bfor\s+\w+\s+in\b.*;\s*do\b' }
     says: "⛔ for-in-do-done is bash: nushell is `for x in [1 2 3] { print $x }` — and a list plus `each` is usually clearer."}
    {name: 'then-fi'
     when: {|c: string| $c =~ ';\s*then\b' }
     says: "⛔ `if …; then …; fi` is bash: nushell is `if (cond) { … } else { … }` — blocks, no keywords."}
    {name: 'test-bracket'
     when: {|c: string| $c =~ '\[\s*-[a-zA-Z]' }
     says: "⛔ The bracket test is bash: nushell asks the value — `('x' | path exists)`, `($x == 'y')`, `($x | is-empty)`."}
    {name: 'caret-builtin'
     when: {|c: string| $c =~ '\^(str|into|split|get|select|save|lines|first|last|each|where|reduce|append|default|parse|describe|update|insert|upsert|flatten|skip|take|chunks|sort-by|group-by|any|all|wrap|transpose|scope|random|complete|ignore|table|hash|encode|decode|ansi|char|format|math|sort)\b' }
     says: "⛔ The caret is for EXTERNAL binaries only (caret git, caret rg); nushell builtins are called bare — `str trim`, not caret str."}
  ]
}

# The warn table is gone with the exception it protected: the owner's
# 2026-12-08 law denies every sleep, so there is no sub-10 s shape left to warn
# about — `any-sleep` denies it and names the event-bound replacement.

# double-quoted payload WITHOUT double backslash (unescape order is untractable; that case fails loud and gets fixed by hand)
# effect: filesystem — writes the payload to a unique temp script
export def transform-inline [cmd: CommandText]: nothing -> Transform {
  let m: PayloadText = ($cmd | parse -r '(?s)^\s*nu\s+(?:-c|--commands)\s+"(?<payload>.+)"\s*$' | get -o 0.payload | default '')
  # The WHOLE command must be exactly ONE payload: the greedy .+ slices a
  # compound `nu -c "x" ; other "y"` to the LAST quote, and the gate would
  # then execute a different program than the one issued (measured 29/11).
  # A quote anywhere inside the slice means the slice crossed a boundary —
  # leave the command untouched; it runs exactly as issued (honest, just
  # unoptimized), the same ruling as the double-backslash case.
  let crossed: CrossedFlag = ($m =~ '"')
  if ($m | is-empty) or ($m =~ '\\\\') or $crossed {
    {act: false, script: null}
  } else {
    # a UNIQUE file per call: the shared md5 name raced two sessions issuing
    # the same payload — one save -f while the other ran it (measured 29/11)
    let scriptPath: TmpPath = (mktemp --tmpdir --suffix .nu)
    $m | save -f $scriptPath
    {act: true, script: $scriptPath}
  }
}

# Apply the execution policy and the independent inline rewrite without changing
# an explicit mode: foreground is capped at 10 s, background keeps no cap.
# pure
export def apply-policy [raw: HookPayload, execution: BackgroundPlan, t: Transform]: nothing -> UpdatedInput {
  let withMode: HookPayload = (if $execution.rewrite {
    $raw | get tool_input | insert run_in_background $execution.background
  } else {
    $raw | get tool_input
  })
  let withBudget: HookPayload = (if ($execution.background == false) {
    $withMode | upsert timeout $FOREGROUND_WAIT_MS
  } else {
    $withMode
  })
  if $t.act { $withBudget | update command $"nu ($t.script)" } else { $withBudget }
}

# The trace says exactly which policy fired; no output means no input changed.
# pure
export def transform-reason [execution: BackgroundPlan, t: Transform]: nothing -> MessageText {
  let rows: WhenRows = [
    {when: {|| not $execution.background}
     pick: {|| $"foreground execution is capped at ($FOREGROUND_WAIT_MS / 1000) seconds, then the live process moves to the background"}}
    {when: {|| $t.act}
     pick: {|| 'double-quoted payload converted to a script; explicit background stays detached'}}
    {when: {|| true}
     pick: {|| 'execution policy applied'}}
  ]
  $rows | where {|r| do $r.when } | first | get pick | do $in
}

# effect: stdin, filesystem, trace, stdout — the Bash-tool law gate
def main [--log: LogPath = $DENIALS]: HookInput -> nothing {
  let raw: HookPayload = (try { $in | from json } catch { null })
  let d: MessageText = ($raw | describe)
  if not ($d starts-with 'record') { exit 0 }
  let cmd: CommandText = ($raw | get -o tool_input.command | default '')
  if ($cmd | is-empty) { exit 0 }
  let sid: SessionId = ($raw | get -o session_id | default '')
  let tool: ToolName = ($raw | get -o tool_name | default 'Bash')
  let requestedValue: HookPayload = ($raw | get -o tool_input.run_in_background)
  let requested: BackgroundRequest = (if (($requestedValue | describe) == 'bool') { $requestedValue } else { null })
  let execution: BackgroundPlan = (background-plan $requested)

  # The table decides: the FIRST matching row denies, its message teaches.
  let hits: DenyRules = (deny-rules | where {|r| try { do $r.when $cmd } catch { false } })
  if not ($hits | is-empty) {
    let hit: DenyRule = ($hits | first)
    log-denial $log $sid 'nushell-law' $hit.name 'shell' $cmd
    let msg: MessageText = (match $hit.name {
      'long-command' => ("⛔ Declared long: " + (long-reason $cmd) + (char nl) + $hit.says)
      _ => $hit.says
    })
    trace-event $sid 'nushell-law' 'deny' $cmd --tool $tool --failed --text $msg
    print -e $msg
    exit 2
  }

  let t: Transform = (transform-inline $cmd)
  if ($execution.rewrite or $t.act or ($execution.background == false)) {
    let updated: UpdatedInput = (apply-policy $raw $execution $t)
    let traceText: MessageText = (transform-reason $execution $t)
    trace-event $sid 'nushell-law' 'transform' $cmd --tool $tool --chars ($t.script | default '' | str length) --text $traceText
    print ({ hookSpecificOutput: {
      hookEventName: 'PreToolUse'
      permissionDecision: 'allow'
      permissionDecisionReason: 'Nushell execution policy applied: foreground waits at most 10 seconds, then the live process moves to the background'
      updatedInput: $updated
    } } | to json -r | print)
  }
  exit 0
}
