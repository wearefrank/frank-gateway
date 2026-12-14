#!/usr/bin/env bash
set -euo pipefail
logs="$(docker compose logs --no-color apisix)"
if echo "$logs" | grep -E '\[(error|alert|emerg|crit)\]'; then
  echo "[ERROR] APISIX reported errors during startup."
  exit 1
fi
echo "[INFO] No APISIX error log entries found."
