#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/lib.sh"
RAW_BASE_DIR="${RAKAZO_BASE_DIR:-$(cd "$REPO_ROOT/.." && pwd)}"
if [[ "$RAW_BASE_DIR" != /* ]]; then RAW_BASE_DIR="$REPO_ROOT/$RAW_BASE_DIR"; fi
mkdir -p "$RAW_BASE_DIR"
BASE_DIR="$(rakazo_normalize_path "$RAW_BASE_DIR")"
ENV_FILE="$REPO_ROOT/.env"
CONFIG_DIR="$BASE_DIR/config"

die() {
  echo "bootstrap: $*" >&2
  exit 1
}

random_hex() {
  local bytes="$1"
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex "$bytes"
    return
  fi
  od -An -N "$bytes" -tx1 /dev/urandom | tr -d ' \n'
}

[[ -f "$REPO_ROOT/.env.example" ]] || die "missing .env.example"
command -v awk >/dev/null 2>&1 || die "awk is required"
REPO_ROOT="$(rakazo_normalize_path "$REPO_ROOT")" || die "cannot normalize repository path"
rakazo_assert_within "$BASE_DIR" "$REPO_ROOT" || die "repository must be under RAKAZO_BASE_DIR"
[[ "$BASE_DIR" != "/" ]] || die "RAKAZO_BASE_DIR cannot be /"

mkdir -p "$BASE_DIR/data/homes" "$BASE_DIR/postgres" "$BASE_DIR/backups" "$CONFIG_DIR"
chmod 755 "$BASE_DIR/data" "$BASE_DIR/data/homes" "$BASE_DIR/postgres" "$BASE_DIR/backups"
install -m 644 "$SCRIPT_DIR/env.backup.example" "$CONFIG_DIR/env.backup.example"

if [[ -e "$ENV_FILE" ]]; then
  [[ -f "$ENV_FILE" ]] || die "$ENV_FILE exists but is not a regular file"
  chmod 600 "$ENV_FILE"
  echo "Keeping existing $ENV_FILE; secrets were not changed."
  echo "Configuration template: $CONFIG_DIR/env.backup.example"
  exit 0
fi

umask 077
AUTH_SECRET="$(random_hex 48)"
ENCRYPTION_KEY="$(random_hex 32)"
POSTGRES_PASSWORD="$(random_hex 32)"
SUPERVISOR_TOKEN="$(random_hex 32)"
TMP_ENV="$(mktemp "${TMPDIR:-/tmp}/rakazo-env.XXXXXX")"
trap 'rm -f "$TMP_ENV"' EXIT

awk \
  -v node_env="production" \
  -v database_url="postgres://rakazo:${POSTGRES_PASSWORD}@postgres:5432/rakazo" \
  -v postgres_password="$POSTGRES_PASSWORD" \
  -v auth_secret="$AUTH_SECRET" \
  -v auth_url="https://rsteverakazo.professordoiphone.com.br" \
  -v api_url="https://rsteverakazo.professordoiphone.com.br" \
  -v web_origin="https://rsteverakazo.professordoiphone.com.br" \
  -v web_allowed_hosts="rsteverakazo.professordoiphone.com.br" \
  -v encryption_key="$ENCRYPTION_KEY" \
  -v supervisor_token="$SUPERVISOR_TOKEN" \
  -v base_dir="$BASE_DIR" \
  '
  BEGIN {
    values["NODE_ENV"] = node_env
    values["DATABASE_URL"] = database_url
    values["POSTGRES_USER"] = "rakazo"
    values["POSTGRES_PASSWORD"] = postgres_password
    values["POSTGRES_DB"] = "rakazo"
    values["POSTGRES_BIND_ADDRESS"] = "127.0.0.1"
    values["POSTGRES_HOST_PORT"] = "5433"
    values["COMPOSE_PROJECT_NAME"] = "rakazo"
    values["BETTER_AUTH_SECRET"] = auth_secret
    values["BETTER_AUTH_URL"] = auth_url
    values["API_URL"] = api_url
    values["WEB_ORIGIN"] = web_origin
    values["API_BIND_ADDRESS"] = "127.0.0.1"
    values["API_HOST_PORT"] = "13100"
    values["API_CONTAINER_PORT"] = "3100"
    values["WEB_BIND_ADDRESS"] = "127.0.0.1"
    values["WEB_HOST_PORT"] = "5173"
    values["WEB_CONTAINER_PORT"] = "5173"
    values["WEB_ALLOWED_HOSTS"] = web_allowed_hosts
    values["ENCRYPTION_KEY"] = encryption_key
    values["DATA_DIR"] = "/data"
    values["RAKAZO_BASE_DIR"] = base_dir
    values["RAKAZO_DATA_HOST_DIR"] = base_dir "/data"
    values["RAKAZO_POSTGRES_DATA_HOST_DIR"] = base_dir "/postgres"
    values["RAKAZO_BACKUP_DIR"] = base_dir "/backups"
    values["SANDBOX_SUPERVISOR_URL"] = "http://supervisor:7091"
    values["SANDBOX_SUPERVISOR_TOKEN"] = supervisor_token
    values["SANDBOX_PROVIDER"] = "docker"
    values["AGENT_RUNTIME"] = "pi"
    values["WAKEUP_DRIVER"] = "graphile"
    values["SIGNUPS_ENABLED"] = "true"
  }
  {
    split($0, parts, "=")
    key = parts[1]
    if (key in values) {
      print key "=" values[key]
      seen[key] = 1
    } else {
      print $0
    }
  }
  END {
    for (key in values) {
      if (!(key in seen)) print key "=" values[key]
    }
  }
' "$REPO_ROOT/.env.example" > "$TMP_ENV"

install -m 600 "$TMP_ENV" "$ENV_FILE"
echo "Created $ENV_FILE with fresh secrets."
echo "Review BETTER_AUTH_URL, WEB_ORIGIN, API_URL and WEB_BIND_ADDRESS before public access."
echo "Configuration template: $CONFIG_DIR/env.backup.example"
