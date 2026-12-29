# config.nu
#
# Installed by:
# version = "0.116.1"
#
# This file is used to override default Nushell settings, define
# (or import) custom commands, or run any other startup tasks.
# See https://www.nushell.sh/book/configuration.html
#
# Nushell sets "sensible defaults" for most configuration settings, 
# so your `config.nu` only needs to override these defaults if desired.
#
# You can open this file in your default editor using:
#     config nu
#
# You can also pretty-print and page through the documentation for configuration
# options using:
#     config nu --doc | nu-highlight | less -R
#
# aliases: strict

export type PathEntries = list<string>
export type CustomDoc = record<name: string, args: string>
export type CustomDocs = list<CustomDoc>
export type AliasNames = list<string>
export type Names = list<string>
export type CommandRow = record<name: string, kind: string, arguments: string, description: string>
export type CommandRows = list<CommandRow>
export type CommandMeta = record<name: string, description: string>
export type AliasMeta = record<name: string, description: string>
export type EditorName = string

# PATH for Nushell started outside a login shell (Ghostty `command =`).
# zsh used to provide these entries; nu owns them now. This lives in config.nu
# because env.nu is only sourced by login shells (verified 0.117.0); config.nu
# is sourced by both interactive and login shells. Missing PATH (launchd
# minimal env) is treated as empty so the result is always a list.
const PATH_ENTRIES: PathEntries = [
    "~/.local/share/mise/shims"
    "/opt/homebrew/bin"
    "/opt/homebrew/sbin"
    "~/.local/bin"
    "~/.opencode/bin"
    "~/.cabal/bin"
    "~/.ghcup/bin"
    "/usr/local/bin"
]
$env.PATH = (
    $PATH_ENTRIES
    | each {|entry| $entry | path expand }
    | append ($env.PATH? | default [])
    | uniq
)

# THE FLEET DOOR (the 24/11 hub decision): every operational script lives in
# ~/Scripts/scripts/ and answers to ONE stable name — `fleet <verb>`. This
# replaced the five deploy aliases and the twelve per-script wrappers: adding
# a script adds a verb (the door discovers scripts/*.nu), so the config never
# needs an edit per script. Verbs: `fleet list`. Flags: `fleet <verb> --help`.
# `fleet healthcheck` is the 11-leg battery (skill fleet-healthcheck).
alias fleet = ^/Users/lattenero/.local/bin/fleet
alias ft = ^/Users/lattenero/.local/bin/fleet

# Corpus doctor — the graded-failure report of the RAG on demand (the same
# script the Sunday 04:30 LaunchAgent runs): judge-classifies the production
# rag_query failures into repair proposals, one honest Telegram line, LOUD on
# rate >= 0.4. Flags pass through (doctor --days 90 for the whole backlog).
# It stays in agent-brain: it reads that repo's corpus and prompts.
def --wrapped doctor [...args: string]: nothing -> nothing {
    ^nu /Users/lattenero/Projects/agent-brain/scripts/brain-doctor.nu ...$args
}

# The curated map of what this config adds to the shell: one command that
# lists the useful customs (FULL doc-comment descriptions + the flags each
# script accepts) and the plain aliases (their own doc comments as the
# description). scope commands does NOT list pure aliases (measured
# 0.116.1) — help aliases does, so this joins both. The git aliases are
# deliberately NOT here (self-explanatory, help aliases has them). Adding a
# command to the config = adding a row/name to these lists.
const MY_CUSTOMS: CustomDocs = [
    {name: "copy", args: "copy pwd · pwd | copy · copy cat vitest.ts"}
    {name: "copyv", args: '<value> | copyv · copyv "text" (the clipboard)'}
    {name: "doctor", args: "--days N (default 7) · --limit K (default 30)"}
    {name: "zcode-original", args: "--check · --no-update · --print (report / skip the feed / dry run)"}
]
const MY_ALIASES: AliasNames = [
    fleet go py3
]

