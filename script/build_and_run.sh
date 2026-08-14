#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_URL="${RAKAZO_WEB_URL:-https://steverakazo.professordoiphone.com.br}"
LOG_DIR="${PROJECT_ROOT}/.codex"
LOG_FILE="${LOG_DIR}/rakazo-desktop.log"
PID_FILE="${LOG_DIR}/rakazo-desktop.pid"
ELECTRON_SOURCE_APP="${PROJECT_ROOT}/apps/desktop/node_modules/electron/dist/Electron.app"
STAGE_DIR=""
STAGED_APP_DIR=""
STAGED_ELECTRON_BIN=""

usage() {
  echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
}

stop_existing() {
  if [[ -f "$PID_FILE" ]]; then
    kill "$(cat "$PID_FILE")" >/dev/null 2>&1 || true
    rm -f "$PID_FILE"
  fi
}

build() {
  cd "$PROJECT_ROOT"
  npx --yes pnpm@9.15.0 --filter @rakazo/desktop build
}

stage_local_app() {
  if [[ ! -d "$ELECTRON_SOURCE_APP" ]]; then
    echo "Electron bundle not found at ${ELECTRON_SOURCE_APP}; run pnpm install first" >&2
    exit 1
  fi
  STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}rakazo-desktop.XXXXXX")"
  STAGED_APP_DIR="${STAGE_DIR}/app"
  STAGED_ELECTRON_BIN="${STAGE_DIR}/Electron.app/Contents/MacOS/Electron"
  mkdir -p "$STAGED_APP_DIR"
  # iCloud File Provider metadata can prevent macOS from executing Electron.
  ditto --norsrc "$ELECTRON_SOURCE_APP" "$STAGE_DIR/Electron.app"
  ditto --norsrc "$PROJECT_ROOT/apps/desktop/dist" "$STAGED_APP_DIR/dist"
  ditto --norsrc "$PROJECT_ROOT/apps/desktop/assets" "$STAGED_APP_DIR/assets"
  ditto --norsrc "$PROJECT_ROOT/apps/desktop/package.json" "$STAGED_APP_DIR/package.json"
}

launch() {
  stage_local_app
  mkdir -p "$LOG_DIR"
  : >"$LOG_FILE"
  RAKAZO_WEB_URL="$WEB_URL" /usr/bin/open -n "$STAGE_DIR/Electron.app" \
    --args "$STAGED_APP_DIR" >"$LOG_FILE" 2>&1
  for _ in {1..20}; do
    local app_pid
    app_pid="$(pgrep -f "$STAGED_ELECTRON_BIN $STAGED_APP_DIR" | head -n 1 || true)"
    if [[ -n "$app_pid" ]]; then
      echo "$app_pid" >"$PID_FILE"
      return
    fi
    sleep 0.25
  done
  echo "Rakazo desktop did not start; see ${LOG_FILE}" >&2
  exit 1
}

is_running() {
  [[ -f "$PID_FILE" ]] || return 1
  local app_pid="$(cat "$PID_FILE")"
  kill -0 "$app_pid" >/dev/null 2>&1 || return 1
  ps -p "$app_pid" -o args= | grep -F "$STAGED_APP_DIR" >/dev/null
}

stop_existing
build

case "$MODE" in
  run)
    launch
    echo "Rakazo desktop launched at ${WEB_URL}"
    ;;
  --verify|verify)
    launch
    sleep 3
    if ! is_running; then
      echo "Rakazo desktop did not stay running; see ${LOG_FILE}" >&2
      exit 1
    fi
    echo "Rakazo desktop is running at ${WEB_URL}"
    ;;
  --logs|logs)
    launch
    tail -n 80 -f "$LOG_FILE"
    ;;
  --telemetry|telemetry)
    launch
    /usr/bin/log stream --info --style compact --predicate 'process CONTAINS[c] "Electron"'
    ;;
  --debug|debug)
    stage_local_app
    RAKAZO_WEB_URL="$WEB_URL" /usr/bin/open -n "$STAGE_DIR/Electron.app" \
      --args "$STAGED_APP_DIR"
    ;;
  *)
    usage
    exit 2
    ;;
esac
