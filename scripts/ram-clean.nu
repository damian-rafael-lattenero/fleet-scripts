#!/opt/homebrew/bin/nu
# ram-clean.nu — the RAM relief routine, DEEPENED on the owner's 21/11 ask
# for a more intense, pattern-recognizing, maximum-recovery clean.
# Default: PLAN ONLY (measures, names every candidate, frees nothing).
# --clean executes, one decision per line, stdout AND the run log:
#   0. the top-10 memory citizens — the pattern surface, shown every run
#   1. idle Task-Island zcode-cli processes — cpu < 1%, never my own
#      ancestry, never my session's own helper descendants, and never an
#      island whose subtree still breathes (a parked session of ANOTHER
#      window waiting on a live build is itself idle while its child works)
#   2. ollama pattern: the brain's embedder (nomic-embed) STAYS, every
#      other loaded model is stopped (stop != delete; they reload on demand)
#   3. AppleSpell killed (macOS growth bug; respawns small on demand)
#   4. idle build daemons killed — Gradle AND Kotlin compile daemons
#      (both respawn on the next build; a BUILDING daemon breathes above
#      the idle threshold and is never touched; the kotlin ones are the
#      build-day accumulators behind the metaspace OOM)
#   5. the Logi Options+ family: reported with RSS totals and the web
#      receipts — only its crash reporter is auto-killed; replacing the
#      daemon is the owner's decision (measured ~1.0 GB across processes)
#   6. receipts pass (after --clean): every kill re-verified against a
#      fresh ps — dead / SURVIVED / respawned-on-demand, LoginItems'
#      respawn measured against its pre-kill size, ollama re-listed
# Every run appends to ~/Library/Logs/ram-clean.log.
# --trend is a READ-ONLY mode: the ledger's history as a time series (per
# family first→last, Δ, and upRuns — how many runs it only went UP), no
# snapshot written, exits before any plan or clean work.
#
# aliases: strict

# Every shape, the parsers, the family table, the ledger arithmetic and the
# receipt lines ride lib/ram-clean.nu (tested: tests/test_ram_clean.nu);
# IDLE_CPU (the idle threshold) rides it too. The script keeps every kill,
# read and write — the effects at the edge.
use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use /Users/lattenero/Scripts/lib/log.nu [log-step]
use ../lib/ram-clean.nu *
use ../lib/json-lines.nu *

export type LogPath = string
export type SnapPath = string
export type OllamaPath = string
export type ModelText = string
export type LabelText = string
export type LineText = string
export type TrendRuns = int
export type CleanFlag = bool
export type KillTry = record<pid: int, ok: bool>
export type KillTries = list<KillTry>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

const LOG_FILE: LogPath = "/Users/lattenero/Library/Logs/ram-clean.log"
# The leak ledger: one JSONL snapshot per run (families + free + swap), so
# the NEXT run can compute the growth — a leak is memory that CREATES ITSELF
# between runs and never comes back. Pruned on every write to the last
# LEDGER_BOOTS boots — the file never grows unbounded.
const SNAP_FILE: SnapPath = "/Users/lattenero/Library/Logs/ram-snapshots.jsonl"
# How many boots the ledger keeps; older boots leave on the next write.
const LEDGER_BOOTS: KeepBoots = 10
# The brain's embedder — the ONLY ollama model that stays loaded.
const KEEP_OLLAMA: ModelText = "nomic-embed"
# ollama by ABSOLUTE path: this script runs under callers whose PATH is
# launchd-narrow (the bot daemon's throat spawns it; measured 23:18 the
# bare `ollama` died the drill right after the island kills — it resolves
# only in interactive shells where config.nu widens PATH).
const OLLAMA: OllamaPath = "/opt/homebrew/bin/ollama"
# Swap left after a clean above which the honest line speaks: pages of
# SURVIVING processes decompress only on touch — the floor is reboot-only.
const SWAP_STALE_MB: Mb = 2048

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: LineText]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

# memory_pressure's free percentage — the parse is the lib's (loud on a
# shape change); the call is the edge.
def free-pct []: nothing -> FreePct {
    free-pct-of (memory_pressure | into string)
}

def swap-line []: nothing -> SwapLine {
    ^sysctl -n vm.swapusage | str trim
}

