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

### wait.nu — REMOVED (Phase 5, 2026-12-06)

`wait-until` was bounded polling: a probe loop with a sleep between attempts,
which the event-bound law forbids. Its callers now await a real completion
event (`~/Scripts/lib/file-event.nu` watches a path creation; `job recv
--timeout` is the deadline) or run a synchronous command whose return IS the
completion. No new caller may reintroduce a probe loop.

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

`types.nu` was different: five modules really used its Option/Result. It was
replaced at those sites by concrete `oneof<DocStats, nothing>`,
`oneof<Snapshot, nothing>`, and a flat `LabelVerdict`; the generic ADT and its
example were then deleted.

`highlight.nu` followed: rendering arbitrary pipeline values cannot be typed
without `any`. Its only consumer was the live `config.nu` `hl`/`out` helpers;
that import was removed with a backup and the shell now uses builtin
`nu-highlight`, `bat` and `to nuon` directly.

The only remaining example, `examples/option-chain.nu`, demonstrates the
Option ADT and is rewritten with concrete types when `types.nu` migrates.

## Gate

`test.nu` nu-checks every module and runs every test under `tests/`. The
modernization audit (`Scripts/scripts/nu-audit.nu --findings`) tracks the
remaining `any` debt for the kept modules.