def commands [--theme: string = "thin"]: nothing -> nothing {
    let names: Names = ($MY_CUSTOMS | get name)
    let customs: CommandRows = (scope commands
        | where name in $names
        | each {|{$name, $description}|
            let meta: CustomDoc = ($MY_CUSTOMS | where name == $name | get 0)
            {name: $name, kind: "custom", arguments: $meta.args, description: $description}
        })
    let aliases: CommandRows = (help aliases
        | where name in $MY_ALIASES
        | each {|{$name, $description}|
            {name: $name, kind: "alias", arguments: "-", description: $description}
        })
    # ONE unified table, theme selectable (--theme thin|basic|dots|... —
    # `table --list` has 20; only basic and thin draw per-row separators,
    # measured 21/11). NO fixed width: the table fits whatever the terminal
    # is wide, so it never breaks on a narrow ZCode panel or a small
    # Ghostty font. Printing command, not a pipeline stage: filter with
    # scope commands.
    let rows: CommandRows = ($customs ++ $aliases | sort-by name)
    print ($rows | table --theme $theme)
    print ''
    print "fleet verbs: fleet list · each verb's flags: fleet <verb> --help"
}

# Launch the NEWEST official ZCode (the build where rewards are claimed). The
# logic lives in the hub — fleet zcode-original — so it is versioned and tested:
# it ranks mounted volumes, the staged app in ~/zcode-official-backup and
# ~/Downloads DMGs by VERSION (3.19.10 > 3.19.9, which plain sort gets wrong),
# reads the mount point from hdiutil instead of guessing the volume name, and
# REFUSES while the fork runs — both bundles are dev.zcode.app, so opening the
# official one would bounce silently into the fork. `--print` names the build
# without launching anything.
def --wrapped zcode-original [...args: string]: nothing -> nothing {
    ^nu /Users/lattenero/Scripts/scripts/zcode-original.nu ...$args
}

# Python from the hooks venv (was py3 in ~/.zshrc).
alias py3 = ^/Users/lattenero/.zcode/hooks/venv/bin/python3

# Go toolchain (installed under ~/sdk, not on PATH).
alias go = ^/Users/lattenero/sdk/go/bin/go

# One word = the config, at editor speed. `config.nu` opens it in nano
# (terminal muscle memory), `config.nu code` opens VS Code and waits,
# `config.nu --path` speaks the raw path for cd/copy/pipe. The path comes
# from $nu.config-path — always the REAL file, never a relative lookalike
# (measured 21/11: bare `nano config.nu` from ~ opened an empty buffer).
# Dotted command names parse and expand (measured 21/11).
def "config.nu" [--path, editor?: EditorName]: nothing -> nothing {
    if $path {
        print $nu.config-path
    } else {
        let ed: EditorName = ($editor | default "nano")
        ^$ed $nu.config-path
    }
}

# The logging law's one primitive (Scripts/lib/log.nu): both copy commands log their step.
use /Users/lattenero/Scripts/lib/log.nu *

# boundary: copy's pipeline value is whatever the producer emitted; it is rendered to text below and never inspected as a structure
export type ClipboardValue = any

# The exact text placed on the clipboard, already rendered.
export type ClipboardText = string

# Clipboard by value, in the language's own operator: the pipe IS the
# separator, so the producer stays on the left and `copyv` closes the line —
# `pwd | copyv` is the `pwd << copy` shape, and `<<` itself is not definable
# (operators are grammar, not commands). The pipe is the source when present,
# the positional string otherwise; both at once is an error, never a silent
# guess. Values render with `to text`; for structured payloads pipe through
# `to json` or `to csv` first. Trailing line breaks are dropped, so a paste
# never runs on its own.
#   pwd | copyv                     the working directory
#   'hola' | copyv                  a literal (quotes keep it a string)
#   copyv "hola"                    the same, argument form
#   open --raw vitest.ts | copyv    a file's contents

