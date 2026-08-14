#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/ops/lib.sh"
STAMP="${1:-$(date +%Y%m%d-%H%M%S)}"
COMPOSE_FILE="${COMPOSE_FILE:-$ROOT/infra/compose/docker-compose.yml}"
ENV_FILE="${COMPOSE_ENV_FILE:-$ROOT/.env}"
COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-rakazo}"
BACKUP_ROOT="${RAKAZO_BACKUP_DIR:-$ROOT/backups}"
DATA_HOST_DIR="${RAKAZO_DATA_HOST_DIR:-$ROOT/data}"
BASE_DIR="${RAKAZO_BASE_DIR:-$(cd "$ROOT/.." && pwd)}"
if [[ "$BASE_DIR" != /* ]]; then BASE_DIR="$ROOT/$BASE_DIR"; fi
BASE_DIR="$(rakazo_normalize_path "$BASE_DIR")"
ROOT="$(rakazo_normalize_path "$ROOT")"
[[ "$BASE_DIR" != "/" ]] || { echo "RAKAZO_BASE_DIR cannot be /" >&2; exit 2; }
rakazo_assert_within "$BASE_DIR" "$ROOT"
if [[ "$DATA_HOST_DIR" != /* ]]; then DATA_HOST_DIR="$ROOT/$DATA_HOST_DIR"; fi
if [[ "$BACKUP_ROOT" != /* ]]; then BACKUP_ROOT="$ROOT/$BACKUP_ROOT"; fi
DATA_HOST_DIR="$(rakazo_normalize_path "$DATA_HOST_DIR")"
BACKUP_ROOT="$(rakazo_normalize_path "$BACKUP_ROOT")"
rakazo_assert_within "$BASE_DIR" "$DATA_HOST_DIR"
rakazo_assert_within "$BASE_DIR" "$BACKUP_ROOT"
env_value() {
  local key="$1"
  [[ -f "$ROOT/.env" ]] || return 0
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$ROOT/.env"
}
PG_USER="${POSTGRES_USER:-$(env_value POSTGRES_USER)}"
PG_USER="${PG_USER:-rakazo}"
PG_DB="${POSTGRES_DB:-$(env_value POSTGRES_DB)}"
PG_DB="${PG_DB:-rakazo}"

if [[ ! "$STAMP" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]]; then
  echo "Invalid backup stamp: $STAMP" >&2
  exit 2
fi
if [[ ! -d "$DATA_HOST_DIR" ]]; then
  echo "DATA_DIR host path does not exist: $DATA_HOST_DIR" >&2
  exit 1
fi

OUT="$BACKUP_ROOT/$STAMP"
mkdir -p "$OUT"

compose=(docker compose --env-file "$ENV_FILE" --project-name "$COMPOSE_PROJECT_NAME" -f "$COMPOSE_FILE")
"${compose[@]}" exec -T postgres pg_dump \
  --no-owner \
  --no-privileges \
  -U "$PG_USER" \
  "$PG_DB" > "$OUT/rakazo.sql"

# The historical filename is homes.tgz, but DATA_DIR also holds artifacts and
# push-token files. PostgreSQL lives in the sibling /opt/rakazo/postgres bind
# mount and is intentionally excluded from this filesystem archive.
tar -czf "$OUT/homes.tgz" --exclude=./postgres -C "$DATA_HOST_DIR" .

if [[ ! -s "$OUT/rakazo.sql" || ! -s "$OUT/homes.tgz" ]]; then
  echo "Backup was incomplete: expected rakazo.sql and homes.tgz" >&2
  exit 1
fi

chmod 600 "$OUT/rakazo.sql" "$OUT/homes.tgz"
echo "Backup written to $OUT"
