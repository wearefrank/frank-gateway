#!/usr/bin/env bash
set -euo pipefail

suites=(
  auth-zen cert-auth frank-sender fsc generic-oauth jwt-client
  limit-size merge-config oidc-client opa response-extractor
  soap-action-router stdout-logger token-client-common
)

echo "[INFO] Building the shared gateway and Test::Nginx images..."
docker compose -f tests/auth-zen/docker-compose.yaml --profile test build integration-apisix integration-test

for suite in "${suites[@]}"; do
  project="fg-integration-${suite}"
  compose=(
    docker compose -p "$project"
    -f "tests/${suite}/docker-compose.yaml"
    --profile test
  )

  echo "===== ${suite} ====="
  case "$suite" in
    fsc|token-client-common)
      "${compose[@]}" build fixtures
      ;;
    jwt-client)
      "${compose[@]}" build json-idp
      ;;
  esac

  if "${compose[@]}" up --no-build --abort-on-container-exit --exit-code-from integration-test integration-test; then
    status=0
  else
    status=$?
    "${compose[@]}" logs --no-color || true
  fi

  if ! "${compose[@]}" down --volumes --remove-orphans; then
    [ "$status" -ne 0 ] || status=1
  fi
  [ "$status" -eq 0 ] || exit "$status"
done
