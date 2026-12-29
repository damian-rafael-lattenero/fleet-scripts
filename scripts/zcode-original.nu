#!/opt/homebrew/bin/nu
# zcode-original.nu — launch the NEWEST official ZCode: the build where the
# rewards are claimed. It CHECKS the release feed, DOWNLOADS + verifies a newer
# build, and only then launches. The fork and the official app share ONE bundle
# id (dev.zcode.app), so only one can run — when the fork is up this REFUSES
# instead of bouncing silently into it (measured 16/11 + 27/11).
#
# WHERE IT LOOKS. Local candidates are ranked by VERSION, never by path
# (lib/versions.nu): a mounted /Volumes/ZCode* volume (usable now, and it
# outlives the DMG it came from — the 3.19.0 volume survived its deleted
# Downloads folder), the staged app in ~/zcode-official-backup, and any
# ZCode*.dmg under ~/Downloads. The mount point is READ from hdiutil's table,
# never guessed from the filename — the old guess built
# "/Volumes/ZCode (3.19.0-arm64)" while the truth is "/Volumes/ZCode
# 3.19.0-arm64", so it launched nothing at all.
#
# WHERE IT UPDATES FROM. The GitHub release feed of zai-org/ZCode
# (releases/latest): its mac artifact for this architecture plus SHA256SUMS.
# A newer release is downloaded to ~/Downloads/zcode-official-<date>/, its
# SHA256 checked against the published sums, and only a verified file is ever
# attached. No sums published = no launch (an unverified 240 MB download is not
# worth the risk). Offline or rate-limited = the newest local build launches.
#
# PINNED RUNS. `--version <v>` wants exactly one version: the local candidate
# with that version, else that release from the feed (downloaded + verified
# like any other). A pinned run never upgrades — newer builds are ignored on
# purpose — which is how a claim is retried from an older client.
#
#   zcode-original              check → update if newer → launch
#   zcode-original --check      local vs latest; exit 1 when an update exists
#   zcode-original --no-update  skip the release feed, launch the newest local
#   zcode-original --print      the local pick as JSON; no network, no effects
#   zcode-original --version 3.18.2   launch exactly that version
#
# aliases: strict
use ../lib/versions.nu *
# the shape-checked parse: the release feed's garbage (rate-limit page, proxy
# body) answers null instead of a string flowing into the release projection
use ../lib/json-lines.nu [json-or-null JsonValue]

export type DirPath = string
export type VolumeGlob = string
export type BundleId = string
export type FeedUrl = string
export type AppPath = string
export type PidText = string
export type PidTexts = list<string>
export type FilePath = string
export type DirName = string
export type MountPath = string
export type MountPaths = list<string>
export type BundlePath = string
export type BundlePaths = list<string>
export type PathText = string
export type KindText = string
export type NameText = string
export type ArchText = string
export type VersionText = string
export type Rank = int
export type VersionKey = int
export type VersionParts = list<int>
export type NoUpdateFlag = bool
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>
export type VerifyResult = record<ok: bool, why: string>

# One launchable candidate. `key` is the version as a number (versions.nu);
# `rank` breaks a tie between two sources of the SAME version: a mounted volume
# wins, then the staged app, then a DMG that still has to be attached (a fresh
# download outranks everything at its version).
type Candidate = record<words: string, key: int, path: string, kind: string, rank: int>

export type Candidates = list<Candidate>
export type MaybeCandidate = oneof<Candidate, nothing>

# One published release, as release-of projects it.
export type Release = record<version: string, key: int, dmg_url: string, sums_url: string, size: int>
export type MaybeRelease = oneof<Release, nothing>

# The pinned selector's answer before the download: a local candidate, the
# feed's release (the caller downloads it), or nothing.
export type MaybePick = oneof<Candidate, Release, nothing>

export type MaybeBundle = oneof<string, nothing>

