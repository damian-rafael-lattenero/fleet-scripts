#!/opt/homebrew/bin/nu
# index-brain.nu — the brain's rebuild as ONE command: index everything, and
# when a layer blocks the index, repair that layer in dependency order.
#
# Denotation (the ADR line): this script denotes «the brain is rebuilt» — its
# value is a verdict per dependency layer plus the documents the index now
# holds. Every probe and repair is an effect at the edge; the ladder itself is
# DATA (an ordered list of layers), so the order cannot drift from the code.
#
# Modes (the owner's ruling, same as ram-clean): bare = --fix — the drill IS
# the default. `--check` is read-only: probes + freshness + smokes, no
# repairs, no indexing, no writes.
#
# The ladder (top blocks bottom):
#   1 launchd     the boot chain loaded (colima, stack-up, agent-brain, brain-mcp)
#   2 colima      the VM up            repair = the watchdog's own script
#   3 docker      the daemon answers   repair = await the socket creation event
#   4 containers  agent-brain-* healthy repair = docker compose up -d --wait
#   5 pgvector    pg answers + vector  repair = CREATE EXTENSION IF NOT EXISTS
#   6 ollama      embedder model loaded repair = ollama pull nomic-embed-text
#   7 serve       /ready: db + migrations + a real embedding probe
#                                      repair = launchctl kickstart -k, then ONE re-probe
#   8 index       BOTH legs, sequential (shared DB + one embedder — parallel
#                 would thrash ollama): `index` (corpus.txt) then `index-repos`
#   9 verify      doc count + freshest updated_at + query/memory/bus smokes
#
# Out of scope ON PURPOSE: the judge evals (real-questions, usage, shadow,
# dream) are MEASUREMENT, not rebuild — their door is `brain-eval` / the 04:00
# rag-nightly. This script rebuilds; it does not grade.
#
# Every run appends to ~/Library/Logs/index-brain.log (the fleet contract).
# aliases: loose

# long: 95 s warm (corpus 14 s + repos 68 s, measured 2026-12-05); a full re-embed is minutes
const BIN: string = "/Users/lattenero/Projects/agent-brain/core/build/install/agent-brain/bin/agent-brain"
const LOG_FILE: string = "/Users/lattenero/Library/Logs/index-brain.log"
const COMPOSE: string = "/Users/lattenero/Projects/agent-brain/docker-compose.yml"
const COLIMA_WATCHDOG: string = "/Users/lattenero/Projects/agent-brain/scripts/colima-watchdog.nu"
const COLIMA: string = "/opt/homebrew/bin/colima"
const OLLAMA: string = "/opt/homebrew/bin/ollama"
const EMBED_MODEL: string = "nomic-embed-text"
const SERVE_READY: string = "http://127.0.0.1:8765/ready"
const OLLAMA_TAGS: string = "http://127.0.0.1:11434/api/tags"
const PG_CONTAINER: string = "agent-brain-pg"
const PG_USER: string = "brain"
const DOCKER_SOCKET: path = "/Users/lattenero/.colima/default/docker.sock"
# the boot chain the health-check and stack-up already agree on
const AGENTS: list<string> = ["com.zcode.colima" "com.zcode.stack-up" "com.zcode.agent-brain" "com.zcode.brain-mcp"]

# The type aliases (the owner's law): every shape reads once. The probe
# verdicts, the concrete DocStats optional and the classifier ride
# lib/index-brain.nu (tested).
type Layer = record<name: string, hint: string, probe: closure, repair: closure>
type IndexLeg = record<leg: string, args: list<string>>
type LegResult = record<leg: string, ok: bool, exit: int, secs: int, detail: string>
type VerifyRow = record<check: string, ok: bool, detail: string>
type ShellRun = record<exit_code: int, stdout: string, stderr: string>
type ContainerRow = record<name: string, status: string>
type ContainerRows = table<name: string, status: string>

# boundary: /ready's JSON is an external contract; serve-verdict checks every field it reads.
type ReadyBody = any

use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use /Users/lattenero/Scripts/nushell-fp/mods/proc.nu fold-stderr
use ../lib/index-brain.nu *
use ../lib/json-lines.nu json-or-null
use ../lib/file-event.nu await-created

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: string]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

# The CLI needs the embedding key: a bare shell (and a launchd context) carries
# no env, so read the durable file per call — the same relay health-check.nu
# uses. Without it, index and the smokes die on "API key is not set".
const KEY_FILE: string = "/Users/lattenero/.zcode/agent-brain/judge-api-key"

