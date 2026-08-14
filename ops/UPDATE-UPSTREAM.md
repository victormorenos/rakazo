# Updating Rakazo from upstream

Track upstream PRs, structural improvements, conflict decisions, and validation
results in [UPSTREAM-CHANGELOG.md](UPSTREAM-CHANGELOG.md). For the repeatable
Codex workflow, use
`.agents/skills/rakazo-upstream-maintenance/SKILL.md`.

The remotes and branches intentionally separate upstream code from product
changes:

```text
upstream/main  ->  fork/main  ->  fork/product (deploy)
```

`main` must remain fast-forwardable to the official Rakazo branch. Put all
custom infrastructure and future product work on `product`.

## Routine update

From a clean checkout:

```bash
git fetch upstream

git checkout main
git merge --ff-only upstream/main
git push origin main

git checkout product
git merge main
git push origin product
```

The `main` merge is deliberately `--ff-only`; if upstream history diverged,
stop and inspect rather than creating a product merge on `main`. The second
merge is where conflicts between the upstream release and our product changes
belong. Resolve and test there, keeping operational files under `ops/` and
avoiding unnecessary edits to upstream files.

After publishing `product`, deploy only that branch:

```bash
ssh <server>
cd /opt/rakazo/repository
./ops/deploy.sh
```

`ops/deploy.sh` refuses to deploy another branch and never deploys `main`
automatically. Review migrations and backup before every update; Prisma
`migrate deploy` is additive and must complete before API/worker traffic is
accepted.

## Conflict and rollback discipline

1. Back up PostgreSQL and DATA_DIR before merging a release.
2. Resolve conflicts only on `product`; do not force-push `main` or rewrite
   upstream history.
3. Run the repository checks and `docker compose ... config` with a test env.
4. Publish the tested product commit, then deploy it.
5. If the release is bad, stop deployment, retain the backup, and restore to a
   disposable project/host first. Do not use `down -v` or delete bind mounts as
   a rollback shortcut.