# The full ps snapshot as records (the builtin ps lacks pcpu and comm).
def snap []: nothing -> PsRows {
    ps-rows (^ps -axo pid=,ppid=,pcpu=,comm= | into string)
}

# RSS snapshot in MB (ps rss is KB): the greedy parse is the lib's, tested
# against paths with spaces (measured 24/11: 27 names truncated once).
def rss-snap []: nothing -> RssRows {
    rss-rows (^ps -axo rss=,pid=,pcpu=,comm= | into string)
}

# Write this run's snapshot to the JSONL ledger — ONE whole-file write that
# also prunes (lib pruned-ledger: only the last LEDGER_BOOTS boots survive).
def snapshot-write [rows: Snapshots, fams: FamilySums, boot: Boot, free: FreePct, swapUsedMb: Mb]: nothing -> Snapshot {
    let rec: Snapshot = (snapshot-record $fams $boot $free $swapUsedMb (date now | format date "%Y-%m-%d %H:%M:%S"))
    let kept: Snapshots = (pruned-ledger $rows $rec $LEDGER_BOOTS)
    log-step "ram-clean: writing the snapshot ledger"
    (($kept | each {|r| $r | to json -r } | str join (char nl)) + (char nl)) | save --force --raw $SNAP_FILE
    $rec
}

# The ledger parsed ONCE at the boundary — every run reads the file a
# single time; the record filter is the shared lib's (a half-written line
# must never poison the ledger as a string row).
def ledger-rows []: nothing -> Snapshots {
    if not ($SNAP_FILE | path exists) { return [] }
    ledger-parse (open --raw $SNAP_FILE)
}

# The leak detector's VOICE: the baselines arrive as concrete snapshot
# options and eliminate ONCE at the top (lib leak-rows does the arithmetic) —
# below the guard every value is a Snapshot, never a mid-pipeline null probe.
def leak-report [
    now: FamilySums, prev: MaybeSnapshot, bootSnap: MaybeSnapshot,
    leakRunMb: Mb, leakBootMb: Mb, swapUsedMb: Mb,
]: nothing -> nothing {
    if $prev == null {
        emit "leak ledger: baseline captured — run again later and the growth per family appears here"
        emit $"swap used now: ($swapUsedMb) MB"
        return
    }
    let prevSnap: Snapshot = $prev
    let prevSwap: Mb = ($prevSnap.swapUsedMb? | default 0)
    let bootSwap: Mb = (if $bootSnap == null { $swapUsedMb } else { $bootSnap.swapUsedMb? | default 0 })
    let rows: LeakRows = (leak-rows $now $prevSnap $bootSnap $leakRunMb $leakBootMb)
    emit $'== leak suspects — runΔ ≥ ($leakRunMb) MB · bootΔ ≥ ($leakBootMb) MB =='
    if ($rows | is-empty) {
        emit "no family grew at the leak thresholds — memory is stable"
    } else {
        emit ($rows | table)
        emit $"swap used: ($swapUsedMb) MB — runΔ ($swapUsedMb - $prevSwap) MB · since boot +($swapUsedMb - $bootSwap) MB"
    }
}

# My ancestor chain + ALL its descendants is lib protect-set (tested); the
# local root is the interpreter's pid, passed at the edge.

# The island scan's impure edge: one ps feed with args, parsed once, then
# the PURE partition (protect set + idle/breather verdicts) from the lib.
def islands [prot: Pids]: nothing -> IslandScan {
    let rows: ArgsRows = (^ps -axo pid=,ppid=,pcpu=,args= | into string
        | lines
        | where {|l| ($l | str trim) != "" }
        | parse -r '^\s*(?<pid>\d+)\s+(?<ppid>\d+)\s+(?<cpu>[\d.]+)\s+(?<args>.+)$'
        | each {|{$pid, $ppid, $cpu, $args}|
            {pid: ($pid | into int), ppid: ($ppid | into int), cpu: ($cpu | into float), args: ($args | str trim)}
        })
    island-partition $rows $prot
}

# "total = 4096.00M used = 2434.00M free = ..." → the used MB (lib parse;
# the line arrives from the caller: ONE sysctl per phase, measured 24/11).

