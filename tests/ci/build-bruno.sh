#!/usr/bin/env bash
set -euo pipefail

docker build -t frank-gateway-bruno-ci:local "${GITHUB_WORKSPACE}"
docker compose -f tests/jwt-client/docker-compose.yaml --profile bruno build json-idp
