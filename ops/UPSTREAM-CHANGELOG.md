# Upstream contribution and structural-change map

This file tracks changes that we propose to Rakazo upstream and structural
changes that remain product-only. It is the decision log for keeping
`upstream/main`, fork `main`, and deployed `product` separate.

Operational procedures live in [UPDATE-UPSTREAM.md](UPDATE-UPSTREAM.md). The
repeatable Codex workflow lives in
`.agents/skills/rakazo-upstream-maintenance/SKILL.md`.

## Invariants

```text
elie222/rakazo:main  ->  victormorenos/rakazo:main  ->  product (deploy)
                                  \
                                   -> contribution branches (upstream PRs)
```

- `main` follows the upstream line and must remain free of product-only work.
- `product` is the only deployment branch and may contain infrastructure,
  domain, desktop, model, and product adaptations.
- An upstream PR must start from the current `upstream/main` and contain only
  the smallest portable fix plus focused tests.
- A future upstream release is first integrated into `main` with
  `--ff-only`; conflicts with product work belong on `product`.

## Current upstream contributions

| ID | Change | Upstream target | Head | Status | Architectural area |
| --- | --- | --- | --- | --- | --- |
| UP-001 | [Sanitize connector tool names for OpenAI Codex](https://github.com/elie222/rakazo/pull/1) | `elie222/rakazo:main` | `6681843` (merged as `d29c009`) | Merged upstream 2026-08-14 | Pi adapter boundary; connector/tool compatibility |

### UP-001 — connector tool-name compatibility

- **Problem:** discovered connector names can contain `.`, `/`, whitespace,
  accents, or Unicode, while the OpenAI Codex function-tool contract accepts
  only `[a-zA-Z0-9_-]` and a maximum of 64 characters.
- **Portable fix:** normalize only the model-facing name, preserve the
  original connector name for dispatch, and make normalized names unique and
  deterministic. Apply the same boundary to nested subagents.
- **Files:** `packages/adapters/src/pi-runtime.ts` and
  `packages/adapters/src/pi-runtime.test.ts`.
- **Upstream base:** `c4a5f9b` (the upstream `main` fetched on 2026-08-14).
- **Product source:** `product` commit `fd39f9d` was validated in the fork;
  contribution commit `6681843` was reapplied on the current upstream base so
  product-only changes are not included in the PR.
- **Validation before integration:** `pnpm verify:fast` (150 passed, 18
  skipped), `pnpm check` (19 tasks passed), and `git diff --check`.
- **Product follow-up after merge:** completed on 2026-08-14. Fork `main` was
  fast-forwarded from `c4a5f9b` to upstream merge `d29c009`; `product` was then
  merged from `main`. The duplicate local tool-name implementation was
  reconciled with the canonical upstream implementation while preserving the
  product-only OAuth and model-effort behavior.
- **Lint note:** `pnpm lint` remains blocked by a pre-existing import-order and
  formatting failure in `apps/web/vite.config.ts`; this merge did not modify
  that file. The Biome configuration deprecation is informational.
- **Deployment:** backup `pre-upstream-merge-20260814-184534` was created on
  OVH with readable `rakazo.sql` and `homes.tgz`. Product merge commit `0725cae`
  was deployed through `ops/deploy.sh`; PostgreSQL, supervisor, API, worker,
  and Web reported healthy, the local API health endpoint returned 200, and
  `https://steverakazo.professordoiphone.com.br/` returned 200. Rollback starts
  from that backup and the previous product commit; do not overwrite live data
  without an isolated restore validation.
- **Conflict note:** direct cherry-pick of the fork commit onto the current
  upstream base conflicted in `pi-runtime.ts`; future ports must preserve the
  upstream implementation around the changed tool-building path.

## Product-only structural changes

These changes are intentionally not part of UP-001. Keep them on `product`
unless a separate upstream contribution is prepared.

| Change | Commit | Reason it remains product-only |
| --- | --- | --- |
| OAuth runtime credential persistence and model settings | `c612960` | Product UX, credential lifecycle, and deployment behavior |
| Configurable model reasoning effort | `53956d3` | Product UX, persisted per-credential setting, and Pi runtime behavior; no upstream change requested yet |
| Desktop launcher for the deployed endpoint | `8dcfe43` | Product-specific Electron entry point and public origin |
| Portable deployment, Server 37 isolation, HTTPS, backup, restore, and migration operations | `caf2c73` and subsequent `ops/` commits | Fork infrastructure and environment-specific operations |

The model settings UI exposes only the effort levels advertised by Pi for the
selected model and stores the choice as `defaultThinkingLevel` alongside the
encrypted provider credential. Existing credentials default to `off`; the runtime clamps
stale or unsupported values before starting a run, including nested subagents.

## Future update decision record

For every upstream release or merged PR, add one entry using this template:

```markdown
### UP-XXX — short title

- **Upstream reference:** PR/commit URL, upstream commit, and date.
- **Local base:** fork `main` before the update.
- **Files/area:** affected packages, runtime boundary, schema, sandbox, or UI.
- **Classification:** already included / non-overlapping / structural / risky.
- **Decision:** exact behavior retained from upstream and exact product behavior
  retained or reimplemented.
- **Conflict:** none, or a concise description of the conflict and resolution.
- **Validation:** commands, results, skipped checks, and manual observations.
- **Deployment:** backup name, product commit, health result, and rollback plan.
- **Follow-up:** remaining work, maintainer feedback, or next review date.
```

## Required update sequence

1. Back up PostgreSQL, DATA_DIR, and preserved secrets before merging or
   deploying an upstream release.
2. Fetch and inspect upstream history, release notes, migrations, CI, runtime,
   sandbox, and security changes.
3. Fast-forward `main` only. If it cannot fast-forward, stop and inspect the
   repository relationship.
4. Merge `main` into `product`; resolve and test conflicts only there.
5. Run `git diff --check`, `pnpm verify:fast`, `pnpm check`, `pnpm lint`, and
   any targeted runtime, Compose, persistence, backup/restore, or health tests.
6. Record the decision in this file, push `product`, and deploy with
   `ops/deploy.sh` only after all essential checks pass.
7. If a conflict affects migrations, secrets, sandbox isolation, security,
   persistent data, or user-visible behavior in an ambiguous way, stop and
   request a decision instead of guessing.

## What not to record

Do not put `.env` values, OAuth tokens, API keys, private SSH material, full
production logs, or user message contents in this file or in an upstream PR.
