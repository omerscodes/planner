#!/usr/bin/env bash
# Preserve real compiler failures; retry only transient dependency/network errors.
set -euo pipefail
if [ "$#" -eq 0 ]; then set -- apk --debug; fi
log=$(mktemp)
trap 'rm -f "$log"' EXIT
for attempt in 1 2 3 4; do
  if flutter build "$@" 2>&1 | tee "$log"; then
    exit 0
  fi
  if ! grep -Eiq '429|Too Many Requests|503 Service Unavailable|502 Bad Gateway|504 Gateway Timeout|Read timed out|Connection reset|Connection timed out' "$log"; then
    echo "Non-transient build failure; not retrying."
    exit 1
  fi
  if [ "$attempt" -eq 4 ]; then exit 1; fi
  delay=$((attempt * 30))
  echo "Transient dependency/network failure; retry $((attempt+1)) in ${delay}s."
  sleep "$delay"
done