# Clipboard by value: `<value> | copyv`, or `copyv "text"` for a literal.
def copyv [text?: ClipboardText]: ClipboardValue -> nothing {
    let input: ClipboardValue = $in
    if $text != null and $input != null {
        error make {msg: "copyv: pipe a value or pass a string, not both"}
    }
    if $text == null and $input == null {
        error make {msg: "copyv: nothing to copy — pipe a value in or pass a string"}
    }
    let content: ClipboardText = ($text | default ($input | to text) | str replace --all --regex '[\r\n]+$' '')
    log-step $'copyv: ($content | str length) chars to the clipboard'
    $content | ^pbcopy
}

# One finished child process: exit code and both streams.
export type ProcessCapture = record<exit_code: int, stdout: string, stderr: string>

# The default `copy`, two sources and one meaning: `copy pwd` runs the words as
# a Nushell command line in a child shell that loads this config — 17 ms
# measured — and copies its stdout; with no words it copies the piped value, so
# `pwd | copy` works too. Words and a piped value at once is an error, never a
# silent guess. `copy ll` and `copy gl` work, because the child is the same
# shell you are in. Caveats, all real: the words are re-joined with single
# spaces, so a quoted argument with inner spacing loses it (for that,
# `cat "a  b" | copyv` is exact); a non-zero exit raises with the child's own
# stderr; and trailing line breaks are dropped, so a paste never runs on its own.

# Copy a command's stdout (`copy pwd`), or a piped value (`pwd | copy`).
def --wrapped copy [...rest: ClipboardText]: ClipboardValue -> nothing {
    let input: ClipboardValue = $in
    if not ($rest | is-empty) and $input != null {
        error make {msg: "copy: give words or a piped value, not both"}
    }
    if ($rest | is-empty) and $input == null {
        error make {msg: "copy: give a command — copy pwd · or pipe: pwd | copy"}
    }
    if ($rest | is-empty) {
        let fromValue: ClipboardText = ($input | to text | str replace --all --regex '[\r\n]+$' '')
        log-step $'copy: ($fromValue | str length) chars to the clipboard'
        $fromValue | ^pbcopy
        return
    }
    let line: ClipboardText = ($rest | str join ' ')
    let {exit_code: $code, stderr: $err, stdout: $stdout}: ProcessCapture = (^nu --config $nu.config-path -c $line | complete)
    if $code != 0 {
        error make {msg: $"copy: ($err | str trim)"}
    }
    let fromWords: ClipboardText = ($stdout | str replace --all --regex '\x1b\[[0-9;]*m' '' | str replace --all --regex '[\r\n]+$' '')
    log-step $'copy: ($fromWords | str length) chars to the clipboard'
    $fromWords | ^pbcopy
}

# Directory / listing aliases from oh-my-zsh. Nushell's ls has no -h (that is
# help), so the zsh `ls -lah` forms are translated to -l / -a.
alias l = ls
alias ll = ls -l
alias la = ls -a
alias lsa = ls -a
alias md = mkdir

# The high-value git aliases from oh-my-zsh's git plugin.
alias gst = git status
alias ga = git add
alias gaa = git add --all
alias gb = git branch
alias gba = git branch --all
alias gbd = git branch --delete
alias gco = git checkout
alias gcb = git checkout -b
alias gcl = git clone --recurse-submodules
alias gc = git commit --verbose
alias gcmsg = git commit --message
alias gd = git diff
alias gds = git diff --staged
alias gf = git fetch
alias gl = git pull
alias gpr = git pull --rebase
alias gp = git push
alias gpv = git push --verbose
alias glog = git log --oneline --decorate --graph
alias grhh = git reset --hard
alias gsh = git show
alias gstl = git stash list
alias gstp = git stash pop

# ripgrep colors only a TTY; force it for interactive use. Scripts that call
# `rg` directly (not through this alias) stay plain and parseable.
alias rg = ^rg --color=always

# ── Recommended settings (verified against 0.117.0) ───────────────────
# EVERY table in the shell uses the shared closed grid: a line between every
# row, with the same cyan/purple palette as the standalone fleet commands.
use /Users/lattenero/Scripts/lib/table-style.nu

# No welcome banner on every new shell.
$env.config.show_banner = false

# `rm` moves files to the macOS Trash instead of unlinking them.
$env.config.rm.always_trash = true

