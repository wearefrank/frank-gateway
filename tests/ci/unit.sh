#!/usr/bin/env bash
set -euo pipefail

suites=(
  auth-zen cert-auth frank-sender fsc generic-oauth jwt-client
  limit-size merge-config oidc-client opa response-extractor
  soap-action-router stdout-logger token-client-common
)

for suite in "${suites[@]}"; do
  compose=(
    docker compose -p "fg-unit-${suite}"
    -f "tests/${suite}/docker-compose.yaml"
    --profile test
  )

  echo "===== ${suite} ====="
  if "${compose[@]}" run --build --rm --no-deps lua-unit-test; then
    status=0
  else
    status=$?
  fi

  if ! "${compose[@]}" down --remove-orphans; then
    [ "$status" -ne 0 ] || status=1
  fi
  [ "$status" -eq 0 ] || exit "$status"
done
