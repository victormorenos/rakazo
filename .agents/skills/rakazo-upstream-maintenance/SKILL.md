---
name: rakazo-upstream-maintenance
description: Maintain the Rakazo fork boundary between upstream/main and product. Use when preparing an upstream PR, syncing upstream releases, porting structural fixes, resolving conflicts, or validating whether an upstream change is safe to merge and deploy.
---

# Rakazo upstream maintenance

Keep upstream contributions and product-only work separate. Read
`ops/UPDATE-UPSTREAM.md` and `ops/UPSTREAM-CHANGELOG.md` before changing a
branch or deciding how to resolve a conflict.

## Branch and remote invariants

- `upstream` points to `https://github.com/elie222/rakazo.git`.
- `origin` points to the fork.
- `main` tracks `upstream/main` and contains no product-only changes.
- `product` contains the deployed fork and is the only deployable branch.
- Never deploy, force-push, or rewrite `main` to resolve a product conflict.

## Start safely

1. Run `git status --short --branch`, inspect the current branch, and preserve
   unrelated changes and generated `.codex/` runtime files.
2. Run `git fetch upstream` and inspect the upstream `CONTRIBUTING.md`, CI
   workflow, and relevant history when the change is intended for upstream.
3. Do not stage with `git add -A` when the worktree contains unrelated files.
4. Use a temporary worktree from `upstream/main` to trial a port or conflict
   resolution before touching `product`.

## Scope lock before editing

Create a short scope record before changing files, either in the PR
description, the upstream changelog entry, or the task notes. Include:

- request identifier and the exact source commit, branch, or behavior being
  ported;
- upstream base commit;
- allowed files and allowed behavior;
- explicit out-of-scope files and behavior;
- classification: `exact-port`, `adapted-port`, or `redesign`.

Honor the classification literally:

- `exact-port` means reproduce the validated implementation, not a new
  abstraction, API, UX, schema, or architecture. Add only tests required to
  prove the same behavior when they are part of the agreed scope.
- `adapted-port` permits the smallest compatibility adaptation required by
  the current upstream base; document each deviation.
- `redesign` requires explicit approval before introducing new behavior.

If the requested scope changes, stop, update the scope record, and obtain the
new decision before editing. Review the final diff against the allowed-file
and behavior lists; any unrelated file or behavior blocks the PR or merge.

## Prepare an upstream PR

1. Start a contribution branch from the current `upstream/main`, for example
   `agent/<short-description>`.
2. Port only the minimal fix and focused tests. Do not include `ops/`, domain,
   VPS, desktop deployment, secrets, or other product-only changes.
3. Preserve upstream's current implementation when the surrounding code has
   changed; do not blindly cherry-pick an old product commit into a diverged
   upstream file.
4. Run the upstream checks: `pnpm verify:fast`, `pnpm check`, `pnpm lint`, and
   `git diff --check`.
5. Commit with a concise fix-oriented message, push the contribution branch,
   and open a draft PR targeting `elie222/rakazo:main` unless the user asks
   for a ready-for-review PR.
6. Record the PR, commit, scope, tests, status, and product follow-up in
   `ops/UPSTREAM-CHANGELOG.md`.

## Update the fork after upstream changes

Before touching `product`, create the required PostgreSQL and DATA_DIR backup
and review migrations, runtime, sandbox, and security changes.

Use the safe branch sequence:

```bash
git fetch upstream
git switch main
git merge --ff-only upstream/main
git push origin main

git switch product
git merge main
```

If the fast-forward fails, stop and inspect the divergence. Resolve conflicts
only on `product`, run the complete validation gates, update the changelog,
push the tested product commit, and deploy only after the review is complete.

When an upstream PR contains a patch already present in `product`, do not
cherry-pick it again and do not rewrite product history. Keep the canonical
upstream implementation after the merge, preserve product-only behavior, and
record the duplicate-patch resolution in `ops/UPSTREAM-CHANGELOG.md`.

## Decide conflicts deliberately

Classify each conflict before editing it:

- **Already included upstream:** remove the duplicate product patch and keep
  the upstream implementation; record the equivalence.
- **Non-overlapping product behavior:** merge both sides and add regression
  tests for the product behavior.
- **Structural/API/runtime behavior:** compare contracts and data flow, port
  the smallest compatible product layer, and run unit, type, integration, and
  Compose validation before deployment.
- **Migration, secret, sandbox, security, or data-loss risk:** stop and ask
  for a decision; do not guess and do not deploy.

Never resolve by accepting all of `product` into `main`, deleting persistent
data, using `docker compose down -v`, or running Docker prune commands.

## Validation gates

At minimum, run:

```bash
git diff --check
pnpm verify:fast
pnpm check
pnpm lint
```

For changes touching deployment or runtime boundaries, also validate the
Compose configuration, health endpoint, persistence, backup/restore plan, and
the affected user flow in an isolated environment. Preserve `AGENT_RUNTIME=pi`,
`SANDBOX_PROVIDER=docker`, encrypted credentials, and project-specific Docker
networks unless the change explicitly requires otherwise.

Record failed checks, warnings, skipped checks, and the reason for any manual
validation that cannot safely run on the live deployment.

Before a production deploy, create the required backup with
`./ops/backup.sh <label>` from `/opt/rakazo/repository`. Then deploy only the
tested `product` checkout with `./ops/deploy.sh`; never use
`docker compose down -v`, Docker prune commands, or a deploy from `main`.
Confirm the five essential healthchecks, the API health endpoint, the public
HTTPS endpoint, and Git synchronization after the deploy.

## Changelog discipline

For every upstream PR or release, record:

- identifier, URL, branch, base commit, and current status;
- whether it is an upstream contribution or product-only change;
- files and architectural area affected;
- conflict classification and resolution decision;
- exact validation commands and results;
- the follow-up needed when the PR is merged upstream.

Keep the entry short and link to detailed operational procedures instead of
copying deployment secrets or long logs.