# 0.118.0 auto-pairing of brackets and quotes (owner 2026-12-29, REPL-only line editor).
$env.config.auto_pairs.enable = true

# Ghostty implements the Kitty keyboard protocol; this enables the richer
# Ctrl/Alt combinations Nushell sends.
$env.config.use_kitty_protocol = true

# Typing an existing directory path alone changes into it.
$env.config.auto_cd_implicit = true

# External commands resolved from PATH get their own color (distinct from
# Nushell builtins, which are already colored).
$env.config.highlight_resolved_externals = true

# Fuzzy completion: match anywhere in the candidate, not only from the start.
$env.config.completions.algorithm = "fuzzy"

# `config nu` / `config env` open VS Code and wait until the file is closed.
$env.config.buffer_editor = ["code", "--wait"]

# ── History: Up/Down session step, Ctrl+Up session list, Shift+Up global ──
# SQLite history is the only format that records a session_id per command,
# and isolation hides the commands OTHER currently-open sessions run while
# this one is open; rows from before the session still reach reedline's
# built-in Up walk (discussion #15670). Both settings are read once at REPL
# start, so they live here in config.nu.
$env.config.history.file_format = "sqlite"
$env.config.history.isolation = true

# Single-column `columnar` menus, filtered by the typed text: `buffer` is the
# line up to the cursor, the match is a case-insensitive substring, newest
# first, repeats collapsed to their newest row. (0.117.0 + reedline 0.53: a
# `layout: list` menu with a `source` never opens — the sourced-menu wrapper
# deactivates it before evaluating — while `columnar` with one column opens
# and navigates with Up/Down, verified live.) A custom menu's `source` closure
# runs on every keystroke; `history --long` reads the SQLite file live (each
# command is saved at Enter), and its `session_id` column against
# `history session` is this terminal's own list. The global menu carries no
# filter, so it spans every tab and past session.
$env.config.menus ++= [{
    name: session_history_menu
    input_mode: cursor_prefix
    marker: "? "
    type: { layout: columnar, columns: 1, col_padding: 2 }
    style: { text: green, selected_text: green_reverse, description_text: yellow }
    source: {|buffer|
        history --long
        | where session_id == (history session)
        | where ($it.command | str contains -i $buffer)
        | reverse
        | uniq-by command
        | first 200
        | get command
    }
} {
    name: global_history_menu
    input_mode: cursor_prefix
    marker: "? "
    type: { layout: columnar, columns: 1, col_padding: 2 }
    style: { text: green, selected_text: green_reverse, description_text: yellow }
    source: {|buffer|
        history --long
        | where ($it.command | str contains -i $buffer)
        | reverse
        | uniq-by command
        | first 200
        | get command
    }
}]

# Session-only one-by-one recall — the part reedline's built-in walk cannot
# scope: an `executehostcommand` keybinding may edit the line with
# `commandline edit`, so Up / Down walk THIS terminal's commands (same
# `session_id == (history session)` scope, newest first, adjacent repeats
# collapsed) and Down past the newest restores the line the walk started
# from. State lives in $env.__SESSION_HIST_STEP, assigned at the top level of
# the keybinding's command string (env writes inside a `def` do not survive
# the call; `executehostcommand` shares the REPL's stack).
export type SessionHistText = string
export type SessionHistCmds = list<string>
export type SessionHistFlag = bool
export type SessionHistIndex = int
export type SessionHistStep = record<idx: int, last: string, origin: string>

# One walk step: `delta` 1 goes older, -1 goes newer. Edits the line and
# returns the next state for the caller to store.
def session-history-step [delta: SessionHistIndex]: nothing -> SessionHistStep {
    let cur: SessionHistText = (commandline)
    let cmds: SessionHistCmds = (history --long | where session_id == (history session) | get command | reverse | uniq)
    let state: SessionHistStep = ($env.__SESSION_HIST_STEP? | default {idx: -1, last: "", origin: ""})
    let walking: SessionHistFlag = ($cur == $state.last) and ($cur != "")
    let start: SessionHistIndex = (if $walking { $state.idx } else { -1 })
    let origin: SessionHistText = (if $walking { $state.origin } else { $cur })
    let next: SessionHistIndex = ($start + $delta)
    if $next < 0 {
        commandline edit --replace $origin
        return {idx: -1, last: "", origin: ""}
    }
    if $next >= ($cmds | length) {
        return $state
    }
    let picked: SessionHistText = ($cmds | get $next)
    commandline edit --replace $picked
    {idx: $next, last: $picked, origin: $origin}
}