# A failed signal is TWO different facts — nu's kill error carries no errno,
# so ask ps: absent = already gone (harmless), present = the signal was
# refused (a root-owned process, measured 24/11: a Logi crashpad runs as
# root and ESRCH/EPERM read the same to nu). Extracted so kill-when stays flat.
def probe-failed [label: LabelText, failed: Pids]: nothing -> nothing {
    let {$stdout}: ShellRun = (^ps -p ($failed | str join ',') -o pid= | complete)
    let still: Pids = ($stdout | lines | where {|l| ($l | str trim) != "" } | each {|l| $l | str trim | into int })
    let gone: Pids = ($failed | where {|p| not ($p in $still)})
    if not ($gone | is-empty) {
        emit $"($label): already gone — no signal needed: ($gone | str join ', ')"
    }
    if not ($still | is-empty) {
        emit $"($label): signal refused — still alive: ($still | str join ', ')"
    }
}

# THE execute shape, once: when the run is a --clean and there is anything
# to kill, signal the pids BEST-EFFORT and speak the receipt. It replaced
# five verbatim copies of `if $clean and (...) { kill ...; emit ...; $pids }
# else { [] }` — the sixth copy would have had to remember the guard on its
# own. Per-pid `attempt`, because pids are a SNAPSHOT: a process can exit
# between the scan and the kill, and `kill` raises "process didn't terminate
# successfully" on a stale pid — one dead crashpad used to abort the whole
# run before the receipts pass (measured 24/11, exit 1, no stderr). An
# already-gone pid is a named outcome, never a failure.
def kill-when [clean: CleanFlag, label: LabelText, pids: Pids]: nothing -> Pids {
    if (not $clean) or ($pids | is-empty) { return [] }
    let tries: KillTries = ($pids | each {|p|
        {pid: $p, ok: (try { kill $p; true } catch { false })}
    })
    let signalled: Pids = ($tries | where ok | get pid)
    let failed: Pids = ($tries | where {|t| not $t.ok} | get pid)
    if not ($signalled | is-empty) {
        emit $"killed ($label): ($signalled | str join ', ')"
    }
    if not ($failed | is-empty) {
        probe-failed $label $failed
    }
    $pids
}

# --trend: the ledger's history as a time series — READ-ONLY, no snapshot
# written, exits before any plan or clean work.
def trend-report [runs: TrendRuns]: nothing -> nothing {
    let snaps: Snapshots = (ledger-rows | last $runs)
    if ($snaps | length) < 2 {
        emit "trend: not enough ledger rows yet — run ram-clean a few times first"
        return
    }
    let firstS: Snapshot = ($snaps | first)
    let lastS: Snapshot = ($snaps | last)
    emit $"== trend — last ($snaps | length) runs · ($firstS.stamp) → ($lastS.stamp) =="
    emit $"free: ($firstS.free)% → ($lastS.free)% · swap: ($firstS.swapUsedMb) → ($lastS.swapUsedMb) MB — Δ ($lastS.swapUsedMb - $firstS.swapUsedMb) MB"
    emit (trend-rows $snaps | table)
    emit "upRuns = runs where the family grew vs the previous snapshot — climbers sit near the run count, noise hovers around half"
}

# The ollama receipt: re-list the stopped models and name the outcome. Its
# own guard return keeps the --clean receipt pass free of nested branches.
def ollama-receipt [droppedModels: ModelNames]: nothing -> nothing {
    if ($droppedModels | is-empty) { return }
    let {$stdout}: ShellRun = (do { run-external $OLLAMA ps } | complete)
    let loaded2: ModelNames = (loaded-models $stdout)
    let stillLoaded: ModelNames = ($loaded2 | where {|m| $m in $droppedModels })
    if ($stillLoaded | is-empty) {
        emit $"ollama: ($droppedModels | str join ', ') → verified unloaded"
    } else {
        emit $"ollama: still loaded after stop: ($stillLoaded | str join ', ')"
    }
}

