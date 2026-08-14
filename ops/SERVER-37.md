# Servidor 37 runbook

Servidor 37 is a temporary host. Rakazo owns only `/opt/rakazo` and the
Compose project named `rakazo`; it must not depend on another project’s
container, database, network, volume, hostname, or IP.

The coordinator should capture this read-only inventory immediately before
the first deployment. These commands do not stop or modify services:

```bash
docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker network ls
docker volume ls
ss -ltnp
sudo nginx -t 2>/dev/null || true
sudo nginx -T 2>/dev/null || true
df -h /opt /var/lib/docker
free -h
```

Record any use of host ports `13100`, `5173`, `7091`, and `5433`, and any
existing names beginning with `rakazo`. If a conflict exists, change only the
host-side `API_HOST_PORT`, `WEB_HOST_PORT`, or `POSTGRES_HOST_PORT` in
`/opt/rakazo/repository/.env`; preserve container ports and internal service
URLs. Never remove, restart, rename, or attach to another project’s resources.

`ops/bootstrap.sh` defaults the Server 37 API binding to loopback
`127.0.0.1:13100`; the container remains on port `3100`. This avoids assuming
the common host port is free while leaving the internal Compose URL unchanged.

## Installation boundary

```text
/opt/rakazo/repository  source and ops scripts (branch product)
/opt/rakazo/data         DATA_DIR bind mount (homes below this root)
/opt/rakazo/postgres     PostgreSQL bind mount (outside DATA_DIR)
/opt/rakazo/backups      SQL and homes archives
/opt/rakazo/config       env.backup.example and operator-only config
```

Compose creates the project-specific networks `rakazo_internal` and
`rakazo_backend`. PostgreSQL uses its own bind-mounted data directory and is
bound to loopback only by default; only API and worker join its backend network.
The supervisor has the sole Docker socket mount and is not published; API and
worker reach it at `http://supervisor:7091` inside the internal network. Bot
computer containers are created by the supervisor with Rakazo labels and their
homes under the DATA_DIR mount.

## Permanent public endpoint

The permanent public endpoint is configured in Cloudflare and must remain the
same after migration to OVHcloud. Keep the application URL variables aligned:

```dotenv
BETTER_AUTH_URL=https://steverakazo.professordoiphone.com.br
WEB_ORIGIN=https://steverakazo.professordoiphone.com.br
API_URL=https://steverakazo.professordoiphone.com.br
WEB_BIND_ADDRESS=127.0.0.1
WEB_ALLOWED_HOSTS=steverakazo.professordoiphone.com.br
WEB_HOST_PORT=5173
```

Use `ops/nginx/rakazo.conf.example` as the separate Nginx virtual host after
reviewing the existing configuration. It is already scoped to the permanent
hostname, serves `/www/wwwroot/steverakazo-acme` for Certbot HTTP-01, redirects
HTTP to HTTPS, and proxies HTTPS to the loopback Web binding. The issued
certificate paths are `/etc/letsencrypt/live/steverakazo.professordoiphone.com.br/`;
do not commit certificate/key material. Keep API, PostgreSQL, supervisor, and
bot ports private, and keep Cloudflare's TLS mode aligned with the origin
certificate configuration.

For renewal, install the repository hook and keep Certbot's timer enabled:

```bash
sudo install -m 755 ops/certbot-deploy-hook.sh \
  /etc/letsencrypt/renewal-hooks/deploy/rakazo-nginx-reload
sudo certbot renew --dry-run --no-random-sleep-on-renew \
  --cert-name steverakazo.professordoiphone.com.br
```

The hook runs `nginx -t` and reloads only after validation. During the
OVHcloud migration, recreate the same ACME webroot and certificate path layout
(or reissue the certificate there) after moving the Cloudflare DNS record.

For diagnostics before or during DNS propagation, use an SSH tunnel to the
loopback Web port instead of exposing a temporary public binding. The hostname
and URL variables still remain unchanged.

## Operator safety

Use the dedicated SSH key for this host, then inspect before changing anything:

```bash
ssh -i ~/.ssh/server-37.27.142.237 root@37.27.142.237
```

The normal lifecycle commands are `./ops/deploy.sh`, `./ops/backup.sh`, and
the explicitly confirmed `./ops/restore.sh`. Before a migration/cutover, use
`./ops/bots.sh list` and, after review, `./ops/bots.sh stop --confirm`; these
commands filter the project and Rakazo bot labels and do not touch other
containers. They operate only on Compose project `rakazo` and the
`/opt/rakazo` tree. Do not use system-wide Docker prune commands,
`docker compose down -v`, or a host-level PostgreSQL/MariaDB installation for
Rakazo.
