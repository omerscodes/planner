#!/usr/bin/env bash
# Preserve compiler failures; bounded backoff only for recognized dependency/network errors.
# Both the debug and release callers have already resolved the committed Pub lockfile.
set -euo pipefail
if [ "$#" -eq 0 ]; then set -- apk --debug --no-pub; fi
log=$(mktemp)
trap 'rm -f "$log"' EXIT
for attempt in 1 2 3 4; do
  echo "Android build attempt $attempt/4"
  if flutter build "$@" 2>&1 | tee "$log"; then
    exit 0
  fi
  # Require an actual network/HTTP diagnostic, not an arbitrary number in a compiler error.
  if ! grep -Eiq 'status code (429|502|503|504)([^0-9]|$)|HTTP(/[0-9.]+)?[[:space:]]+(429|502|503|504)([^0-9]|$)|Too Many Requests|503 Service Unavailable|502 Bad Gateway|504 Gateway Timeout|Read timed out|Connection reset|Connection timed out' "$log"; then
    echo "Non-transient build failure; not retrying."
    exit 1
  fi
  if [ "$attempt" -eq 4 ]; then
    echo "::error::Dependency/network error persisted through four build attempts. Inspect upstream availability and cache evidence."
    exit 1
  fi
  # The earlier 30/60/90s schedule exhausted its attempts in the same throttle window.
  # Jitter avoids simultaneous CI/release/stress retries against the same repository.
  delay=$((60 * (2 ** (attempt - 1)) + RANDOM % 31))
  echo "Transient dependency/network failure; retry $((attempt+1)) in ${delay}s."
  sleep "$delay"
done
