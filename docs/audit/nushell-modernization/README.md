# Nushell modernization — inventory and backlog

Generated: 2026-12-06 (read-only snapshot)
Auditor: `scripts/nu-audit.nu` · rules: `lib/nu-code-laws.nu`
Inventory core: `lib/nu-audit.nu`

This directory is the audit's evidence, not a plan to apply blindly. Every
row is a **candidate** for the per-file migration loop; the source line is the
pointer, and `backlog.json` deliberately stores no source text, so no secret
or command payload is copied into the repository.

## Coverage

| Universe | Files | Lines |
|---|---:|---:|
| Canonical source | 299 | 25,473 |
| Canonical tests | 95 | 5,897 |
| Canonical examples | 0 | 0 |
| Canonical config (`config.nu`, `env.nu`) | 2 | 224 |
| **Canonical total** | **396** | **31,594** |
| Inventory-only | 409 | — |
| Unclassified | 0 | — |

Inventory-only: 277 worktree copies, 102 ephemeral `.zcode/workspace|tmp`
scripts, 12 installed hook symlinks, 15 vendored copies, 3 archives. They are
discovered and counted, never edit targets.

Canonical files by owner: `Scripts` 180 · `pg-base` 77 · `canonical-drills`
50 · `agent-brain` 29 · `zcode-bot-kotlin` 16 · `ZCode` 10 · `.zcode` 8 ·
`.agents` 7 · `bot` 4 · `whatsdigest-kt` 3 · `nushell-kb/notes` 3 · `kap` 3 ·
`cv` 2 · Nushell config 2 · `zcode-diff-ask` 1.

## Current findings

**661 raw candidates across 184 canonical files.** No canonical source file carries
a gate-blocking row (weak `any`, bare/inline record); the remainder is effect and
purity review plus test-file typing.

| Rule | Disposition | Count |
|---|---|---:|
| `process-exit` | edge review | 143 |
| `ambient-effect` | effects | 114 |
| `record-bare` | design review | 95 |
| `reassignment` | purity | 85 |
| `for-loop` | purity | 75 |
| `error-throw` | edge review | 65 |
| `mutation` | purity | 31 |
| `weak-any` | generic elimination | 27 |
| `polling` | reactive | 12 |
| `record-inline` | design review | 11 |
| `sleep` | reactive | 3 |

Top files by raw count: `tests/scripts/kotlin-law.nu` 35,
`zcode-bot-kotlin/scripts/watchdog-check.nu` 18,
`tests/lib/brain-baseline.nu` 17, `zcode-bot-kotlin/scripts/security-drill.nu`
15, `scripts/zcode-original.nu` 13,
`zcode-bot-kotlin/scripts/deploy-fork-and-retire.nu` 11,
`scripts/secret-scan.nu` 10.

The complete per-file/per-line list is `backlog.json`; `inventory.json` holds
the coverage universe. Do not trust a line after an edit: regenerate first.

## Reproduce

```nu
nu ~/Scripts/scripts/nu-audit.nu                  # coverage summary
nu ~/Scripts/scripts/nu-audit.nu --findings       # rule/file summary
nu ~/Scripts/scripts/nu-audit.nu --findings --json
```

Artifacts are regenerated with the same projections (no `text` field):

```nu
nu ~/Scripts/scripts/nu-audit.nu --json | from json
| each {|r| {path: $r.path, repo: $r.repo, kind: $r.kind, tracked: $r.tracked, lines: $r.lines, scope: $r.scope}}
| to json | save -f ~/Scripts/docs/audit/nushell-modernization/inventory.json
nu ~/Scripts/scripts/nu-audit.nu --findings --json | from json
| each {|r| {path: $r.path, line: $r.line, rule: $r.rule, severity: $r.severity, disposition: $r.disposition}}
| to json | save -f ~/Scripts/docs/audit/nushell-modernization/backlog.json
```

## Honest limits

- The line lexer masks comments, ordinary quoted strings and single-line raw
  strings. Multi-line raw strings and code inside `$"..."` interpolation are
  not yet parsed; Phase 1 closes those gaps before the auditor becomes a gate.
- A line candidate is not a semantic verdict: `print` in a test can be an
  intended edge, and an `any` in a generic function is still a candidate for
  removal under the owner's decision to eliminate every `any`.
- Discovery covers the approved owner roots, not protected macOS Library
  internals, Trash or downloaded data. Partial discovery is reported by the
  auditor, never silently treated as zero.
- `wait-until` and readiness polling are scheduled for erasure in Phase 5;
  this snapshot only locates them.
