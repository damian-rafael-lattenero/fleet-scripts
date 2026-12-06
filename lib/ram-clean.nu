# lib/ram-clean.nu — the pure core of ram-clean.nu: the ps/memory_pressure/
# swap/ollama parsers, the family table, the ledger arithmetic (snapshot,
# prune, trend, leak), the protect set and the island partition, and the
# post-kill receipt lines. The script keeps every kill, read and write.
#
# aliases: strict
# purity: strict
use ./json-lines.nu *

export type ProcName = string
export type FamilyName = string
export type FamilyNames = list<FamilyName>
export type FamilyPattern = string
export type Label = string
export type Line = string
export type Lines = list<Line>
export type PsLine = string
export type PsText = string
export type MemoryText = string
export type LedgerText = string
export type SwapLine = string
export type OllamaText = string
export type PatternText = string
export type ModelName = string
export type ModelNames = list<ModelName>
export type ModelPattern = string
export type Stamp = string
export type Receipt = string
export type Pid = int
export type Pids = list<int>
export type Ppid = int
export type Cpu = float
export type Mb = int
export type Count = int
export type Boot = int
export type Boots = list<int>
export type KeepBoots = int
export type FreePct = int
export type Series = list<Mb>

export type PsRow = record<pid: Pid, ppid: Ppid, cpu: Cpu, name: ProcName>
export type PsRows = list<PsRow>
export type CpuRow = record<pid: Pid, cpu: Cpu>
export type CpuRows = list<CpuRow>
# An args-bearing process row — the feed the island scan matches candidates
# on and walks descendants over (one ps feed for both jobs).
export type ArgsRow = record<pid: Pid, ppid: Ppid, cpu: Cpu, args: string>
export type ArgsRows = list<ArgsRow>
# The island scan's verdict: killable islands (whole subtree idle), and
# the ones HELD BACK because a descendant breathes — the breather named.
export type HeldIsland = record<pid: Pid, breatherPid: Pid, breatherCpu: Cpu>
export type HeldIslands = list<HeldIsland>
export type IslandScan = record<killable: CpuRows, held: HeldIslands>
export type RssRow = record<rssMb: Mb, pid: Pid, cpu: Cpu, name: ProcName>
export type RssRows = list<RssRow>
export type FamilyRule = record<pattern: FamilyPattern, family: oneof<FamilyName, nothing>>
export type FamilyRules = list<FamilyRule>
export type FamilySum = record<family: FamilyName, rssMb: Mb, n: Count>
export type FamilySums = list<FamilySum>
export type LeakRow = record<family: FamilyName, nowMb: Mb, runDelta: Mb, bootDelta: Mb>
export type LeakRows = list<LeakRow>
# One family's trajectory across the trend window: first/last/Δ in the
# window, plus the persistence count — how many consecutive-step runs it
# only went UP (climbers sit near the run count, noise hovers half).
export type TrendRow = record<family: FamilyName, firstMb: Mb, lastMb: Mb, deltaMb: Mb, upRuns: Count, seenRuns: Count>
export type TrendRows = list<TrendRow>
export type Snapshot = record<stamp: Stamp, boot: Boot, free: FreePct, swapUsedMb: Mb, procs: FamilySums>
export type Snapshots = list<Snapshot>
# A prior-run lookup is the snapshot or nothing: concrete, no generic carrier.
export type MaybeSnapshot = oneof<Snapshot, nothing>
export type PidCpuRow = record<pid: string, cpu: string>
export type PidCpuRows = list<PidCpuRow>
export type LogiRow = record<name: ProcName, pid: Pid, rssMb: Mb, cpu: Cpu>
export type LogiRows = list<LogiRow>
export type SignalOutcome = record<gone: Pids, refused: Pids>

# cpu percent under which a process counts as idle. A live turn or an
# active build breathes well above this; abandoned things sit at 0.
export const IDLE_CPU: Cpu = 1.0

# "System-wide memory free percentage: 64%" → 64. A shape change of the
# macOS output is a LOUD error, never a wrong number.
# pure
export def free-pct-of [text: MemoryText]: nothing -> FreePct {
    let hits: Lines = ($text | lines | where {|l| $l =~ "memory free percentage"})
    if ($hits | is-empty) {
        error make {msg: "memory_pressure output changed — no 'memory free percentage' line; the parse boundary broke"}
    }
    let line: Line = ($hits | last)
    ($line | split row ":" | get 1 | str trim | str replace "%" "" | into int)
}

