#!/usr/bin/env bash
set -euo pipefail

NGINX_BIN=""
if [[ -x /www/server/nginx/sbin/nginx ]]; then
  NGINX_BIN="/www/server/nginx/sbin/nginx"
elif NGINX_BIN="$(command -v nginx 2>/dev/null)"; then
  :
else
  echo "certbot deploy hook: Nginx executable not found" >&2
  exit 1
fi

echo "certbot deploy hook: validating Nginx configuration"
"$NGINX_BIN" -t

echo "certbot deploy hook: reloading Nginx"
"$NGINX_BIN" -s reload