def cli [args: list<string>]: nothing -> ShellRun {
    let key: string = (if ($KEY_FILE | path exists) { open --raw $KEY_FILE | str trim } else { "" })
    with-env {OPENCODE_API_KEY: $key, GLM_API_KEY: $key} { run-external $BIN ...$args | complete }
}

# The database the brain ACTUALLY uses: config-overridable, and the legacy
# `agent_brain` was abandoned for `agent_brain_go_qwen` — the receipts must
# read the service's DB, never a hardcoded name (measured 10/12).
def brain-db []: nothing -> string {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (cli ["config"])
    if $code != 0 { return "" }
    ($stdout | from json | get pg_url | split row '/' | last)
}

# ── the probes (pure reads: every external is parsed ONCE into a record) ──

def missing-agents []: nothing -> list<string> {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (^launchctl list | complete)
    if $code != 0 { return $AGENTS }
    # the table parse rides lib/index-brain.nu (missing-from, tested)
    missing-from $stdout $AGENTS
}

def probe-launchd []: nothing -> LayerProbe {
    let missing: list<string> = (missing-agents)
    let ok: bool = ($missing | is-empty)
    {ok: $ok, detail: (if $ok { "4/4 loaded" } else { $"missing: ($missing | str join ', ')" })}
}

def probe-colima []: nothing -> LayerProbe {
    let {exit_code: $code}: ShellRun = (^$COLIMA status | complete)
    {ok: ($code == 0), detail: (if $code == 0 { "up" } else { "down" })}
}

def probe-docker []: nothing -> LayerProbe {
    let {exit_code: $code}: ShellRun = (^docker ps --format "{{.Names}}" | complete)
    {ok: ($code == 0), detail: (if $code == 0 { "daemon answers" } else { "daemon not answering" })}
}

def probe-containers []: nothing -> LayerProbe {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (^docker ps --format "{{.Names}}\t{{.Status}}" | complete)
    if $code != 0 { return {ok: false, detail: "docker not answering"} }
    let rows: ContainerRows = ($stdout | lines | where {|l| ($l | str trim) != "" } | parse "{name}\t{status}")
    # the "(healthy)"-exact verdict rides lib/index-brain.nu (tested)
    containers-verdict $rows $PG_CONTAINER
}

def probe-pgvector []: nothing -> LayerProbe {
    let db: string = (brain-db)
    let {exit_code: $code, stdout: $stdout}: ShellRun = (^docker exec -i $PG_CONTAINER psql -U $PG_USER -d $db -t -A -c "select extversion from pg_extension where extname='vector';" | complete)
    if $code != 0 { return {ok: false, detail: "psql not answering"} }
    let v: string = ($stdout | lines | where {|l| ($l | str trim) != "" } | first | default "" | str trim)
    pgvector-verdict $v
}

def probe-ollama []: nothing -> LayerProbe {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (^curl -s -m 5 $OLLAMA_TAGS | complete)
    if $code != 0 or ($stdout | str trim | is-empty) { return {ok: false, detail: "ollama not answering"} }
    # the shape-checked parse: garbage or a wrong shape answers [] (the
    # shared gate), never a string flowing into the verdict
    let models: list<string> = (($stdout | json-or-null "record") | default {} | get -o models | default [] | get -o name | default [])
    ollama-verdict $models $EMBED_MODEL
}

def probe-serve []: nothing -> LayerProbe {
    let {exit_code: $code, stdout: $stdout}: ShellRun = (^curl -s -m 6 $SERVE_READY | complete)
    if $code != 0 or ($stdout | str trim | is-empty) { return {ok: false, detail: "/ready not answering"} }
    # the shape-checked parse: a non-JSON body answers the honest sentinel,
    # never a string flowing into the verdict
    let j: ReadyBody = (($stdout | json-or-null "record") | default {status: "unparseable"})
    serve-verdict $j
}

# ── the repairs: each returns when ITS OWN work is done ──────────────────

def repair-launchd []: nothing -> nothing {
    for label in (missing-agents) {
        let plist: string = ($"($env.HOME)/Library/LaunchAgents/($label).plist")
        if not ($plist | path exists) {
            emit $"   ($label).plist does not exist — cannot bootstrap"
            continue
        }
        let {exit_code: $code}: ShellRun = (^launchctl bootstrap $"gui/(id -u)" $plist | complete)
        emit $"   bootstrap ($label): exit ($code)"
    }
}