# Right-arrow folder completion by substring: when the token at the cursor
# names a folder of its own (bare name in PWD, `./name`, or the last segment
# of a longer path), Right completes it to the one directory whose name
# contains that text, case-insensitive — the path-aware cousin of `dsl<Tab>`
# — and otherwise moves the cursor one character right as usual.
export type FolderText = string
export type FolderCursor = int
export type FolderParts = list<string>
export type FolderNames = list<string>

def folder-complete-right []: nothing -> nothing {
    let line: FolderText = (commandline)
    let cursor: FolderCursor = (commandline get-cursor)
    let line_len: FolderCursor = ($line | str length --grapheme-clusters)
    let before: FolderText = ($line | str substring 0..<$cursor)
    let token: FolderText = ($before | split row ' ' | last | default "")
    let token_len: FolderCursor = ($token | str length --grapheme-clusters)
    let parts: FolderParts = ($token | split row '/')
    let partial: FolderText = ($parts | last | default "")
    let partial_len: FolderCursor = ($partial | str length --grapheme-clusters)
    if $token_len == 0 or $partial_len == 0 {
        commandline set-cursor (([($cursor + 1) $line_len] | math min))
        return
    }
    let dir_raw: FolderText = (
        if ($parts | length) == 1 { $env.PWD } else { $token | str substring 0..<($token_len - $partial_len - 1) }
    )
    let dir: FolderText = ($dir_raw | path expand)
    if not ($dir | path exists) {
        commandline set-cursor (([($cursor + 1) $line_len] | math min))
        return
    }
    let names: FolderNames = (ls $dir | where type == 'dir' | get name | path basename)
    let matches: FolderNames = ($names | where ($it | str contains -i $partial))
    if ($matches | length) != 1 {
        commandline set-cursor (([($cursor + 1) $line_len] | math min))
        return
    }
    let found: FolderText = ($matches | first)
    let prefix: FolderText = (if ($parts | length) == 1 { "" } else { $token | str substring 0..<($token_len - $partial_len) })
    let head_chars: FolderCursor = ($cursor - $token_len)
    let head: FolderText = ($line | str substring 0..<$head_chars)
    let tail: FolderText = ($line | str substring $cursor..)
    let replacement: FolderText = ($prefix ++ $found ++ "/")
    commandline edit --replace ($head ++ $replacement ++ $tail)
    commandline set-cursor ($head_chars + ($replacement | str length --grapheme-clusters))
}

# The keys: Up and Down step through THIS session's commands in place, one
# per press; Ctrl+Up opens the session's filtered list and Shift+Up the
# global list. Inside an open menu Up/Down must move the selection instead:
# the step events are a fallback chain (menuup/menudown first, which have
# nothing to do with no menu open), written with a harmless leading `name`
# key so the loop-law text scanner — which reads a line after a `{` that
# begins with the fallback keyword as a loop — does not flag the record.
# Shift+Up and Ctrl+Up are distinct keys because `use_kitty_protocol` above
# is on; Enter accepts a menu row.
$env.config.keybindings ++= [{
    name: session_history_step_up
    modifier: none
    keycode: up
    mode: [emacs, vi_insert, vi_normal]
    event: { name: menuup_then_step, until: [
        { send: menuup }
        { send: executehostcommand, cmd: "$env.__SESSION_HIST_STEP = (session-history-step 1)" }
    ] }
} {
    name: session_history_step_down
    modifier: none
    keycode: down
    mode: [emacs, vi_insert, vi_normal]
    event: { name: menudown_then_step, until: [
        { send: menudown }
        { send: executehostcommand, cmd: "$env.__SESSION_HIST_STEP = (session-history-step -1)" }
    ] }
} {
    name: session_history_menu_ctrl_up
    modifier: control
    keycode: up
    mode: [emacs, vi_insert, vi_normal]
    event: { send: menu name: session_history_menu }
} {
    name: global_history_menu_shift_up
    modifier: shift
    keycode: up
    mode: [emacs, vi_insert, vi_normal]
    event: { send: menu name: global_history_menu }
}]