# One ps line's pid + %cpu (the build-daemon scan's parse).
# pure
export def pid-cpu [line: PsLine]: nothing -> CpuRow {
    let rows: PidCpuRows = ($line | parse -r '^\s*(?<pid>\d+)\s+(?<cpu>[\d.]+)')
    let r: PidCpuRow = ($rows | get 0)
    {pid: ($r.pid | into int), cpu: ($r.cpu | into float)}
}

# The full ps snapshot as records (the builtin ps lacks pcpu and comm).
# pure
export def ps-rows [text: PsText]: nothing -> PsRows {
    $text
    | lines
    | where {|l| ($l | str trim) != "" }
    | parse -r '^\s*(?<pid>\d+)\s+(?<ppid>\d+)\s+(?<cpu>[\d.]+)\s+(?<comm>.+)$'
    | each {|r|
        {pid: ($r.pid | into int), ppid: ($r.ppid | into int), cpu: ($r.cpu | into float), name: ($r.comm | path basename)}
    }
}

# RSS rows: ps rss is KB; the owner reads MB. The comm tail is GREEDY —
# ps comm is a PATH and macOS app paths carry spaces (the old positional
# split truncated 27 of 421 names, measured 24/11); `parse -r` is greedy.
# pure
export def rss-rows [text: PsText]: nothing -> RssRows {
    $text
    | lines
    | where {|l| ($l | str trim) != "" }
    | parse -r '^\s*(?<rss>\d+)\s+(?<pid>\d+)\s+(?<cpu>[\d.]+)\s+(?<comm>.+)$'
    | each {|r|
        {rssMb: (($r.rss | into int) / 1024 | math round), pid: ($r.pid | into int), cpu: ($r.cpu | into float), name: ($r.comm | path basename)}
    }
}

# Family grouping: an Electron app is 20+ helper processes; the leaks show
# per FAMILY, not per pid. The mapping is DATA — a priority-ordered
# predicate table. The login row sits FIRST so macOS system processes
# (LoginItems, loginwindow, logind) pass through ungrouped before the logi
# row can claim them — rust regex has no lookahead, row precedence does the
# job. family: null = pass through with the raw name.
# pure
export def family-table []: nothing -> FamilyRules {
    [
        {pattern: '^login', family: null}
        {pattern: '^zcode', family: "zcode-family"}
        {pattern: '^logi', family: "logi-family"}
        {pattern: '^google', family: "chrome-family"}
        # VS Code's main binary is `Code` and its helpers are `Code Helper…`.
        # Anchored so `codesign…` never matches.
        {pattern: '^code helper|^code$', family: "vscode-family"}
        {pattern: 'llama-server', family: "ollama-runners"}
        {pattern: '', family: null}
    ]
}

# pure
export def family-of [name: ProcName]: nothing -> FamilyName {
    let low: ProcName = ($name | str lowercase)
    let hit: FamilyRule = (family-table | where {|row| $low =~ $row.pattern } | first)
    ($hit.family | default $name)
}

# The families aggregated (sum RSS + process count), the biggest first.
# pure
export def families [rows: RssRows]: nothing -> FamilySums {
    $rows
    | insert family {|r| family-of $r.name }
    | group-by family
    | items {|k, v| {family: $k, rssMb: ($v | get rssMb | math sum), n: ($v | length)} }
    | sort-by -r rssMb
}

# The RSS total of one process name in a scan — 0 when absent (`math sum`
# refuses empty input, measured 24/11).
# pure
export def rss-of [rows: RssRows, name: ProcName]: nothing -> Mb {
    let hits: RssRows = ($rows | where name == $name)
    $hits | reduce -f 0 {|r, acc| $acc + $r.rssMb}
}

# The logi family's process rows — the family TABLE decides membership, not
# a second copy of the `^logi`/`^login` rule.
# pure
export def logi-rows [rows: RssRows]: nothing -> LogiRows {
    $rows
    | insert family {|r| family-of $r.name }
    | where family == "logi-family"
    | select name pid rssMb cpu
}

# This run's snapshot record (the write itself is the script's edge).
# pure
export def snapshot-record [fams: FamilySums, boot: Boot, free: FreePct, swap_used_mb: Mb, stamp: Stamp]: nothing -> Snapshot {
    {stamp: $stamp, boot: $boot, free: $free, swapUsedMb: $swap_used_mb, procs: $fams}
}

