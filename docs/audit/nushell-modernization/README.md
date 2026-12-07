# Nushell modernization — inventory and backlog

Generated: 2026-12-06 (post-migration snapshot)
Auditor: `scripts/nu-audit.nu` · rules: `lib/nu-code-laws.nu`
Inventory core: `lib/nu-audit.nu`

This directory is the audit's evidence, not a plan to apply blindly. The
strict-law migration is closed (zero gate-blocking rows, zero coverage gaps);
every remaining row is a **candidate** for semantic review at an edge, and the
source line is the pointer. `backlog.json` deliberately stores no source text,
so no secret or command payload is copied into the repository.

## Coverage

| Universe | Files | Lines |
|---|---:|---:|
| Canonical source | 299 | 26,556 |
| Canonical tests | 188 | 11,650 |
| Canonical examples | 0 | 0 |
| Canonical config (`config.nu`, `env.nu`) | 2 | 224 |
| **Canonical total** | **489** | **38,430** |
| Inventory-only | 1,525 | — |
| Unclassified | 0 | — |

Inventory-only: 1,393 worktree copies, 102 ephemeral `.zcode/workspace|tmp`
scripts, 12 installed hook symlinks, 15 vendored copies, 3 archives. They are
discovered and counted, never edit targets.

Canonical files by owner: `Scripts` 217 · `pg-base` 78 · `agent-brain` 51 ·
`canonical-drills` 50 · `zcode-bot-kotlin` 27 · `ZCode` 17 · `.agents` 12 ·
`.zcode` 8 · `bot` 7 · `kap` 6 · `whatsdigest-kt` 5 · `nushell-kb/notes` 5 ·
`cv` 3 · Nushell config 2 · `zcode-diff-ask` 1.

## Current findings

**562 raw candidates across 194 canonical files** (source 478 · test 76 ·
config 8). No canonical file carries a gate-blocking row (weak `any`, bare or
inline record, list-of-record); the remainder is effect and purity review,
where a `print` or an `exit` at an edge is usually the intended shape.

| Rule | Disposition | Count |
|---|---|---:|
| `process-exit` | edge review | 164 |
| `ambient-effect` | effects | 118 |
| `reassignment` | purity | 86 |
| `for-loop` | purity | 80 |
| `error-throw` | edge review | 66 |
| `mutation` | purity | 31 |
| `polling` | reactive | 12 |
| `sleep` | reactive | 3 |
| `purity-unclassified` | purity | 2 |

Top files by raw count: `zcode-bot-kotlin/scripts/watchdog-check.nu` 18,
`zcode-bot-kotlin/scripts/security-drill.nu` 15, `scripts/zcode-original.nu`
13, `zcode-bot-kotlin/scripts/deploy-fork-and-retire.nu` 11,
`scripts/secret-scan.nu` 10, `kap/scripts/bump-consumers-on-release.nu` 10,
`ZCode/scripts/lib/fork-ops.nu` 10.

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
  not parsed; this audit is an inventory, never the write gate. The gates are
  the hooks (typing, alias law, AST anti-patterns) plus `test-laws --check`.
- A line candidate is not a semantic verdict: `print` at a CLI edge or `exit`
  in a test harness is the intended shape; an `any` survives only as a
  `# boundary:`-justified alias at an external-data edge.
- Discovery covers the approved owner roots, not protected macOS Library
  internals, Trash or downloaded data. Partial discovery is reported by the
  auditor, never silently treated as zero.
- `wait-until` is erased; the three `sleep` rows remain suspects for the
  semantic review (the law allows only a ≤ 2 s mechanical race gap).