# The receipts pass: every kill re-verified against a fresh external-ps
# snapshot (the builtin ps's pid column lies — the process-liveness law;
# snap is the measured truth) — dead is a receipt, SURVIVED is named,
# respawned-by-design is the new state (LoginItems must come back SMALL).
def receipts-pass [isleKills: Pids, buildKills: Pids, spellKills: Pids, crashpadKills: Pids, loginKills: Pids, liRss: Mb, droppedModels: ModelNames, freeBefore: FreePct, swapUsed: Mb]: nothing -> nothing {
    let ps2: PsRows = (snap)
    for line in [(receipt-dead "islands" $isleKills $ps2) (receipt-dead "build daemons" $buildKills $ps2)] {
        if ($line != "") { emit $line }
    }
    for line in [(receipt-respawn "AppleSpell" $spellKills "AppleSpell" $ps2) (receipt-respawn "logi crashpad" $crashpadKills "logi_crashpad_handler" $ps2)] {
        if ($line != "") { emit $line }
    }
    if not ($loginKills | is-empty) {
        let liRss2: Mb = (rss-of (rss-snap) "LoginItems")
        emit (login-receipt $liRss $liRss2)
    }
    ollama-receipt $droppedModels
    let freeAfter: FreePct = (free-pct)
    let swapAfter: SwapLine = (swap-line)
    let swapUsedAfter: Mb = (swap-used-mb $swapAfter)
    emit $"after: free ($freeAfter)% · swap ($swapAfter)"
    emit $"freed: ($freeAfter - $freeBefore) points of free percentage · swap Δ ($swapUsedAfter - $swapUsed) MB"
    # The honest swap ceiling: killed processes release their swapped
    # pages (the Δ above), but pages of SURVIVING processes decompress
    # only on touch — the only full swap reset is a reboot (flushing
    # dynamic_pager needs SIP off and risks freezes — not sanctioned).
    if $swapUsedAfter > $SWAP_STALE_MB {
        emit $"swap: ($swapUsedAfter) MB remain — memory is clean, the swap floor is reboot-only"
    }
}