const DOWNLOADS: DirPath = "/Users/lattenero/Downloads"
const BACKUP: DirPath = "/Users/lattenero/zcode-official-backup"
const VOLUMES: VolumeGlob = "/Volumes/ZCode*"
const BUNDLE_ID: BundleId = "dev.zcode.app"
const FEED: FeedUrl = "https://api.github.com/repos/zai-org/ZCode/releases/latest"
const FEED_RELEASES: FeedUrl = "https://api.github.com/repos/zai-org/ZCode/releases?per_page=30"

def candidate [path: PathText, kind: KindText, rank: Rank, name: NameText]: nothing -> Candidate {
    let parts: VersionParts = (version-of $name)
    {words: (version-words $parts), key: (version-key $parts), path: $path, kind: $kind, rank: $rank}
}

def mounted-candidates []: nothing -> Candidates {
    (glob $VOLUMES)
    | where {|vol| ($vol | path join "ZCode.app") | path exists }
    | each {|vol| candidate ($vol | path join "ZCode.app") "volume" 3 ($vol | path basename) }
}

def backup-candidates []: nothing -> Candidates {
    (glob ($BACKUP | path join "**" "ZCode*.app"))
    | each {|app| candidate $app "app" 2 ($app | path basename) }
}

def dmg-candidates []: nothing -> Candidates {
    (glob ($DOWNLOADS | path join "**" "ZCode*.dmg"))
    | each {|dmg| candidate $dmg "dmg" 1 ($dmg | path basename) }
}

# Every local candidate that carries a version; the input of both selections
# (newest and pinned).
def local-candidates []: nothing -> Candidates {
    (((mounted-candidates) ++ (backup-candidates) ++ (dmg-candidates)) | where key > 0)
}

# The newest official build on this Mac, or null when there is none. Only a
# name that CARRIES a version can win (key > 0): an unversioned stray is never
# "the latest".
def newest []: nothing -> MaybeCandidate {
    let all: Candidates = (local-candidates)
    if ($all | is-empty) { return null }
    $all | sort-by key rank | last
}

def app-version [app: AppPath]: nothing -> VersionText {
    let {$stdout}: ShellRun = (do { ^defaults read $"($app)/Contents/Info" CFBundleShortVersionString } | complete)
    $stdout | str trim
}

# The mac artifact suffix for THIS machine (the feed publishes arm64 and x64).
def arch-suffix []: nothing -> ArchText {
    let {$stdout}: ShellRun = (do { ^uname -m } | complete)
    let arch: ArchText = ($stdout | str trim)
    match $arch {
        "arm64" => "arm64"
        "x86_64" => "x64"
        _ => { print -e $"unsupported architecture: ($arch)"; exit 1 }
    }
}

# The latest published release for this arch, or null when the feed cannot be
# read (offline, rate limit) or carries no mac asset — the caller then
# launches the newest LOCAL build, which is the honest degradation.
def remote-release [arch: ArchText]: nothing -> MaybeRelease {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^curl -fsSL --connect-timeout 10 --max-time 25 -H 'Accept: application/vnd.github+json' $FEED } | complete)
    if $code != 0 { return null }
    let parsed: JsonValue = ($stdout | json-or-null "list")
    if $parsed == null { return null }
    release-of $parsed $arch
}

# The release whose version equals the request, from the feed's release page.
# The comparison goes through version-of/version-key, so "3.18" and "3.18.0"
# name the same release and a tag prefix ("v") is irrelevant. Null when the
# feed cannot be read or carries no such release.
def remote-release-by-version [arch: ArchText, version: VersionText]: nothing -> MaybeRelease {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (do { ^curl -fsSL --connect-timeout 10 --max-time 30 -H 'Accept: application/vnd.github+json' $FEED_RELEASES } | complete)
    if $code != 0 { return null }
    let parsed: JsonValue = ($stdout | json-or-null "list")
    if $parsed == null { return null }
    let want: VersionKey = (version-key (version-of $"zcode-($version)"))
    $parsed
    | each {|release| release-of $release $arch }
    | where {|release| $release != null }
    | where {|release| $release.key == $want }
    | get --optional 0
    | default null
}