# The ledger with this run appended and only the last keep_boots boots
# surviving — the boot baseline is never evicted, the file never grows.
# pure
export def pruned-ledger [rows: Snapshots, rec: Snapshot, keep_boots: KeepBoots]: nothing -> Snapshots {
    let boots: Boots = ($rows | get boot | uniq | last $keep_boots)
    $rows | where {|r| $r.boot in $boots } | append $rec
}

# The ledger parsed once at the boundary; corrupt lines drop (the shared
# record-lines piece — 0.117's from json is LENIENT, and a half-written
# snapshot line must never poison the ledger as a string row). The field
# parse into Snapshot is the Phase 4 boundary unit.
# pure
export def ledger-parse [text: LedgerText]: nothing -> Snapshots {
    record-lines $text
}

# The last snapshot in the ledger — null when this is the first run.
# pure
export def last-snapshot [rows: Snapshots]: nothing -> MaybeSnapshot {
    if ($rows | is-empty) { null } else { $rows | last }
}

# The first snapshot of the CURRENT boot — the since-boot growth baseline.
# pure
export def boot-snapshot [rows: Snapshots, boot: Boot]: nothing -> MaybeSnapshot {
    let sameBoot: Snapshots = ($rows | where boot == $boot)
    if ($sameBoot | is-empty) { null } else { $sameBoot | first }
}

# The per-family RSS lookup of one snapshot — 0 when absent (killed by the
# previous clean, or born after it).
# pure
export def fam-rss [snap: Snapshot, family: FamilyName]: nothing -> Mb {
    let hit: FamilySums = ($snap.procs | where {|p| $p.family == $family })
    if ($hit | is-empty) { 0 } else { $hit | first | get rssMb }
}

# The trend window as family trajectories: absent-from-a-snapshot reads 0,
# sorted by Δ (climbers first, the fallers of a working clean at the
# bottom), capped at 12.
# pure
export def trend-rows [snaps: Snapshots]: nothing -> TrendRows {
    let fams: FamilyNames = ($snaps | get procs | flatten | get family | uniq)
    $fams
    | each {|f|
        let series: Series = ($snaps | each {|s| fam-rss $s $f })
        {
            family: $f
            firstMb: ($series | first)
            lastMb: ($series | last)
            deltaMb: (($series | last) - ($series | first))
            upRuns: ($series | window 2 | where {|w| ($w | get 1) > ($w | get 0) } | length)
            seenRuns: ($series | where {|v| $v > 0 } | length)
        }
    }
    | sort-by -r deltaMb
    | first 12
}

# The leak suspects: per family, growth since the LAST run and since the
# BOOT, flagged at the thresholds. prev is a Snapshot (the caller guards the
# baseline case); boot_snap is absent on a first boot.
# pure
export def leak-rows [now: FamilySums, prev: Snapshot, boot_snap: MaybeSnapshot, leak_run_mb: Mb, leak_boot_mb: Mb]: nothing -> LeakRows {
    $now
    | each {|f|
        let before: Mb = (fam-rss $prev $f.family)
        let atBoot: Mb = (if $boot_snap == null { 0 } else { fam-rss $boot_snap $f.family })
        {
            family: $f.family
            nowMb: $f.rssMb
            runDelta: ($f.rssMb - $before)
            bootDelta: ($f.rssMb - $atBoot)
        }
    }
    | where {|r| ($r.runDelta >= $leak_run_mb) or ($r.bootDelta >= $leak_boot_mb) }
    | sort-by -r bootDelta
}

# My ancestor chain + ALL its descendants (my session's own MCP helpers).
# The root is an ARGUMENT (the interpreter's pid at the edge) so the set is
# a pure function of the process table. Both walks are bounded folds: each
# step adds the missing pids and stops changing once the set is complete.
# pure
export def protect-set [ps: PsRows, root: Pid]: nothing -> Pids {
    let parents: Pids = (1..15 | reduce --fold [$root] {|_, chain|
        let cur: Pid = ($chain | last)
        let row: PsRows = ($ps | where pid == $cur)
        let parent: Pid = (if ($row | is-empty) { -1 } else { $row | get 0.ppid })
        if $parent <= 1 { $chain } else { $chain | append $parent }
    })
    1..4 | reduce --fold $parents {|_, set|
        let kids: Pids = ($ps | where ppid in $set | get pid)
        let fresh: Pids = ($kids | where {|k| not ($k in $set) })
        if ($fresh | is-empty) { $set } else { $set | append $fresh }
    }
}

