#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/lib.sh"
COMPOSE_FILE="$REPO_ROOT/infra/compose/docker-compose.yml"
ENV_FILE="$REPO_ROOT/.env"
DEPLOY_BRANCH="${DEPLOY_BRANCH:-product}"

die() {
  echo "deploy: $*" >&2
  exit 1
}

command -v git >/dev/null 2>&1 || die "git is required"
command -v docker >/dev/null 2>&1 || die "docker is required"
docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is required"

cd "$REPO_ROOT"
[[ "$(git branch --show-current)" == "$DEPLOY_BRANCH" ]] || die "checkout must be $DEPLOY_BRANCH"
if ! git diff --quiet || ! git diff --cached --quiet; then
  die "working tree has tracked changes; commit or stash them before deploy"
fi
if [[ -n "$(git status --porcelain --untracked-files=all)" ]]; then
  die "working tree has untracked non-ignored files; review them before deploy"
fi

if [[ "${RAKAZO_SKIP_GIT_UPDATE:-0}" != "1" ]]; then
  git fetch origin "$DEPLOY_BRANCH"
  git pull --ff-only origin "$DEPLOY_BRANCH"
fi

if [[ -n "$(git status --porcelain --untracked-files=all)" ]]; then
  die "working tree gained untracked files during update"
fi

if [[ ! -f "$ENV_FILE" ]]; then
  "$SCRIPT_DIR/bootstrap.sh"
fi
[[ -f "$ENV_FILE" ]] || die "missing $ENV_FILE"
chmod 600 "$ENV_FILE"

env_value() {
  local key="$1"
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$ENV_FILE"
}

require_secret() {
  local key="$1"
  local value
  value="$(env_value "$key")"
  [[ -n "$value" ]] || die "$key is empty in .env"
  [[ "$value" != replace-* ]] || die "$key still has a template placeholder"
  [[ "${#value}" -ge 32 ]] || die "$key must contain at least 32 characters"
}

require_secret BETTER_AUTH_SECRET
require_secret ENCRYPTION_KEY
require_secret POSTGRES_PASSWORD
[[ "$(env_value SANDBOX_PROVIDER)" == "docker" ]] || die "SANDBOX_PROVIDER must be docker"
[[ "$(env_value AGENT_RUNTIME)" == "pi" ]] || die "AGENT_RUNTIME must be pi"

PROJECT_NAME="${COMPOSE_PROJECT_NAME:-$(env_value COMPOSE_PROJECT_NAME)}"
PROJECT_NAME="${PROJECT_NAME:-rakazo}"
[[ "$PROJECT_NAME" == rakazo* ]] || die "Compose project must be named rakazo or rakazo-*"
export COMPOSE_PROJECT_NAME="$PROJECT_NAME"