def repair-colima []: nothing -> nothing {
    # Composition, not a copy: the LaunchAgent's own watchdog starts the VM.
    let {exit_code: $code}: ShellRun = (^nu $COLIMA_WATCHDOG | complete)
    emit $"   colima-watchdog: exit ($code)"
}

def repair-docker []: nothing -> nothing {
    # Nothing to start that is not colima's job: the socket's creation IS the
    # event; no probe loop.
    let ok: bool = (await-created $DOCKER_SOCKET 60sec)
    let state: string = (if $ok { "socket up" } else { "socket did not appear" })
    emit $"   docker: ($state)"
}

def repair-containers []: nothing -> nothing {
    # `up -d --wait` returns when the healthchecks pass — the wait is docker's.
    let {exit_code: $code, stderr: $stderr}: ShellRun = (^docker compose -f $COMPOSE up -d --wait | complete)
    emit $"   compose up --wait: exit ($code)"
    if $code != 0 {
        emit $"   ($stderr | str substring 0..200)"
    }
}

def repair-pgvector []: nothing -> nothing {
    # psql returns AFTER the extension exists: the command is the completion.
    let db: string = (brain-db)
    let {exit_code: $code}: ShellRun = (^docker exec -i $PG_CONTAINER psql -U $PG_USER -d $db -c "create extension if not exists vector;" | complete)
    emit $"   create extension vector: exit ($code)"
}

def repair-ollama []: nothing -> nothing {
    emit $"   pulling ($EMBED_MODEL) (network — the one fix that can take minutes)…"
    # `ollama pull` streams until the model is stored: the command is the event.
    let {exit_code: $code}: ShellRun = (^$OLLAMA pull $EMBED_MODEL | complete)
    emit $"   ollama pull: exit ($code)"
}

def repair-serve []: nothing -> nothing {
    let {exit_code: $code}: ShellRun = (^launchctl kickstart -k $"gui/(id -u)/com.zcode.agent-brain" | complete)
    emit $"   kickstart com.zcode.agent-brain: exit ($code) — the ladder's one re-probe decides"
}

# ── the ladder as DATA: order = dependency order (top blocks bottom) ──
def layers []: nothing -> list<Layer> {
    [
        {name: "launchd", hint: "bootstrap the missing plists from ~/Library/LaunchAgents", probe: {|| probe-launchd }, repair: {|| repair-launchd }}
        {name: "colima", hint: "start the VM via its own watchdog", probe: {|| probe-colima }, repair: {|| repair-colima }}
        {name: "docker", hint: "await the docker socket creation event", probe: {|| probe-docker }, repair: {|| repair-docker }}
        {name: "containers", hint: "docker compose up -d --wait", probe: {|| probe-containers }, repair: {|| repair-containers }}
        {name: "pgvector", hint: "CREATE EXTENSION IF NOT EXISTS vector", probe: {|| probe-pgvector }, repair: {|| repair-pgvector }}
        {name: "ollama", hint: $"ollama pull ($EMBED_MODEL)", probe: {|| probe-ollama }, repair: {|| repair-ollama }}
        {name: "serve", hint: "launchctl kickstart -k com.zcode.agent-brain", probe: {|| probe-serve }, repair: {|| repair-serve }}
    ]
}

def probe-it [layer: Layer]: nothing -> LayerProbe {
    try { do $layer.probe } catch {|e| {ok: false, detail: $"probe raised: ($e.msg)"} }
}

# Probe → (in fix mode) repair once → re-probe. One repair per layer per run:
# a repair that needs a second pass is a bug to read, not to loop on. The
# re-probe is ONE attempt — no hidden wait, no invented interval.
def ensure [layer: Layer, fix: bool]: nothing -> LayerProbe {
    let before: LayerProbe = (probe-it $layer)
    if $before.ok {
        emit $"✅ ($layer.name) — ($before.detail)"
        return $before
    }
    if not $fix {
        emit $"✗ ($layer.name) — ($before.detail) · would: ($layer.hint)"
        return $before
    }
    emit $"🔧 ($layer.name) — ($before.detail) · repairing: ($layer.hint)"
    let {exit_code: $repairCode, stderr: $repairErr}: RepairOutcome = (repair-outcome $layer.repair)
    if $repairCode != 0 {
        emit $"   repair raised: ($repairErr | str substring 0..200)"
    }
    let after: LayerProbe = (probe-it $layer)
    let mark: string = (if $after.ok { "✅" } else { "✗" })
    emit $"($mark) ($layer.name) — ($after.detail)"
    $after
}

