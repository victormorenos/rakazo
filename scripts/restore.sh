#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/ops/lib.sh"
SRC="${1:?usage: restore.sh backups/<stamp>}"
COMPOSE_FILE="${COMPOSE_FILE:-$ROOT/infra/compose/docker-compose.yml}"
ENV_FILE="${COMPOSE_ENV_FILE:-$ROOT/.env}"
COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-rakazo}"
DATA_HOST_DIR="${RAKAZO_DATA_HOST_DIR:-$ROOT/data}"
BASE_DIR="${RAKAZO_BASE_DIR:-$(cd "$ROOT/.." && pwd)}"
if [[ "$BASE_DIR" != /* ]]; then BASE_DIR="$ROOT/$BASE_DIR"; fi
BASE_DIR="$(rakazo_normalize_path "$BASE_DIR")"
ROOT="$(rakazo_normalize_path "$ROOT")"
[[ "$BASE_DIR" != "/" ]] || { echo "RAKAZO_BASE_DIR cannot be /" >&2; exit 2; }
rakazo_assert_within "$BASE_DIR" "$ROOT"
if [[ "$DATA_HOST_DIR" != /* ]]; then DATA_HOST_DIR="$ROOT/$DATA_HOST_DIR"; fi
DATA_HOST_DIR="$(rakazo_normalize_path "$DATA_HOST_DIR")"
rakazo_assert_within "$BASE_DIR" "$DATA_HOST_DIR"
if [[ "$SRC" != /* ]]; then SRC="$ROOT/$SRC"; fi
SRC="$(rakazo_normalize_path "$SRC")"
rakazo_assert_within "$BASE_DIR" "$SRC"
POSTGRES_READY_TIMEOUT="${RAKAZO_POSTGRES_READY_TIMEOUT:-120}"
[[ "$POSTGRES_READY_TIMEOUT" =~ ^[0-9]+$ ]] || {
  echo "Invalid RAKAZO_POSTGRES_READY_TIMEOUT: $POSTGRES_READY_TIMEOUT" >&2
  exit 2
}
env_value() {
  local key="$1"
  [[ -f "$ROOT/.env" ]] || return 0
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$ROOT/.env"
}
PG_USER="${POSTGRES_USER:-$(env_value POSTGRES_USER)}"
PG_USER="${PG_USER:-rakazo}"
PG_DB="${POSTGRES_DB:-$(env_value POSTGRES_DB)}"
PG_DB="${PG_DB:-rakazo}"

if [[ "${RAKAZO_RESTORE_CONFIRM:-}" != "I_UNDERSTAND" ]]; then
  echo "Refusing restore: set RAKAZO_RESTORE_CONFIRM=I_UNDERSTAND after reading ops/DEPLOYMENT.md." >&2
  exit 2
fi
if [[ ! -d "$SRC" || ! -f "$SRC/rakazo.sql" || ! -f "$SRC/homes.tgz" ]]; then
  echo "Restore source must contain rakazo.sql and homes.tgz: $SRC" >&2
  exit 2
fi

mkdir -p "$DATA_HOST_DIR"
has_data_entries() {
  [[ -d "$DATA_HOST_DIR" ]] && find "$DATA_HOST_DIR" -mindepth 1 -maxdepth 1 ! -name postgres -print -quit | grep -q .
}
if has_data_entries && [[ "${RAKAZO_RESTORE_ALLOW_EXISTING:-0}" != "1" ]]; then
  echo "Refusing to replace non-empty DATA_DIR without --allow-existing." >&2
  exit 2
fi
compose=(docker compose --env-file "$ENV_FILE" --project-name "$COMPOSE_PROJECT_NAME" -f "$COMPOSE_FILE")

# Stop only Rakazo services before replacing their database/data. No volumes
# are removed; the bind mounts remain available for rollback or inspection.
"${compose[@]}" stop api worker supervisor web >/dev/null 2>&1 || true
"${compose[@]}" up -d postgres
attempt=0
until "${compose[@]}" exec -T postgres sh -c \
    'test "$(cat /proc/1/comm)" = postgres' >/dev/null 2>&1 \
  && "${compose[@]}" exec -T postgres pg_isready -U "$PG_USER" -d "$PG_DB" >/dev/null 2>&1; do
  if (( attempt >= POSTGRES_READY_TIMEOUT )); then
    echo "PostgreSQL did not become ready within ${POSTGRES_READY_TIMEOUT}s" >&2
    "${compose[@]}" ps >&2 || true
    "${compose[@]}" logs --tail=80 postgres >&2 || true
    exit 1
  fi
  sleep 1
  attempt=$((attempt + 1))
done

"${compose[@]}" exec -T postgres dropdb \
  --if-exists \
  --force \
  -U "$PG_USER" \
  "$PG_DB"
"${compose[@]}" exec -T postgres createdb \
  -U "$PG_USER" \
  -O "$PG_USER" \
  "$PG_DB"

"${compose[@]}" exec -T postgres psql \
  -v ON_ERROR_STOP=1 \
  -U "$PG_USER" \
  -d "$PG_DB" < "$SRC/rakazo.sql"

if has_data_entries; then
  OLD_DATA_DIR="$BASE_DIR/data.before-restore-$(date +%Y%m%d-%H%M%S)-$$"
  rakazo_assert_within "$BASE_DIR" "$OLD_DATA_DIR"
  mv "$DATA_HOST_DIR" "$OLD_DATA_DIR"
  mkdir -p "$DATA_HOST_DIR"
  echo "Existing DATA_DIR moved to $OLD_DATA_DIR" >&2
fi
tar -xzf "$SRC/homes.tgz" -C "$DATA_HOST_DIR"

"${compose[@]}" up -d
echo "Restore complete from $SRC"