def main [
    --clean
    --trend                  # read-only: the ledger's history as a trend view, then exit
    --trend-runs: TrendRuns = 10  # snapshots in the trend window
    --leak-run-mb: Mb = 30        # family growth since the LAST run that flags a leak
    --leak-boot-mb: Mb = 150      # family growth since the BOOT that flags a leak
]: nothing -> nothing {
    let stamp: Stamp = (date now | format date "%Y-%m-%d %H:%M:%S")
    let ps: PsRows = (snap)
    let prot: Pids = (protect-set $ps $nu.pid)
    let rss: RssRows = (rss-snap)
    let freeBefore: FreePct = (free-pct)
    let swapBefore: SwapLine = (swap-line)
    let boot: Boot = (^sysctl -n kern.boottime | parse -r 'sec = (?<sec>\d+)' | get 0.sec | into int)
    let swapUsed: Mb = (swap-used-mb $swapBefore)
    emit $"== ram-clean ($stamp) — clean=($clean) trend=($trend) =="

    # -2. --trend: the ledger's history as a time series — READ-ONLY, no
    #     snapshot written, exits before any plan or clean work.
    if $trend {
        trend-report $trend_runs
        return
    }

    # -1. the leak ledger: read ONCE, write ONCE (pruned), diff the SAME
    #     family feed — one ps truth for the snapshot and the leak report.
    let ledger: Snapshots = (ledger-rows)
    let prev: MaybeSnapshot = (last-snapshot $ledger)
    let bootSnap: MaybeSnapshot = (boot-snapshot $ledger $boot)
    let fams: FamilySums = (families $rss | first 60)
    snapshot-write $ledger $fams $boot $freeBefore $swapUsed
    leak-report $fams $prev $bootSnap $leak_run_mb $leak_boot_mb $swapUsed

    # 0. the pattern surface: who holds the memory right now.
    emit $"before: free ($freeBefore)% · swap ($swapBefore)"
    emit "== top 10 memory citizens (MB) =="
    emit ($rss | sort-by -r rssMb | first 10 | select name pid rssMb cpu | table)

    # 1. Task-Island zcode-cli processes — descendant-aware: an island dies
    #    only when nothing below it breathes either.
    let scan: IslandScan = (islands $prot)
    emit $"islands: ($scan.killable | length) idle zcode-cli candidates — pids ($scan.killable | get pid | str join ', ')"
    for {$pid, $breatherPid, $breatherCpu} in $scan.held {
        emit $"island held: ($pid) — descendant ($breatherPid) breathes at ($breatherCpu)% — not killed"
    }
    let isleKills: Pids = (kill-when $clean "idle islands" ($scan.killable | get pid))

    # 2. ollama pattern: the brain's embedder stays, the rest reload on demand.
    let {$stdout}: ShellRun = (do { run-external $OLLAMA ps } | complete)
    let loaded: ModelNames = (loaded-models $stdout)
    let droppable: ModelNames = (droppable-models $loaded $KEEP_OLLAMA)
    emit $"ollama loaded: ($loaded | str join ', ') — keep ($KEEP_OLLAMA), drop: ($droppable | str join ', ')"
    let droppedModels: ModelNames = (if $clean and (($droppable | length) > 0) {
        for m in $droppable {
            let {$exit_code}: ShellRun = (do { run-external $OLLAMA stop $m } | complete)
            emit $"ollama stop ($m): exit ($exit_code)"
        }
        $droppable
    } else { [] })

    # 3. AppleSpell growth bug.
    let spell: Pids = ($ps | where name == "AppleSpell" | get pid)
    emit $"AppleSpell: ($spell | str join ', ')"
    let spellKills: Pids = (kill-when $clean "AppleSpell — it respawns small on demand" $spell)

    # 4. idle build daemons — Gradle AND Kotlin compile daemons, matched by
    #    their daemon markers (the java family also holds LIVE infra —
    #    brain/whatsdigest/bot daemons idle between work and are never
    #    touched; markers keep the class safe). Both respawn on the next
    #    build; an ACTIVE build breathes above the threshold.
    let builds: CpuRows = (^ps -axo pid=,pcpu=,args=
        | lines
        | where {|l| $l =~ 'GradleDaemon|KotlinCompileDaemon' }
        | each {|l| pid-cpu $l }
        | where {|r| $r.cpu < $IDLE_CPU })
    emit $"idle build daemons — gradle+kotlin: ($builds | length) — pids ($builds | get pid | str join ', ')"
    let buildKills: Pids = (kill-when $clean "idle build daemons (gradle+kotlin)" ($builds | get pid))

    # 5. LoginItems — the macOS host of the login-item daemons (the Logi
    #    services live INSIDE it). Measured 21/11: 1163 MB at 13:15 → 1549 MB
    #    at 19:11 with 100% cpu — THE felt leak. A restart respawns it clean.
    let loginItems: Pids = ($ps | where name == "LoginItems" | get pid)
    let liRss: Mb = (rss-of $rss "LoginItems")
    emit $"LoginItems — the login-item host where the Logi services live: ($liRss) MB"
    let loginKills: Pids = (kill-when $clean "LoginItems — it respawns clean and the login-item daemons come back with it" $loginItems)

    # 6. the Logi Options+ family — report + only the crash reporter dies.
    # Membership is the family TABLE's decision (its `^login` row keeps the
    # macOS processes out — the 21/11 false positives that inflated the
    # family by >1 GB live there, once).
    let logi: LogiRows = (logi-rows $rss)
    if ($logi | is-empty) {
        emit "logi family: not running"
    } else {
        emit ($logi | sort-by -r rssMb | table)
        emit $"logi family total: ($logi | get rssMb | math sum) MB — the single biggest optional block on this 16 GB Mac"
        emit "hint (web receipts 21/11): the daemon is a ~500 MB Electron app; alternatives = BetterMouse (paid), Mouser (open-source, HID++), LinguaX (native ~10 MB); or downgrade to 1.44.415778 with auto-updates OFF"
    }
    # Only the crash reporter dies — hoisted out of the report branch so
    # the receipts pass below can see what was killed.
    let crashpads: Pids = ($logi | where name == "logi_crashpad_handler" | get pid)
    let crashpadKills: Pids = (kill-when $clean "logi_crashpad_handler — it respawns when a crash needs reporting" $crashpads)

    if $clean {
        # The kill signal IS the event; the receipts pass re-reads ps at once.
        # A process caught mid-exit reads SURVIVED, never a guessed quiet gap.
        receipts-pass $isleKills $buildKills $spellKills $crashpadKills $loginKills $liRss $droppedModels $freeBefore $swapUsed
    } else {
        emit "plan only — re-run with --clean to execute"
    }
}
