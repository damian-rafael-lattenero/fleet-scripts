# lib/worktree-sweep.nu — the pure core of worktree-sweep.nu: the two sweep
# verdict tables (worktree rows, orphan clones), the age gate and the
# "branch at path" item parse. The script keeps the git/rm effects.
#
# aliases: strict
# purity: strict

export type RepoName = string
export type ItemText = string
export type ActionText = string
export type WhyText = string
export type BranchName = string
export type PathText = string
export type DirtyFlag = bool
export type MergedFlag = bool
export type CloneFlag = bool
export type OriginFlag = bool
export type Hours = int
export type ModifiedAt = datetime
export type NowAt = datetime
export type Parts = list<string>

export type SweepRow = record<repo: RepoName, item: ItemText, action: ActionText, why: WhyText>
export type Verdict = record<action: ActionText, why: WhyText>
export type VerdictRule = record<when: bool, action: ActionText, why: WhyText>
export type VerdictRules = list<VerdictRule>
export type ItemParts = record<branch: BranchName, path: PathText>

# A linked worktree's verdict: dirty convicts first, then not-merged, then
# the catch-all. Order is the law; the caller only feeds the booleans.
# pure
export def wt-verdict [dirty: DirtyFlag, merged: MergedFlag, mb: BranchName]: nothing -> Verdict {
    let rows: VerdictRules = [
        {when: $dirty, action: "KEEP", why: "dirty working tree"}
        {when: (not $merged), action: "KEEP", why: $"not merged into ($mb)"}
        {when: true, action: "CLEAN-able", why: "merged + clean"}
    ]
    $rows | where when | first | select action why
}

# An orphan clone's verdict: a real worktree belongs to the repo audit, an
# origin-owned clone is someone's checkout, then the age gate (a fresh
# fixture may belong to a live test run).
# pure
export def orphan-verdict [is_clone: CloneFlag, origin_live: OriginFlag, age_h: Hours, min_age_h: Hours]: nothing -> Verdict {
    let rows: VerdictRules = [
        {when: (not $is_clone), action: "KEEP", why: "real worktree — the repo audit owns it"}
        {when: $origin_live, action: "KEEP", why: "clone with origin — someone's real checkout"}
        {when: ($age_h >= $min_age_h), action: "ORPHAN-able", why: "clone fixture, no origin — past the age gate"}
        {when: true, action: "KEEP", why: "clone fixture fresh — below the age gate, a live test may own it"}
    ]
    $rows | where when | first | select action why
}

# Whole hours between a mtime and now (floor, never negative-rounded).
# pure
export def age-h [modified: ModifiedAt, now: NowAt]: nothing -> Hours {
    (($now - $modified) / 1hr | math floor)
}

# The sweep row's "branch at path" item split (branch names carry no spaces,
# so the FIRST ` at ` is the boundary; the path is the whole rest and keeps
# every later ` at ` of its own).
# pure
export def item-parts [item: ItemText]: nothing -> ItemParts {
    let parts: Parts = ($item | split row " at ")
    {branch: ($parts | get -o 0 | default ""), path: ($parts | skip 1 | str join " at ")}
}
