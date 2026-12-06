# nushell-fp

The fleet's shared Nushell library, reduced to the modules with real
production callers. The no-weak-types law forbids `any`; generic combinator
libraries that existed only for their own tests and examples were deleted in
the Phase 2 modernization (2026-12-06) instead of being kept as academic
surface.

## Usage

```nu
use ~/Scripts/nushell-fp/mod.nu *
```

Or import a single module when the surface should stay narrow. Run the gate
before any commit:

```nu
nu ~/Scripts/nushell-fp/test.nu
```

## Modules

### types.nu — Option/Result ADTs (tagged records)

Uniform `{tag, value}` / `{tag, value, error}` records with the kap law
battery. This module is still in migration: its payload is `any`, and Phase 2
replaces it with concrete domain option/result types at the five real call
sites (`lib/tab`, `lib/index-brain`, `lib/ram-clean`, `scripts/index-brain`,
`scripts/ram-clean`).

### fmt.nu — display formatting

| function | summary |
|---|---|
| `human-num` | raw → K → M ladder, American system, trailing zeros trimmed |
| `hard-wrap` | split an unbreakable token into space-separated pieces |

### log.nu — the receipt voice

| function | summary |
|---|---|
| `emit-to` | print one line and append it to the script's run log |

### proc.nu — process-edge helpers

| function | summary |
|---|---|
| `fold-stderr` | fold a complete record's stderr (string or list) into one text; missing/null is empty |

### async.nu — one deferred process under a hard deadline

`run-capped` starts one job, mails its result under a per-call random tag and
returns the typed process record, or `null` when the budget expires. The old
generic `traverse-jobs`, `build-record-jobs` and `apply-async` had no
production importers and were removed with their `any` signatures.

### wait.nu — bounded readiness polling (retired next phase)

`wait-until` is kept only because its callers have not migrated yet. Phase 5
erases it: readiness is a completion event, or the script fails fast and the
supervisor retries. No new caller may import it.

### highlight.nu — terminal syntax highlighting

The live Nushell `config.nu` imports this module for `hl` and `out`. It stays
until its display ADT loses `any`; the shell config is then updated in the
same unit.

### telegram.nu — the deploy announce rung

| function | summary |
|---|---|
| `send-telegram` | POST one message; missing config/token/network is a silent no-op |

## Removed in the generic-`any` cleanup

`list.nu`, `currying.nu`, `combinators.nu`, `algebra.nu`, `json.nu`,
`lazy.nu`, `prop.nu`, and their tests and examples had zero production
importers. Nushell has no parametric aliases, so every one of them would
have needed an `any` payload or a full domain specialization. The owner's
decision is to eliminate `any`: unused abstractions are deleted, not kept.

The only remaining example, `examples/option-chain.nu`, demonstrates the
Option ADT and is rewritten with concrete types when `types.nu` migrates.

## Gate

`test.nu` nu-checks every module and runs every test under `tests/`. The
modernization audit (`Scripts/scripts/nu-audit.nu --findings`) tracks the
remaining `any` debt for the kept modules.