# ── the index + the receipts ──

def doc-stats []: nothing -> MaybeDocStats {
    let db: string = (brain-db)
    let {exit_code: $code, stdout: $stdout}: ShellRun = (^docker exec -i $PG_CONTAINER psql -U $PG_USER -d $db -t -A -c "select count(*)::text || '|' || coalesce(to_char(max(updated_at), 'YYYY-MM-DD'), '-') from documents;" | complete)
    if $code != 0 { return null }
    # the count|freshest parse rides lib/index-brain.nu (doc-stats-parse)
    doc-stats-parse $stdout
}

def index-legs []: nothing -> list<IndexLeg> {
    [
        {leg: "corpus.txt", args: ["index"]}
        {leg: "repos", args: ["index-repos"]}
    ]
}

def run-leg [leg: IndexLeg]: nothing -> LegResult {
    emit $"📚 indexing — ($leg.leg)…"
    let t0: datetime = (date now)
    let r: ShellRun = (cli $leg.args)
    let secs: int = ((((date now) - $t0) / 1sec) | into int)
    let ok: bool = ($r.exit_code == 0)
    let detail: string = (if $ok { "ok" } else { (fold-stderr $r | str substring 0..200) })
    let mark: string = (if $ok { "✅" } else { "✗" })
    emit $"($mark) index ($leg.leg) — ($secs)s ($detail)"
    {leg: $leg.leg, ok: $ok, exit: $r.exit_code, secs: $secs, detail: $detail}
}

def verify-rows []: nothing -> list<VerifyRow> {
    let q: ShellRun = (cli ["query" "nushell job recv timeout" "--k" "1"])
    let m: ShellRun = (cli ["memory" "search" "kap functional design" "--k" "1"])
    let b: ShellRun = (cli ["bus" "status"])
    [
        {check: "rag query", ok: ($q.exit_code == 0), detail: (if $q.exit_code == 0 { "ok" } else { fold-stderr $q | str substring 0..120 })}
        {check: "memory search", ok: ($m.exit_code == 0), detail: (if $m.exit_code == 0 { "ok" } else { fold-stderr $m | str substring 0..120 })}
        {check: "bus status", ok: ($b.exit_code == 0), detail: (if $b.exit_code == 0 { "ok" } else { fold-stderr $b | str substring 0..120 })}
    ]
}

def main [--check]: nothing -> nothing {
    let fix: bool = (not $check)
    let mode: string = (if $fix { "FIX" } else { "CHECK (read-only)" })
    let stamp: string = (date now | format date '%Y-%m-%d %H:%M:%S')
    emit $"== index-brain ($stamp) — mode ($mode) =="

    # Baseline BEFORE any repair: the delta is the receipt.
    let before: MaybeDocStats = (doc-stats)

    # Walk the ladder; the first dead layer blocks the rest (dependency order).
    mut blocked: string = ""
    mut dead: int = 0
    for layer in (layers) {
        if ($blocked != "") {
            emit $"⏭️  ($layer.name) — not attempted (blocked by ($blocked))"
            continue
        }
        let r: LayerProbe = (ensure $layer $fix)
        if not $r.ok {
            $blocked = $layer.name
            $dead = $dead + 1
        }
    }

    if ($blocked != "") {
        emit $"🛑 ladder blocked at ($blocked) — index legs skipped"
        exit 1
    }

    # The index legs: sequential on purpose (one DB, one embedder).
    let legResults: list<LegResult> = (if $fix {
        index-legs | each {|leg| run-leg $leg}
    } else {
        emit "⏭️  index legs skipped in --check mode"
        []
    })
    let legFailures: int = ($legResults | where {|r| not $r.ok} | length)

    # The receipts: docs before → after, plus the three smoke calls.
    let after: MaybeDocStats = (doc-stats)
    let delta: string = (delta-line $before $after)
    emit $"📄 documents: ($delta)"
    let checks: list<VerifyRow> = (verify-rows)
    $checks | each {|{$ok, $check, $detail}|
        let mark: string = (if $ok { "✅" } else { "✗" })
        emit $"($mark) ($check) — ($detail)"
    } | ignore
    let verifyFailures: int = ($checks | where {|c| not $c.ok} | length)

    if ($dead + $legFailures + $verifyFailures) > 0 {
        emit $"🛑 FAIL — ($dead) dead layers · ($legFailures) failed index legs · ($verifyFailures) failed smokes"
        exit 1
    }
    emit "✅ brain rebuilt — ladder green, index fresh, smokes green"
}