# The pinned pick: the local candidate whose version equals the request (the
# best rank wins), else the feed's release for it, else null. A pinned run
# never upgrades — newer local or remote builds are ignored on purpose.
# The local half of the pinned pick: the highest-ranked candidate at exactly
# that version, or null. Pure.
def pick-pinned-local [candidates: Candidates, version: VersionText]: nothing -> MaybeCandidate {
    let want: VersionKey = (version-key (version-of $"zcode-($version)"))
    let local: Candidates = ($candidates | where {|c| $c.key == $want } | sort-by rank)
    if ($local | is-empty) { return null }
    ($local | last)
}

# The pinned selector's answer before the download: a local candidate or the
# feed's release (the edge turns it into a candidate), else null.
def pick-pinned [candidates: Candidates, remote: MaybeRelease, version: VersionText]: nothing -> MaybePick {
    let local: MaybeCandidate = (pick-pinned-local $candidates $version)
    if $local != null { return $local }
    $remote
}

# The downloaded file against the release's published sums: {ok, why}. Never
# trusts the network: a missing sums asset is a refusal, not a warning.
def verify [file: FilePath, asset: Release]: nothing -> VerifyResult {
    if ($asset.sums_url | is-empty) { return {ok: false, why: "the release publishes no SHA256SUMS"} }
    let {exit_code: $sumsCode, stdout: $sumsOut}: ShellRun = (do { ^curl -fsSL --connect-timeout 10 --max-time 30 $asset.sums_url } | complete)
    if $sumsCode != 0 { return {ok: false, why: "SHA256SUMS is unreachable"} }
    let name: NameText = ($file | path basename | str replace -r '\.part$' '')
    let want: VersionText = (sha-of $sumsOut $name)
    if ($want | is-empty) { return {ok: false, why: $"SHA256SUMS has no entry for ($name)"} }
    let {exit_code: $haveCode, stdout: $haveOut}: ShellRun = (do { ^shasum -a 256 $file } | complete)
    if $haveCode != 0 { return {ok: false, why: $"shasum failed on ($file)"} }
    let got: VersionText = ($haveOut | split row ' ' | first | str lowercase)
    if $got != $want { return {ok: false, why: $"SHA256 mismatch: published ($want), got ($got)"} }
    {ok: true, why: "SHA256 verified"}
}

# Download the asset into a dated folder under ~/Downloads, verify it, and only
# then let it carry the DMG name (a partial file can never be picked as a
# candidate). A verified earlier copy is reused: a re-run must not re-download
# 240 MB.
def download-asset [asset: Release]: nothing -> FilePath {
    let dir: DirPath = ($DOWNLOADS | path join $"zcode-official-((date now | format date '%Y-%m-%d'))")
    let name: NameText = ($asset.dmg_url | path basename)
    let dest: FilePath = ($dir | path join $name)
    let part: FilePath = $"($dest).part"
    if ($dest | path exists) and (verify $dest $asset).ok { return $dest }
    mkdir $dir
    print $"downloading ZCode ($asset.version) — (($asset.size / 1_000_000) | math round) MB"
    let {exit_code: $code, stderr: $err}: ShellRun = (do { ^curl -fL -sS --retry 2 --connect-timeout 20 --max-time 900 -o $part $asset.dmg_url } | complete)
    if $code != 0 {
        rm --force $part
        print -e $"download failed: ($err | str trim)"
        exit 1
    }
    let checked: VerifyResult = (verify $part $asset)
    if not $checked.ok {
        rm --force $part
        print -e $"refusing the download — ($checked.why)"
        exit 1
    }
    mv $part $dest
    print $"verified + saved: ($dest)"
    $dest
}

# The launch-path update: a newer published release replaces the local pick; an
# equal-or-older feed (or an unreadable one) leaves the local pick in charge.
def updated-pick [pick: MaybeCandidate, arch: ArchText]: nothing -> MaybeCandidate {
    let remote: MaybeRelease = (remote-release $arch)
    if $remote == null { return $pick }
    let rel: Release = $remote
    let have: VersionKey = (if $pick == null { 0 } else { $pick | get key })
    if $rel.key <= $have { return $pick }
    let dmg: FilePath = (download-asset $rel)
    ({words: $rel.version, key: $rel.key, path: $dmg, kind: "dmg", rank: 4})
}

