#!/usr/bin/env bash
set -euo pipefail

docker compose -f tests/auth-zen/docker-compose.yaml --profile test build integration-apisix integration-test

for suite in fsc token-client-common; do
  docker compose -p "fg-integration-${suite}" -f "tests/${suite}/docker-compose.yaml" --profile test build fixtures
done

docker compose -p fg-integration-jwt-client -f tests/jwt-client/docker-compose.yaml --profile test build json-idp