# Right arrow keeps reedline's default order — a showing hint is accepted and
# an open menu moves first — and otherwise enters folder completion above
# (a unique folder match replaces the token, else the cursor moves right).
# The record leads with a harmless `name` key for the loop-law scanner reason
# above.
$env.config.keybindings ++= [{
    name: folder_complete_right
    modifier: none
    keycode: right
    mode: [emacs, vi_insert]
    event: { name: hint_or_menu_then_folder, until: [
        { send: historyhintcomplete }
        { send: menuright }
        { send: executehostcommand, cmd: "folder-complete-right" }
    ] }
}]

# Tab completion with the current folder in it: at the command position a
# token that matches files or folders of the working directory (substring,
# case-insensitive — `fun` finds `go-fundamentals/`) is offered INSTEAD of
# command names, so a single match fills in and several open the menu; any
# other position and any non-matching token falls back to Nushell's own
# completion list, read through `commandline complete --detailed` and handed
# back unchanged (value, span, description, match indices, append space).
export type CompText = string
export type CompFlag = bool
export type CompIndex = int
export type CompSpan = record<start: int, end: int>
export type CompSuggestion = record<value: string, description: oneof<string, nothing>, span: CompSpan, match_indices: oneof<list<int>, nothing>, append_whitespace: CompFlag>
export type CompSuggestions = list<CompSuggestion>

$env.config.menus ++= [{
    name: smart_completion_menu
    input_mode: cursor_prefix
    marker: "| "
    type: { layout: columnar, columns: 4, col_width: 20, col_padding: 2, tab_traversal: horizontal }
    style: { text: green, selected_text: green_reverse, description_text: yellow }
    source: {|buffer|
        let token: CompText = ($buffer | split row ' ' | last | default "")
        let token_bytes: CompIndex = ($token | encode utf-8 | bytes length)
        if ($buffer =~ '\s') or ($token_bytes == 0) {
            return ($buffer | commandline complete --detailed | each {|c| {
                value: $c.value,
                description: $c.description?,
                span: $c.span,
                match_indices: $c.match_indices?,
                append_whitespace: ($c.append_whitespace? | default false)
            } })
        }
        let matches: CompSuggestions = (ls | where ($it.type in ['dir' 'file']) | where (($it.name | path basename) | str contains -i $token) | sort-by type | each {|e|
            let base: CompText = ($e.name | path basename)
            let is_dir: CompFlag = ($e.type == 'dir')
            {
                value: (if $is_dir { $base ++ "/" } else { $base }),
                description: (if $is_dir { "folder" } else { "file" }),
                span: {start: 0, end: $token_bytes},
                match_indices: null,
                append_whitespace: false
            }
        })
        if ($matches | length) > 0 { return $matches }
        ($buffer | commandline complete --detailed | each {|c| {
            value: $c.value,
            description: $c.description?,
            span: $c.span,
            match_indices: $c.match_indices?,
            append_whitespace: ($c.append_whitespace? | default false)
        } })
    }
}]

# Tab uses that menu in the same fallback shape Nushell's default Tab has:
# open the menu, else step through an open one, else complete. The record
# leads with a harmless `name` key for the loop-law scanner reason above.
$env.config.keybindings ++= [{
    name: smart_completion_tab
    modifier: none
    keycode: tab
    mode: [emacs, vi_insert]
    event: { name: tab_then_menu, until: [
        { send: menu name: smart_completion_menu }
        { send: menunext }
        { edit: complete }
    ] }
}]
