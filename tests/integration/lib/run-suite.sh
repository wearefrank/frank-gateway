#!/bin/sh
set -eu

suite=$1
shift
echo "===== $suite ====="

while [ "$#" -gt 0 ]; do
  if [ "$#" -lt 2 ]; then
    echo "Expected URL/status pairs for readiness checks" >&2
    exit 2
  fi

  url=$1
  expected=$2
  shift 2
  attempt=0

  until [ "$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$url")" = "$expected" ]; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 90 ]; then
      echo "$url did not return $expected" >&2
      exit 1
    fi
    sleep 2
  done
done

exec prove -rv "/tests/$suite/integration"
