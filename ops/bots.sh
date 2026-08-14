#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$REPO_ROOT/.env"

env_value() {
  local key="$1"
  [[ -f "$ENV_FILE" ]] || return 0
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$ENV_FILE"
}

command -v docker >/dev/null 2>&1 || {
  echo "bots: docker is required" >&2
  exit 1
}

PROJECT_NAME="${RAKAZO_PROJECT_NAME:-${COMPOSE_PROJECT_NAME:-$(env_value COMPOSE_PROJECT_NAME)}}"
PROJECT_NAME="${PROJECT_NAME:-rakazo}"
[[ "$PROJECT_NAME" == rakazo* ]] || {
  echo "bots: project must be rakazo or rakazo-*" >&2
  exit 2
}

usage() {
  echo "usage: $0 list | stop --confirm" >&2
  echo "  list           list only labeled Rakazo bot containers for this project" >&2
  echo "  stop --confirm stop only those labeled bot containers (reversible)" >&2
}

ACTION="${1:-}"
shift || true
CONFIRMED=0
while (($# > 0)); do
  case "$1" in
    --confirm) CONFIRMED=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
  shift
done

FILTERS=(
  --filter "label=rakazo.project=$PROJECT_NAME"
  --filter "label=rakazo.managed=true"
  --filter "name=^/rakazo-bot-"
)

case "$ACTION" in
  list)
    docker ps -a "${FILTERS[@]}" --format 'table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Labels}}'
    ;;
  stop)
    [[ "$CONFIRMED" == 1 ]] || {
      echo "bots: refusing stop without --confirm" >&2
      exit 2
    }
    ids="$(docker ps -aq "${FILTERS[@]}")"
    if [[ -z "$ids" ]]; then
      echo "No labeled Rakazo bot containers found for project $PROJECT_NAME."
      exit 0
    fi
    while IFS= read -r id; do
      [[ -n "$id" ]] || continue
      docker stop "$id"
    done <<< "$ids"
    ;;
  *)
    usage
    exit 2
    ;;
esac
