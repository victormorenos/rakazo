# Rakazo migration to a new VPS

The installation is designed so the VPS is disposable. Do not change the
encryption/authentication secrets during the move: existing sessions and
encrypted model/provider credentials depend on them.

The public origin is permanent and does not change with the VPS:

```text
https://steverakazo.professordoiphone.com.br
```

Cloudflare should point this same hostname at Server 37 before migration and
at the OVHcloud VPS during cutover. Do not create a second Rakazo hostname.

## Source: Servidor 37

From the repository checkout, stop new work and create a named backup:

```bash
cd /opt/rakazo/repository
./ops/backup.sh before-ovh-migration-YYYYMMDD
```

`backup.sh` leaves bot computers running. For a quiescent final cutover,
review `./ops/bots.sh list` and then run `./ops/bots.sh stop --confirm` before
the final backup; the command is label-scoped to this Rakazo installation.

Copy the complete backup directory to a secure transfer location. Separately
copy the values (not the template) for every variable listed in
`/opt/rakazo/config/env.backup.example`. At minimum preserve:

```text
BETTER_AUTH_SECRET
ENCRYPTION_KEY
SANDBOX_SUPERVISOR_TOKEN
POSTGRES_PASSWORD
DATABASE_URL
```

Also preserve any configured `OPENROUTER_API_KEY`, `E2B_API_KEY`,
`COMPOSIO_API_KEY`, SMTP/VAPID values, and other provider credentials. Codex
OAuth credentials are stored encrypted in PostgreSQL, so the database dump and
`ENCRYPTION_KEY` are both required. Never put these values in Git, an issue,
or a chat transcript.

Before the final cutover, verify the source archive is readable:

```bash
tar -tzf /opt/rakazo/backups/before-ovh-migration-YYYYMMDD/homes.tgz >/dev/null
test -s /opt/rakazo/backups/before-ovh-migration-YYYYMMDD/rakazo.sql
```

## Destination: clean OVHcloud VPS

Install Docker Engine and Compose v2, then create the same root and clone the
published product branch:

```bash
git clone --branch product https://github.com/victormorenos/rakazo.git /opt/rakazo/repository
cd /opt/rakazo/repository
./ops/bootstrap.sh
```

Replace the generated `.env` with a mode-600 file containing the preserved
secrets and the destination’s URL/binding values. Keep these deployment
settings unless there is a deliberate change:

```dotenv
COMPOSE_PROJECT_NAME=rakazo
DATA_DIR=/data
RAKAZO_BASE_DIR=/opt/rakazo
RAKAZO_DATA_HOST_DIR=/opt/rakazo/data
RAKAZO_POSTGRES_DATA_HOST_DIR=/opt/rakazo/postgres
RAKAZO_BACKUP_DIR=/opt/rakazo/backups
SANDBOX_PROVIDER=docker
AGENT_RUNTIME=pi
WAKEUP_DRIVER=graphile
```

Keep the public URL variables set to the permanent hostname. Only the
Cloudflare DNS target and any host-side reverse-proxy/certificate settings
change during migration. Keep API, PostgreSQL, supervisor, and Web container
bindings private:

```dotenv
BETTER_AUTH_URL=https://steverakazo.professordoiphone.com.br
WEB_ORIGIN=https://steverakazo.professordoiphone.com.br
API_URL=https://steverakazo.professordoiphone.com.br
WEB_BIND_ADDRESS=127.0.0.1
WEB_ALLOWED_HOSTS=steverakazo.professordoiphone.com.br
```

On the new VPS, recreate the ACME webroot and issue the certificate after
Cloudflare points the hostname to the new address. The Nginx template expects
these paths:

```bash
sudo install -d -m 755 /www/wwwroot/steverakazo-acme
sudo certbot certonly --webroot \
  -w /www/wwwroot/steverakazo-acme \
  -d steverakazo.professordoiphone.com.br
```

Before issuance, serve only the port-80 ACME block; enable the final port-443
block from `ops/nginx/rakazo.conf.example` after both certificate files exist.
Then run `nginx -t` and reload Nginx. Install the repository deploy hook and
validate renewal on the new VPS:

```bash
sudo install -m 755 ops/certbot-deploy-hook.sh \
  /etc/letsencrypt/renewal-hooks/deploy/rakazo-nginx-reload
sudo certbot renew --dry-run --no-random-sleep-on-renew \
  --cert-name steverakazo.professordoiphone.com.br
```

Certbot's renewal timer should remain enabled. The certificate files are
host-local and must be reissued or securely provisioned on OVHcloud; they are
not part of the Rakazo backup or Git repository.

Ensure the required directories exist and are owned appropriately for Docker
before restore:

```bash
mkdir -p /opt/rakazo/data/homes /opt/rakazo/postgres /opt/rakazo/backups
chmod 755 /opt/rakazo/data /opt/rakazo/data/homes /opt/rakazo/postgres /opt/rakazo/backups
```

Copy the source backup directory to `/opt/rakazo/backups/` and restore it
before onboarding any new users:

```bash
cd /opt/rakazo/repository
./ops/restore.sh /opt/rakazo/backups/before-ovh-migration-YYYYMMDD --confirm
./ops/deploy.sh
```

`restore.sh` starts only the project’s PostgreSQL, waits for its healthcheck,
stops labeled bot containers, drops/recreates the target database, restores
`rakazo.sql`, extracts the DATA_DIR archive `homes.tgz` into the destination
DATA_DIR, and brings the project back up. It does not use `down -v`, remove
volumes, or touch another Compose project. Restore on a clean destination is
preferred; use `--allow-existing` only after an operator has confirmed the
replacement is safe (the previous DATA_DIR is moved aside under the base
directory).

## Cutover checklist

1. Confirm all five Compose services are healthy and API `/health` responds.
2. Sign in with an existing user and confirm bots, homes, artifacts, and model
   connections are present.
3. Change the existing Cloudflare DNS record for
   `steverakazo.professordoiphone.com.br` to the new VPS and wait for
   propagation.
4. Keep the three public URL variables on the permanent hostname, then run
   `./ops/deploy.sh`.
5. Only after validation, stop the old Rakazo project on Servidor 37. Keep its
   final backup until the retention period expires.

## Final cleanup on Servidor 37

Do not clean the old installation during preparation or before the public
hostname has been validated on OVHcloud. The cleanup is a separate, deliberate
decommission step after the final backup, restore validation, DNS cutover, and
an agreed observation period.

From Servidor 37, first create and verify the final backup:

```bash
cd /opt/rakazo/repository
./ops/backup.sh before-server-37-decommission-YYYYMMDD
test -s /opt/rakazo/backups/before-server-37-decommission-YYYYMMDD/rakazo.sql
tar -tzf /opt/rakazo/backups/before-server-37-decommission-YYYYMMDD/homes.tgz >/dev/null
```

Then stop only Rakazo-managed bot computers and review the exact container
list before removing them:

```bash
./ops/bots.sh list
./ops/bots.sh stop --confirm
docker ps -a \\
  --filter label=rakazo.project=rakazo \\
  --filter label=rakazo.managed=true \\
  --filter name=^/rakazo-bot- \\
  --format 'table {{.ID}}\\t{{.Names}}\\t{{.Status}}'
```

After confirming that the list contains only the old Rakazo bot containers,
remove those stopped containers by their displayed IDs, then bring down only
the Compose project:

```bash
docker rm <reviewed-rakazo-bot-id> [<another-reviewed-id> ...]
docker compose -p rakazo down
```

This removes Rakazo containers and its project networks but keeps the bind
mounted PostgreSQL, DATA_DIR, backups, and configuration. Do not use
`docker compose down -v`, `docker system prune`, `docker volume prune`, or a
global image/cache cleanup on Servidor 37. Keep `/opt/rakazo/backups` and the
preserved secret record until the agreed retention period ends; remove the
remaining `/opt/rakazo` data only as a separately approved final disposal
step.

No code or data path may depend on the old IP, hostname, host databases,
Docker networks, or services. The only required host roots are
`/opt/rakazo/repository` and `/opt/rakazo/{data,backups,config}`.
