# versions.nu core — the version a NAME carries, as a NUMBER. The trap it
# removes (measured 27/11): plain order puts 3.19.9 after 3.19.10 and 3.2.0
# last, so "the newest file" chosen lexicographically is the wrong one — that
# bug shipped in zcode-original and it had been opening a stale build.
#
# A version here always carries at least one dot: "ZCode-3.19.10-mac-arm64.dmg"
# is a release, "zcode-official-2026-11-19" is not (a date is not a version).
#
# aliases: strict

export type VersionNumber = int
export type VersionParts = list<VersionNumber>
export type VersionKey = int
export type NameText = string
export type MatchText = string
export type Matches = list<MatchText>
export type VersionWords = string
export type PartText = string
export type ArchText = string
export type TagText = string
export type UrlText = string
export type ByteSize = int
export type AssetName = string
export type ShaText = string
export type HashText = string
export type HashTexts = list<HashText>
export type SumsText = string

# One release, as the core denotation: the version words, the ordering key and
# the three asset facts. A release that carries no such asset is nothing.
export type ReleaseRow = record<version: VersionWords, key: VersionKey, dmg_url: UrlText, sums_url: UrlText, size: ByteSize>
export type MaybeRelease = oneof<ReleaseRow, nothing>

# boundary: the GitHub release body is untrusted JSON; each field is read once below.
export type ReleaseJson = any

# The first dotted number run in a name, as integers; [] when the name carries
# no version at all.
export def version-of [name: NameText]: nothing -> VersionParts {
    let hits: Matches = (($name | parse -r '(?<v>\d+\.\d+(?:\.\d+){0,2})' | get --optional v | default []) | into string)
    if ($hits | is-empty) { return [] }
    ($hits | first) | split row '.' | each {|part| $part | into int }
}

# One comparable integer: 3.19.10 → 3_019_010. Fixed slots keep the order total
# and obvious, and an unknown version is 0 so it can never win. Slot ceilings:
# minor and patch < 1000, major < 1_000_000 (real release numbers never reach
# them; a version that did would collide, and that is a redesign signal).
export def version-key [parts: VersionParts]: nothing -> VersionKey {
    let p: VersionParts = (($parts | first 3) | append [0 0 0] | first 3)
    (($p | get 0) * 1_000_000) + (($p | get 1) * 1_000) + ($p | get 2)
}

# The words a receipt speaks: [3 19 10] → "3.19.10"; [] → "unknown".
export def version-words [parts: VersionParts]: nothing -> VersionWords {
    if ($parts | is-empty) { return "unknown" }
    $parts | each {|p| $p | into string } | str join "."
}

# One release (the parsed GitHub API body) → its mac artifact for one
# architecture, as a value: {version, key, dmg_url, sums_url, size}. Null when
# the release carries no such asset — a Windows-only release, a renamed
# artifact, or a tag that is not a version. GitHub publishes the DMG as
# "ZCode-<version>-mac-<arch>.dmg" and the checksums as "SHA256SUMS".
export def release-of [release: ReleaseJson, arch: ArchText]: nothing -> MaybeRelease {
    let tag: TagText = ($release | get --optional tag_name | default "" | into string)
    let parts: VersionParts = (version-of $tag)
    if ($parts | is-empty) { return null }
    let words: VersionWords = (version-words $parts)
    let assets: ReleaseJson = ($release | get --optional assets | default [])
    let want: AssetName = $"ZCode-($words)-mac-($arch).dmg"
    let dmg: ReleaseJson = ($assets | where {|a| ($a | get --optional name) == $want } | get --optional 0 | default null)
    if $dmg == null { return null }
    let sums: ReleaseJson = ($assets | where {|a| ($a | get --optional name) == "SHA256SUMS" } | get --optional 0 | default null)
    ({
        version: $words
        key: (version-key $parts)
        dmg_url: ($dmg | get --optional browser_download_url | default "" | into string)
        sums_url: (if $sums == null { "" } else { $sums | get --optional browser_download_url | default "" | into string })
        size: ($dmg | get --optional size | default 0 | into int)
    })
}

# The published hash for one filename, from a SHA256SUMS body; "" when the file
# has no entry. The GNU format is "<64 hex>  <name>" and the binary marker adds
# a "*"; a malformed line simply never matches.
export def sha-of [sums: SumsText, filename: AssetName]: nothing -> ShaText {
    let hits: HashTexts = ($sums | lines
        | parse -r '^(?<hash>[0-9a-fA-F]{64})\s+\*?(?<name>\S+)\s*$'
        | where {|row| $row.name == $filename }
        | get --optional hash
        | default [])
    if ($hits | is-empty) { return "" }
    $hits | first | str lowercase
}