# The descendants of one pid — the same fixpoint expansion protect-set runs
# over MY subtree, pointed at a CANDIDATE: everything below it.
# pure
export def descendants [rows: ArgsRows, root: Pid]: nothing -> Pids {
    1..6 | reduce --fold [$root] {|_, set|
        let kids: Pids = ($rows | where ppid in $set | get pid)
        let fresh: Pids = ($kids | where {|k| not ($k in $set) })
        if ($fresh | is-empty) { $set } else { $set | append $fresh }
    }
}

# The PURE core of the island scan: split the idle zcode-cli islands into
# killable and held. An idle island parked on a live build is itself idle
# while its gradle child breathes — killing the parent would orphan that
# turn. An island dies only when nothing below it breathes either.
# pure
export def island-partition [rows: ArgsRows, prot: Pids]: nothing -> IslandScan {
    let idle: ArgsRows = ($rows
        | where {|r| ($r.args =~ '\bzcode-cli\b') and (not ($r.pid in $prot)) and ($r.cpu < $IDLE_CPU) })
    let held: HeldIslands = ($idle
        | each {|c|
            let sub: Pids = (descendants $rows $c.pid)
            let hot: ArgsRows = ($rows
                | where {|r| ($r.pid in $sub) and ($r.pid != $c.pid) and ($r.cpu >= $IDLE_CPU) }
                | sort-by -r cpu)
            if ($hot | is-empty) { null } else { {pid: $c.pid, breatherPid: ($hot | get 0.pid), breatherCpu: ($hot | get 0.cpu)} }
        }
        | compact)
    let heldPids: Pids = ($held | get pid)
    {
        killable: ($idle | where {|c| not ($c.pid in $heldPids) } | each {|c| {pid: $c.pid, cpu: $c.cpu} })
        held: $held
    }
}

# "total = 4096.00M used = 2434.00M free = ..." → the used MB as int.
# pure
export def swap-used-mb [line: SwapLine]: nothing -> Mb {
    let used: Line = ($line | split row "used = " | get 1 | split row "M" | get 0 | str trim)
    ($used | into int)
}

# `ollama ps`'s model list: header skipped, first column per row.
# pure
export def loaded-models [stdout: OllamaText]: nothing -> ModelNames {
    $stdout | lines | skip 1
    | where {|l| ($l | str trim) != "" }
    | each {|l| $l | str trim | split row -r '\s+' | get 0 }
}

# The brain's embedder stays, every other loaded model reloads on demand.
# pure
export def droppable-models [loaded: ModelNames, keep: ModelPattern]: nothing -> ModelNames {
    $loaded | where {|m| not ($m =~ $keep) }
}

# The receipt for a kill whose process must be GONE: dead or SURVIVED.
# pure
export def receipt-dead [label: Label, pids: Pids, ps2: PsRows]: nothing -> Receipt {
    if ($pids | is-empty) { return "" }
    let alive: Pids = ($ps2 | where pid in $pids | get pid)
    if ($alive | is-empty) {
        $"($label): ($pids | length) killed → verified dead"
    } else {
        $"($label): SURVIVED — still alive: ($alive | str join ', ')"
    }
}

# The receipt for a kill whose process respawns BY DESIGN: gone (comes back
# on demand) or already back.
# pure
export def receipt-respawn [label: Label, pids: Pids, name: ProcName, ps2: PsRows]: nothing -> Receipt {
    if ($pids | is-empty) { return "" }
    let nowPids: Pids = ($ps2 | where name == $name | get pid)
    if ($nowPids | is-empty) {
        $"($label): killed → gone — respawns on demand"
    } else {
        $"($label): killed → already respawned — pids ($nowPids | str join ', ')"
    }
}

# LoginItems must come back SMALL: the receipt names both sizes.
# pure
export def login-receipt [before: Mb, after: Mb]: nothing -> Receipt {
    if $after == 0 {
        "LoginItems: killed → not yet respawned after 2s — launchd brings it back"
    } else {
        $"LoginItems: killed → respawned at ($after) MB — was ($before) MB"
    }
}

# A failed signal is two facts: gone already (harmless) or refused (a
# root-owned process — ESRCH/EPERM read the same to nu).
# pure
export def signal-outcomes [failed: Pids, still: Pids]: nothing -> SignalOutcome {
    {gone: ($failed | where {|p| not ($p in $still)}), refused: $still}
}
