# zcode-original-units.nu — the launcher's pure selection: a candidate's
# version key and the pinned pick (the best rank at exactly that version,
# never a newer build, with the feed's release as the fallback). The globs,
# the bundle probe and the download stay in the e2e test; nothing here reads
# the disk or the network.
# covers: /Users/lattenero/Scripts/scripts/zcode-original.nu
# kind: unit
use std/assert

type SelfPath = path
type PathText = string
type KindText = string
type VersionText = string
type Rank = int
type NameText = string
type CandidateRow = record<words: string, key: int, path: string, kind: string, rank: int>
type Candidates = list<CandidateRow>
type ReleaseRow = record<version: string, key: int, dmg_url: string, sums_url: string, size: int>
type MaybePick = oneof<CandidateRow, nothing>
type MaybeRelease = oneof<ReleaseRow, nothing>
type MaybeEither = oneof<CandidateRow, ReleaseRow, nothing>

const SELF: SelfPath = (path self)

# zcode-original keeps its helpers private; the do block scopes the sourced
# module so its main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'zcode-original.nu')

    # 1. a candidate carries the version of its NAME as words and as a numeric
    # key; a name with no version can never win the newest pick.
    let volume: CandidateRow = (candidate '/Volumes/ZCode 3.19.0-arm64/ZCode.app' 'volume' 3 'ZCode 3.19.0-arm64')
    assert equal $volume.words '3.19.0'
    assert equal $volume.key 3019000
    assert equal $volume.kind 'volume'
    assert equal $volume.rank 3
    let dated: CandidateRow = (candidate '/Downloads/zcode-official-2026-11-19/ZCode-3.19.0.dmg' 'dmg' 1 'zcode-official-2026-11-19')
    assert equal $dated.key 0 'a date is not a version: key 0 never wins'
    assert equal $dated.words 'unknown'

    # 2. the pinned pick: exactly that version and no upgrade. (The rank tie
    # between two sources of the SAME version is reported, not asserted here:
    # pick-pinned sorts rank ascending while newest takes the highest — see
    # the unit report.)
    let candidates: Candidates = [
        (candidate '/Downloads/ZCode-3.19.0-mac-arm64.dmg' 'dmg' 1 'ZCode-3.19.0-mac-arm64.dmg')
        (candidate '/Users/u/zcode-official-backup/ZCode 3.18.2.app' 'app' 2 'ZCode 3.18.2.app')
    ]
    let best: MaybePick = (pick-pinned $candidates null '3.19.0')
    assert ($best != null) 'the pinned version exists locally'
    assert equal ($best | get kind) 'dmg' 'the only local candidate of that version is the pick'
    let short: MaybePick = (pick-pinned $candidates null '3.19')
    assert equal ($short | get kind) 'dmg' '3.19 and 3.19.0 name the same release'
    let tagged: MaybePick = (pick-pinned $candidates null 'v3.18.2')
    assert equal ($tagged | get kind) 'app' 'a tag prefix is irrelevant'
    assert equal (pick-pinned $candidates null '4.0.0') null 'an absent version with no feed answers null, never a newer local'
    assert equal (pick-pinned $candidates null '3.18.2') $tagged 'a newer local build is never picked for a pinned run'

    # 3. the feed fallback: when the local list has no such version, the
    # release the caller fetched is the pick.
    let release: ReleaseRow = {version: '4.0.0', key: 4000000, dmg_url: 'https://h/ZCode-4.0.0-mac-arm64.dmg', sums_url: 'https://h/SHA256SUMS', size: 1}
    let fetched: MaybeRelease = $release
    let remotePick: MaybeEither = (pick-pinned $candidates $fetched '4.0.0')
    assert equal ($remotePick | get version) '4.0.0' 'the feed release is the fallback'
}

print 'scripts/zcode-original ok — the version key and the pinned pick'
