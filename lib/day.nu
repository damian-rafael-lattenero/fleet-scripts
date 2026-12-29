# lib/day.nu — the pure core of day.nu: the per-repo commit brief, the
# memory window filter (unparseable createdAt is epoch, never "now") and the
# capped memory brief. The script keeps git, the CLI and the log voice.
#
# aliases: strict

# A repo's brief row: its name, the commits counted and the newest subject.
export type RepoName = string
export type CommitCount = int
export type CommitLine = string
export type RepoBrief = record<repo: RepoName, n: CommitCount, last: CommitLine>
export type RepoBriefs = list<RepoBrief>

# One memory line of the brief: its kind and its cut content.
export type MemoryKind = string
export type LearnedText = string
export type MemoryBrief = record<kind: MemoryKind, learned: LearnedText>
export type MemoryBriefs = list<MemoryBrief>

export type RepoPath = string
export type LogLines = list<CommitLine>
export type Cutoff = datetime

# The brain CLI's memory rows are untrusted JSON; each field is read once here.
# boundary: untrusted brain CLI JSON — the only any alias in this module.
export type MemoryRows = list<any>

# One repo's brief from its oneline log: [] when quiet, one row otherwise.
export def repo-briefs [repo: RepoPath, lines: LogLines]: nothing -> RepoBriefs {
    let clean: LogLines = ($lines | where {|l| ($l | str trim) != "" })
    if ($clean | is-empty) { [] } else {
        [{repo: ($repo | path basename), n: ($clean | length), last: ($clean | first | str substring 0..59)}]
    }
}

# Only memories the window covers: an unparseable createdAt falls back to
# epoch (excluded), never to "now" (a silent include).
export def in-window [memories: MemoryRows, cutoff: Cutoff]: nothing -> MemoryRows {
    $memories | where {|m|
        ((try { $m.createdAt | into datetime } catch { null }) | default (0 | into datetime --unit sec)) > $cutoff
    }
}

# The BRIEF: newest first (the CLI's own order), content cut at 90, cap 10.
export def memory-briefs [memories: MemoryRows]: nothing -> MemoryBriefs {
    $memories | each {|m| {kind: $m.kind, learned: ($m.content | str substring 0..89)} } | first 10
}
