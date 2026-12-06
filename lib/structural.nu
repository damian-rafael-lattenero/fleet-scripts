# structural.nu — the owner's proof for effect-only scripts (the law's mode B):
# they PARSE, the interpreter their shebang names EXISTS, and they do not
# import what the 24/11 restructure moved (a stale absolute path is a script
# that will die at 04:00 under launchd, where nobody is watching).
#
# aliases: strict
#
# That is exactly as far as a generic proof can go without the script's own
# semantics; anything richer belongs to the script's own test. The core takes
# paths and answers findings; the effects are the file reads, nu-check and
# which calls at this edge.

export type FilePath = string
export type Files = list<FilePath>
export type SourceText = string
export type ReasonText = string
export type DetailText = string
export type InterpreterPath = string
export type StaleMarker = string
export type StaleMarkers = list<StaleMarker>
export type Flag = bool
export type Finding = record<path: FilePath, reason: ReasonText, detail: DetailText>
export type Findings = list<Finding>

const STALE: StaleMarkers = [
    'Projects/nushell-fp/'
    'zcode-bot-kotlin/scripts/lib/deploy.nu'
]

def shebang [src: SourceText]: nothing -> InterpreterPath {
    let first: SourceText = ($src | lines | first | default "")
    if $first =~ '^#!' { $first | str replace --regex '^#!' '' | str trim } else { '' }
}

# A shebang is honest when its interpreter resolves: an absolute path must
# point at a file; `/usr/bin/env X` must find X on PATH (the house's
# launchd-narrow-PATH trap, measured 10/11 — a plist's env is not the
# terminal's, so scripts that launchd runs directly pin the absolute path).
def resolves? [interp: InterpreterPath]: nothing -> Flag {
    if ($interp | str starts-with '/usr/bin/env ') {
        let bin: InterpreterPath = ($interp | str replace '/usr/bin/env ' '')
        ((which $bin | length) > 0)
    } else {
        (($interp | path type) != null)
    }
}

def interpreter-missing [src: SourceText]: nothing -> InterpreterPath {
    let interp: InterpreterPath = (shebang $src)
    let broken: Flag = (not ($interp | is-empty)) and (not (resolves? $interp))
    if $broken { $interp } else { '' }
}

def stale-imports [src: SourceText]: nothing -> StaleMarkers {
    $src | lines | where {|l| ($l =~ '^use ') and ($STALE | any {|s| $l | str contains $s})}
}

export def findings [files: Files]: nothing -> Findings {
    $files | each {|f|
        let src: SourceText = (open --raw $f)
        let parse: Findings = (if (nu-check $f) { [] } else { [{path: $f, reason: 'parse', detail: 'nu-check failed'}] })
        let interp: InterpreterPath = (interpreter-missing $src)
        let shebang_finding: Findings = (if ($interp | is-empty) { [] } else { [{path: $f, reason: 'shebang', detail: $"($interp) does not exist"}] })
        let stale: Findings = (stale-imports $src | each {|l| {path: $f, reason: 'stale-import', detail: ($l | str trim)}})
        $parse | append $shebang_finding | append $stale
    } | flatten
}