BASE_DIR="${RAKAZO_BASE_DIR:-$(env_value RAKAZO_BASE_DIR)}"
BASE_DIR="${BASE_DIR:-$(cd "$REPO_ROOT/.." && pwd)}"
if [[ "$BASE_DIR" != /* ]]; then BASE_DIR="$REPO_ROOT/$BASE_DIR"; fi
BASE_DIR="$(rakazo_normalize_path "$BASE_DIR")"
REPO_ROOT="$(rakazo_normalize_path "$REPO_ROOT")"
[[ "$BASE_DIR" != "/" ]] || die "RAKAZO_BASE_DIR cannot be /"
rakazo_assert_within "$BASE_DIR" "$REPO_ROOT" || die "repository must be under RAKAZO_BASE_DIR"
DATA_HOST_DIR="${RAKAZO_DATA_HOST_DIR:-$(env_value RAKAZO_DATA_HOST_DIR)}"
DATA_HOST_DIR="${DATA_HOST_DIR:-$BASE_DIR/data}"
if [[ "$DATA_HOST_DIR" != /* ]]; then DATA_HOST_DIR="$REPO_ROOT/$DATA_HOST_DIR"; fi
DATA_HOST_DIR="$(rakazo_normalize_path "$DATA_HOST_DIR")"
POSTGRES_DATA_HOST_DIR="${RAKAZO_POSTGRES_DATA_HOST_DIR:-$(env_value RAKAZO_POSTGRES_DATA_HOST_DIR)}"
POSTGRES_DATA_HOST_DIR="${POSTGRES_DATA_HOST_DIR:-$BASE_DIR/postgres}"
if [[ "$POSTGRES_DATA_HOST_DIR" != /* ]]; then POSTGRES_DATA_HOST_DIR="$REPO_ROOT/$POSTGRES_DATA_HOST_DIR"; fi
POSTGRES_DATA_HOST_DIR="$(rakazo_normalize_path "$POSTGRES_DATA_HOST_DIR")"
BACKUP_DIR="${RAKAZO_BACKUP_DIR:-$(env_value RAKAZO_BACKUP_DIR)}"
BACKUP_DIR="${BACKUP_DIR:-$BASE_DIR/backups}"
if [[ "$BACKUP_DIR" != /* ]]; then BACKUP_DIR="$REPO_ROOT/$BACKUP_DIR"; fi
BACKUP_DIR="$(rakazo_normalize_path "$BACKUP_DIR")"
rakazo_assert_within "$BASE_DIR" "$DATA_HOST_DIR" || die "DATA_DIR path must be under RAKAZO_BASE_DIR"
rakazo_assert_within "$BASE_DIR" "$POSTGRES_DATA_HOST_DIR" || die "PostgreSQL path must be under RAKAZO_BASE_DIR"
rakazo_assert_within "$BASE_DIR" "$BACKUP_DIR" || die "backup path must be under RAKAZO_BASE_DIR"

mkdir -p "$DATA_HOST_DIR/homes" "$POSTGRES_DATA_HOST_DIR" "$BACKUP_DIR" "$BASE_DIR/config"
install -m 644 "$SCRIPT_DIR/env.backup.example" "$BASE_DIR/config/env.backup.example"

compose=(docker compose --env-file "$ENV_FILE" --project-name "$PROJECT_NAME" -f "$COMPOSE_FILE")
"${compose[@]}" config >/dev/null
"${compose[@]}" build
"${compose[@]}" up -d postgres computer

wait_healthy() {
  local service="$1"
  local attempts=0
  local id=""
  local state=""
  while (( attempts < 90 )); do
    id="$("${compose[@]}" ps -q "$service" 2>/dev/null || true)"
    if [[ -n "$id" ]]; then
      state="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$id" 2>/dev/null || true)"
      if [[ "$state" == "healthy" ]]; then return 0; fi
      if [[ "$state" == "dead" || "$state" == "exited" ]]; then break; fi
    fi
    sleep 2
    attempts=$((attempts + 1))
  done
  echo "Healthcheck failed for $service (state: ${state:-unknown})" >&2
  "${compose[@]}" ps >&2 || true
  return 1
}

wait_completed() {
  local service="$1"
  local attempts=0
  local id=""
  local status=""
  local exit_code=""
  while (( attempts < 90 )); do
    id="$("${compose[@]}" ps -aq "$service" 2>/dev/null || true)"
    if [[ -n "$id" ]]; then
      status="$(docker inspect --format '{{.State.Status}}' "$id" 2>/dev/null || true)"
      exit_code="$(docker inspect --format '{{.State.ExitCode}}' "$id" 2>/dev/null || true)"
      if [[ "$status" == "exited" ]]; then
        [[ "$exit_code" == "0" ]] || die "$service exited with code $exit_code"
        return 0
      fi
    fi
    sleep 1
    attempts=$((attempts + 1))
  done
  die "timed out waiting for $service to finish"
}

wait_healthy postgres
wait_completed computer
"${compose[@]}" up -d supervisor
wait_healthy supervisor

# Run migrations explicitly against the isolated Compose project. The API
# command also runs migrate deploy on startup as a safe idempotent guard.
"${compose[@]}" run --rm --no-deps api bash -lc \
  'pnpm --filter @rakazo/db generate && pnpm --filter @rakazo/db exec prisma migrate deploy'
"${compose[@]}" up -d api worker web

wait_healthy api
wait_healthy worker
wait_healthy web

if command -v curl >/dev/null 2>&1; then
  API_BIND="$(env_value API_BIND_ADDRESS)"; API_BIND="${API_BIND:-127.0.0.1}"
  API_PORT="$(env_value API_HOST_PORT)"; API_PORT="${API_PORT:-3100}"
  WEB_BIND="$(env_value WEB_BIND_ADDRESS)"; WEB_BIND="${WEB_BIND:-127.0.0.1}"
  WEB_PORT="$(env_value WEB_HOST_PORT)"; WEB_PORT="${WEB_PORT:-5173}"
  curl --fail --silent --show-error "http://${API_BIND}:${API_PORT}/health" >/dev/null
  curl --fail --silent --show-error "http://${WEB_BIND}:${WEB_PORT}/" >/dev/null
fi

"${compose[@]}" ps
echo "Rakazo deploy completed on branch $DEPLOY_BRANCH (Compose project $PROJECT_NAME)."