# The one pick the launch path carries: pinned first, then --no-update, then
# the feed's freshest — guard returns, never an else-if chain.
# The pinned run's one pick: the local winner when it exists, else the feed's
# release downloaded at this edge. Guard returns keep the branch flat.
def resolve-pinned [arch: ArchText, pinned: VersionText]: nothing -> MaybeCandidate {
    let local: MaybeCandidate = (pick-pinned-local (local-candidates) $pinned)
    if $local != null { return $local }
    let remote: MaybeRelease = (remote-release-by-version $arch $pinned)
    if $remote == null { return null }
    let rel: Release = $remote
    let dmg: FilePath = (download-asset $rel)
    {words: $rel.version, key: $rel.key, path: $dmg, kind: "dmg", rank: 4}
}

def freshest-pick [arch: ArchText, pick: MaybeCandidate, pinned: VersionText, noUpdate: NoUpdateFlag]: nothing -> MaybeCandidate {
    if not ($pinned | is-empty) { return (resolve-pinned $arch $pinned) }
    if $noUpdate { return $pick }
    updated-pick $pick $arch
}

# The bundle root a running main process really lives in. `ps` is NOT enough:
# the app's argv[0] is the bare word "ZCode" (measured 27/11 — a path-based
# probe saw nothing, the guard passed, and `open` bounced silently into the
# fork), so the truthful source is the process's own text segment, which lsof
# names as the executable's real path inside the bundle.
def bundle-of [pid: PidText]: nothing -> BundlePath {
    let {$stdout}: ShellRun = (do { ^lsof -p $pid -a -d txt -Fn } | complete)
    let hit: MaybeBundle = ($stdout | lines
        | where {|line| $line =~ '/ZCode\.app/Contents/MacOS/ZCode$' }
        | get --optional 0
        | default null)
    if $hit == null { return "" }
    ($hit | str substring 1..) | path dirname | path dirname | path dirname
}

# Every running ZCode MAIN process (the helpers are named "ZCode Helper" and
# never match), as bundle roots.
def running-bundles []: nothing -> BundlePaths {
    let {$stdout}: ShellRun = (do { ^ps -axo pid=,comm= } | complete)
    let pids: PidTexts = ($stdout | lines
        | parse -r '^\s*(?<pid>\d+)\s+ZCode$'
        | get --optional pid
        | default []
        | into string)
    ($pids | each {|pid| bundle-of $pid } | where {|bundle| not ($bundle | is-empty) } | uniq)
}

# Attach the image and READ the mount point from hdiutil's own table — its
# last tab-separated field. A filename is a guess; the table is the truth.
def attach [dmg: FilePath]: nothing -> MountPath {
    let {exit_code: $code, stderr: $err, stdout: $stdout}: ShellRun = (do { ^hdiutil attach $dmg -nobrowse } | complete)
    if $code != 0 {
        print -e $"hdiutil attach failed: ($err | str trim)"
        exit 1
    }
    let mounts: MountPaths = ($stdout | lines
        | where {|line| $line | str contains '/Volumes/' }
        | each {|line| $line | split row (char tab) | last | str trim })
    if ($mounts | is-empty) {
        print -e "hdiutil attach named no mount point — hands needed."
        exit 1
    }
    $mounts | last
}

# --print --version: the local candidate for exactly that version, or the
# honest refusal. Hermetic: no network, no effects.
def print-pinned [pinned: VersionText]: nothing -> nothing {
    let pinned_local: MaybeCandidate = (pick-pinned (local-candidates) null $pinned)
    if $pinned_local == null {
        print -e $"no official ZCode ($pinned) among the local builds — mounted, staged or downloaded — run zcode-original --version ($pinned) without --print to fetch it from the feed."
        exit 1
    }
    let pl: Candidate = $pinned_local
    print ({version: $pl.words, kind: $pl.kind, path: $pl.path} | to json)
}

