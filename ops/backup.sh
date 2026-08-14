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

cd "$REPO_ROOT"

if [[ "$BASE_DIR" != /* ]]; then BASE_DIR="$REPO_ROOT/$BASE_DIR"; fi
BASE_DIR="$(rakazo_normalize_path "$BASE_DIR")"
REPO_ROOT="$(rakazo_normalize_path "$REPO_ROOT")"
[[ "$BASE_DIR" != "/" ]] || { echo "backup: RAKAZO_BASE_DIR cannot be /" >&2; exit 2; }
rakazo_assert_within "$BASE_DIR" "$REPO_ROOT" || exit 2
export RAKAZO_BASE_DIR="$BASE_DIR"
DATA_HOST_DIR="${RAKAZO_DATA_HOST_DIR:-$(env_value RAKAZO_DATA_HOST_DIR)}"
DATA_HOST_DIR="${DATA_HOST_DIR:-$BASE_DIR/data}"
BACKUP_DIR="${RAKAZO_BACKUP_DIR:-$(env_value RAKAZO_BACKUP_DIR)}"
BACKUP_DIR="${BACKUP_DIR:-$BASE_DIR/backups}"
if [[ "$DATA_HOST_DIR" != /* ]]; then DATA_HOST_DIR="$REPO_ROOT/$DATA_HOST_DIR"; fi
if [[ "$BACKUP_DIR" != /* ]]; then BACKUP_DIR="$REPO_ROOT/$BACKUP_DIR"; fi
DATA_HOST_DIR="$(rakazo_normalize_path "$DATA_HOST_DIR")"
BACKUP_DIR="$(rakazo_normalize_path "$BACKUP_DIR")"
rakazo_assert_within "$BASE_DIR" "$DATA_HOST_DIR" || exit 2
rakazo_assert_within "$BASE_DIR" "$BACKUP_DIR" || exit 2
export RAKAZO_DATA_HOST_DIR="$DATA_HOST_DIR"
export RAKAZO_BACKUP_DIR="$BACKUP_DIR"
PROJECT_NAME="${COMPOSE_PROJECT_NAME:-$(env_value COMPOSE_PROJECT_NAME)}"
export COMPOSE_PROJECT_NAME="${PROJECT_NAME:-rakazo}"

exec "$REPO_ROOT/scripts/backup.sh" "$@"
