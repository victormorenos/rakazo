#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/lib.sh"
ENV_FILE="$REPO_ROOT/.env"
env_value() {
  local key="$1"
  [[ -f "$ENV_FILE" ]] || return 0
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$ENV_FILE"
}
BASE_DIR="${RAKAZO_BASE_DIR:-$(env_value RAKAZO_BASE_DIR)}"
BASE_DIR="${BASE_DIR:-$(cd "$REPO_ROOT/.." && pwd)}"
SOURCE="${1:-}"
shift || true
CONFIRMED=0
ALLOW_EXISTING=0

cd "$REPO_ROOT"

usage() {
  echo "usage: $0 <backup-directory> --confirm [--allow-existing]" >&2
  echo "  --confirm         acknowledge replacement of the target database/data" >&2
  echo "  --allow-existing  permit restore when target data/database is non-empty" >&2
}

while (($# > 0)); do
  case "$1" in
    --confirm) CONFIRMED=1 ;;
    --allow-existing) ALLOW_EXISTING=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
  shift
done

[[ -n "$SOURCE" ]] || { usage; exit 2; }
[[ "$CONFIRMED" == 1 ]] || {
  echo "restore: refusing without --confirm; read ops/DEPLOYMENT.md first" >&2
  exit 2
}

if [[ "$BASE_DIR" != /* ]]; then BASE_DIR="$REPO_ROOT/$BASE_DIR"; fi
BASE_DIR="$(rakazo_normalize_path "$BASE_DIR")"
REPO_ROOT="$(rakazo_normalize_path "$REPO_ROOT")"
[[ "$BASE_DIR" != "/" ]] || { echo "restore: RAKAZO_BASE_DIR cannot be /" >&2; exit 2; }
rakazo_assert_within "$BASE_DIR" "$REPO_ROOT" || exit 2
DATA_HOST_DIR="${RAKAZO_DATA_HOST_DIR:-$(env_value RAKAZO_DATA_HOST_DIR)}"
DATA_HOST_DIR="${DATA_HOST_DIR:-$BASE_DIR/data}"
if [[ "$DATA_HOST_DIR" != /* ]]; then DATA_HOST_DIR="$REPO_ROOT/$DATA_HOST_DIR"; fi
DATA_HOST_DIR="$(rakazo_normalize_path "$DATA_HOST_DIR")"
POSTGRES_DATA_HOST_DIR="${RAKAZO_POSTGRES_DATA_HOST_DIR:-$(env_value RAKAZO_POSTGRES_DATA_HOST_DIR)}"
POSTGRES_DATA_HOST_DIR="${POSTGRES_DATA_HOST_DIR:-$BASE_DIR/postgres}"
if [[ "$POSTGRES_DATA_HOST_DIR" != /* ]]; then POSTGRES_DATA_HOST_DIR="$REPO_ROOT/$POSTGRES_DATA_HOST_DIR"; fi
POSTGRES_DATA_HOST_DIR="$(rakazo_normalize_path "$POSTGRES_DATA_HOST_DIR")"
rakazo_assert_within "$BASE_DIR" "$DATA_HOST_DIR" || exit 2
rakazo_assert_within "$BASE_DIR" "$POSTGRES_DATA_HOST_DIR" || exit 2
PROJECT_NAME="${COMPOSE_PROJECT_NAME:-$(env_value COMPOSE_PROJECT_NAME)}"
PROJECT_NAME="${PROJECT_NAME:-rakazo}"
[[ "$PROJECT_NAME" == rakazo* ]] || {
  echo "restore: Compose project must be rakazo or rakazo-* for isolation" >&2
  exit 2
}

if [[ ! "$SOURCE" = /* ]]; then SOURCE="$REPO_ROOT/$SOURCE"; fi
SOURCE="$(rakazo_normalize_path "$SOURCE")"
rakazo_assert_within "$BASE_DIR" "$SOURCE" || exit 2
[[ -d "$SOURCE" ]] || { echo "restore: missing source directory $SOURCE" >&2; exit 2; }
[[ -f "$SOURCE/rakazo.sql" && -f "$SOURCE/homes.tgz" ]] || {
  echo "restore: source must contain rakazo.sql and homes.tgz" >&2
  exit 2
}

if [[ "$ALLOW_EXISTING" != 1 ]]; then
  if [[ -d "$DATA_HOST_DIR" ]] && find "$DATA_HOST_DIR" -mindepth 1 -maxdepth 1 ! -name postgres -print -quit | grep -q .; then
    echo "restore: target DATA_DIR is non-empty; rerun with --allow-existing only after review" >&2
    exit 2
  fi
fi

export RAKAZO_BASE_DIR="$BASE_DIR"
export RAKAZO_DATA_HOST_DIR="$DATA_HOST_DIR"
export COMPOSE_PROJECT_NAME="$PROJECT_NAME"
export RAKAZO_RESTORE_CONFIRM=I_UNDERSTAND
export RAKAZO_RESTORE_ALLOW_EXISTING="$ALLOW_EXISTING"

# Bot computers keep their homes mounted independently of the supervisor
# service. Stop only this installation's explicitly labeled bots before
# replacing DATA_DIR; backup does not stop them, so operators should take a
# quiet/consistent backup window when bot writes must be excluded.
"$SCRIPT_DIR/bots.sh" stop --confirm

compose=(docker compose --env-file "$ENV_FILE" --project-name "$PROJECT_NAME" -f "$REPO_ROOT/infra/compose/docker-compose.yml")
"${compose[@]}" config >/dev/null
# A clean destination has no local images yet. Build the pinned project images
# before the lower-level restore script brings every service back up.
"${compose[@]}" build

exec "$REPO_ROOT/scripts/restore.sh" "$SOURCE"