def print-path [pinned: VersionText, pick: MaybeCandidate]: nothing -> nothing {
    if not ($pinned | is-empty) {
        print-pinned $pinned
        return
    }
    if $pick == null {
        print -e "no official ZCode found — nothing mounted, nothing staged in ~/zcode-official-backup, no ZCode*.dmg in ~/Downloads."
        exit 1
    }
    let p: Candidate = $pick
    print ({version: $p.words, kind: $p.kind, path: $p.path} | to json)
}

# --check reports the two sides and nothing else; exit 1 = an update exists.
def check-path [arch: ArchText, pick: MaybeCandidate]: nothing -> nothing {
    let remote: MaybeRelease = (remote-release $arch)
    let local: VersionText = (if $pick == null { "none" } else { $pick | get words })
    if $remote == null {
        print $"local ($local) · release feed unreachable — cannot tell whether an update exists"
        return
    }
    let rel: Release = $remote
    let have: VersionKey = (if $pick == null { 0 } else { $pick | get key })
    if $rel.key > $have {
        print $"local ($local) · latest ($rel.version) — an update is available: run zcode-original"
        exit 1
    }
    print $"local ($local) · latest ($rel.version) — up to date"
}

# No pick at all: the pinned refusal or the general one, in their own helper.
def no-pick-error [pinned: VersionText]: nothing -> nothing {
    if not ($pinned | is-empty) {
        print -e $"no official ZCode ($pinned) — not mounted, not staged, not in ~/Downloads, and the feed carries no such release."
        exit 1
    }
    print -e "no official ZCode found — nothing mounted, nothing staged in ~/zcode-official-backup, no ZCode*.dmg in ~/Downloads, and the release feed answered nothing."
    exit 1
}

def main [--print, --check, --no-update, --version: VersionText = ""]: nothing -> nothing {
    let arch: ArchText = (arch-suffix)
    let pinned: VersionText = ($version | str trim)
    let pick: MaybeCandidate = (newest)
    # --print is hermetic: the gate proves this path, so it touches no network.
    if $print {
        print-path $pinned $pick
        return
    }
    if $check {
        check-path $arch $pick
        return
    }
    # The launch path: a pinned run wants exactly one version and never
    # upgrades; otherwise update first (a download never fights the running
    # app), then the collision guard.
    let freshest: MaybeCandidate = (freshest-pick $arch $pick $pinned $no_update)
    if $freshest == null {
        no-pick-error $pinned
    }
    let cand: Candidate = $freshest
    let running: BundlePaths = (running-bundles)
    if ($cand.path in $running) {
        print $"already running: ZCode ($cand.words) — ($cand.path)"
        return
    }
    if not ($running | is-empty) {
        print -e $"ZCode is already running from ($running | first). The fork and the official build share the bundle id ($BUNDLE_ID), so opening the official one would bounce into it — quit ZCode and run this again."
        exit 1
    }
    let mount: MountPath = (if $cand.kind == "dmg" { attach $cand.path } else { $cand.path | path dirname })
    let bundle: PathText = ($mount | path join "ZCode.app")
    if not ($bundle | path exists) {
        print -e $"($mount) carries no ZCode.app — the image layout changed; hands needed."
        exit 1
    }
    let version: VersionText = (app-version $bundle)
    let {exit_code: $code, stderr: $err}: ShellRun = (do { ^open $bundle } | complete)
    if $code != 0 {
        print -e $"open failed: ($err | str trim)"
        exit 1
    }
    # open's zero is NOT proof a launch happened (measured 27/11: a bounced
    # open returns 0), so the receipt names what is actually up.
    if ($bundle in (running-bundles)) {
        print $"launched ZCode ($version) — ($bundle)"
    } else {
        print $"open accepted ($bundle) — no ($version) process is up yet; if nothing appears, quit the other ZCode and run this again."
    }
}
