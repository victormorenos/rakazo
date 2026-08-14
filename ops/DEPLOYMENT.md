# Rakazo deployment

This fork deploys only `product` with Docker Compose. `main` tracks the
upstream code line and is never a deployment branch. The supported target
layout is:

```text
Public origin (stable across migrations):
https://rsteverakazo.professordoiphone.com.br
```

The Cloudflare DNS record may point this hostname at Server 37 initially and
at the OVHcloud VPS later. The application URL variables and Nginx
`server_name` stay unchanged during that move.

The supported filesystem layout is:

```text
/opt/rakazo/
├── repository/              # clone of the fork, branch product
├── data/
│   ├── homes/               # bot homes
│   ├── artifacts/           # generated artifacts
│   └── push-tokens/         # notification tokens
├── postgres/                # PostgreSQL 16 data, outside DATA_DIR
├── backups/                 # rakazo.sql and homes.tgz
├── config/
│   └── env.backup.example   # variable names only
└── scripts/                 # optional local operator scripts
```

## First installation

Run these commands from `/opt/rakazo/repository` on the target host after
Docker Engine and Docker Compose v2 are installed:

```bash
git clone --branch product https://github.com/victormorenos/rakazo.git /opt/rakazo/repository
cd /opt/rakazo/repository
./ops/bootstrap.sh
```

`bootstrap.sh` creates `.env` with fresh random values for
`BETTER_AUTH_SECRET`, `ENCRYPTION_KEY`, `POSTGRES_PASSWORD`, and
`SANDBOX_SUPERVISOR_TOKEN`. It is idempotent: if `.env` already exists, it
does not replace any secret. Set the permanent public origin and keep the
application bindings private:

```dotenv
BETTER_AUTH_URL=https://rsteverakazo.professordoiphone.com.br
WEB_ORIGIN=https://rsteverakazo.professordoiphone.com.br
API_URL=https://rsteverakazo.professordoiphone.com.br
WEB_BIND_ADDRESS=127.0.0.1
WEB_ALLOWED_HOSTS=rsteverakazo.professordoiphone.com.br
```

Use [nginx/rakazo.conf.example](nginx/rakazo.conf.example) as the separate
Rakazo virtual host after reviewing the existing Nginx configuration. It
already names `rsteverakazo.professordoiphone.com.br` and proxies only to the
loopback Web binding. `WEB_ALLOWED_HOSTS` is a comma-separated Vite preview
allowlist; use hostnames only, without a scheme or port. Keep Cloudflare's
TLS/origin mode consistent with the certificate configuration on the host;
never commit certificate or key material. The hostname is not changed when
Rakazo moves to OVHcloud.

`OPENROUTER_API_KEY` may remain empty. Keep `AGENT_RUNTIME=pi` and
`SANDBOX_PROVIDER=docker`; connect OpenAI Codex/ChatGPT Plus or Pro during
Rakazo onboarding. The API/worker do not receive the Docker socket. Only the
private supervisor container mounts `/var/run/docker.sock`, and bot computer
containers are attached to the project-specific `rakazo_internal` network.
PostgreSQL is additionally isolated on `rakazo_backend`, shared only with the
API and worker.

## Deploy and health validation

```bash
cd /opt/rakazo/repository
./ops/deploy.sh
```

The script refuses another branch, tracked local changes, template secrets,
or non-`docker`/non-`pi` runtime settings. It fast-forwards from
`origin/product`, builds the pinned lockfile, starts PostgreSQL and the
computer image, runs Prisma migrations, starts the supervisor/API/worker/Web,
and waits for Compose healthchecks for all five services. It also checks
`GET /health` and the Web root when `curl` is available. It never runs
`docker compose down -v`, Docker prune commands, or a system-wide cleanup.

The normal host bindings are loopback-only:

| Component | Container | Default host binding | Public? |
| --- | ---: | --- | --- |
| Web | 5173 | `127.0.0.1:5173` | only through reviewed proxy |
| API | 3100 | `127.0.0.1:13100` | no |
| PostgreSQL | 5432 | `127.0.0.1:5433` | no; API uses Compose DNS |
| Supervisor | 7091 | none | no |
| Bot computers | 6080 | dynamic loopback ports | no |

If a host port is occupied, change only the corresponding `*_HOST_PORT` value
in `.env`; container ports and Compose service URLs remain unchanged. Do not
publish PostgreSQL or the supervisor. Prefer an SSH tunnel for diagnostics. If
a temporary IP-only test is unavoidable, expose only Web with
`WEB_BIND_ADDRESS=0.0.0.0` and a restricted firewall rule, never change the
permanent public URL variables, and restore the loopback binding afterwards.

## Bot containers and consistency windows

Each bot computer receives `rakazo.managed=true`,
`rakazo.project=<COMPOSE_PROJECT_NAME>`, `rakazo.botId`, and
`rakazo.workspaceId` labels, and its name starts with `rakazo-bot-`. List or
stop only this installation’s labeled bots with:

```bash
./ops/bots.sh list
./ops/bots.sh stop --confirm
```

`backup.sh` does not stop bots; take a quiet application window if the backup
must exclude writes made during the dump/archive. `restore.sh --confirm`
stops only labeled bots before replacing the target database and DATA_DIR.
Containers from an older installation without `rakazo.project` are not
automatically touched; inspect them separately before a cutover.

## Persistence and backup

`docker compose down` without `-v`, redeploys, and image rebuilds preserve both
bind mounts. Never delete `/opt/rakazo/data`. The encrypted credentials in the
database are unreadable after a secret-key change, so preserve at least
`BETTER_AUTH_SECRET`, `ENCRYPTION_KEY`, `SANDBOX_SUPERVISOR_TOKEN`,
`POSTGRES_PASSWORD`, and any provider credentials. The names to retain are
listed in `/opt/rakazo/config/env.backup.example`; it contains no values.

Create a backup while the stack is healthy:

```bash
cd /opt/rakazo/repository
./ops/backup.sh
# or choose a stable name:
./ops/backup.sh before-upstream-20260814
```

Each backup directory under `/opt/rakazo/backups` contains at least
`rakazo.sql` and `homes.tgz`. The SQL dump is made inside the project’s own
PostgreSQL container; `homes.tgz` archives the persistent DATA_DIR tree
(`homes`, `artifacts`, and `push-tokens`) while excluding the separate
`/opt/rakazo/postgres` bind mount.

Restore is intentionally guarded because it replaces live application data:

```bash
cd /opt/rakazo/repository
./ops/restore.sh /opt/rakazo/backups/<stamp> --confirm
```

The wrapper requires an explicit confirmation, checks a `rakazo`/`rakazo-*`
Compose project, refuses a non-empty DATA_DIR unless `--allow-existing` is
also supplied, stops labeled bots and only this project’s services, replaces
the target database, restores the SQL and DATA_DIR archive, and starts
this project again. It never removes volumes. Test restores on a fresh
isolated VPS or a disposable Compose project first; `--allow-existing` is an
operator decision for an intentionally prepared target and still replaces the
database. When that flag is used, the previous DATA_DIR is moved under
`/opt/rakazo/data.before-restore-*` for manual rollback review rather than
being silently deleted.

## Onboarding check

Open the configured Web URL and register the first owner. Complete the model
step with the existing OpenAI Codex/ChatGPT flow, create a bot, and send a
small test message. Confirm that API `/health`, Web, PostgreSQL, worker,
supervisor, and the bot computer are healthy before accepting users.
