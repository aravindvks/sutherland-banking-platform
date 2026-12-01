#!/usr/bin/env bash
# Scans the running stack's logs for data that must never be logged (LLD security rules; README "Card data").
#  - Card numbers: any 15- or 16-digit number starting 2-6 that passes the Luhn check, in any service's log,
#    the vendor simulator included. Cards are tokens and last 4 only.
#  - Identity numbers: each value given as an argument (e.g. the SSN used in the market test), in the bank's own
#    services. The vendor simulator stands in for Atfinity, which does receive the number, so it is not scanned
#    for identity values.
# Usage: scripts/check-logs.sh [identity value ...]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
COMPOSE=(docker compose -f "$HERE/../infra/compose/docker-compose.yml" --profile apps)
OURS="mapping-service essence-adapter thredd-adapter atfinity-adapter credit-adapter bff orchestrator ehi-responder recon-service"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

"${COMPOSE[@]}" logs --no-color $OURS > "$TMP/ours.log" 2>&1
"${COMPOSE[@]}" logs --no-color vendor-simulator > "$TMP/sim.log" 2>&1
lines=$(cat "$TMP/ours.log" "$TMP/sim.log" | wc -l | tr -d ' ')
[ "$lines" -gt 100 ] || { echo "FAIL only $lines log lines: is the stack running?"; exit 1; }

# Luhn-valid 15/16-digit numbers starting 2-6, not part of a longer run of digits or letters.
pans=$(cat "$TMP/ours.log" "$TMP/sim.log" | grep -oE '(^|[^0-9A-Za-z])[2-6][0-9]{14,15}([^0-9A-Za-z]|$)' | grep -oE '[0-9]{15,16}' \
  | awk '{ s = 0; n = length($0); for (i = n; i >= 1; i--) { d = substr($0, i, 1) + 0; if ((n - i) % 2 == 1) { d *= 2; if (d > 9) d -= 9 } s += d }
           if (s % 10 == 0) print substr($0, 1, 6) "…" substr($0, n - 3) }' | sort -u || true)
if [ -n "$pans" ]; then
  echo "FAIL card-number-like values in the logs (shown masked): $(echo "$pans" | tr '\n' ' ')"
  exit 1
fi

for secret in "$@"; do
  # Exactly as typed: test account numbers can contain the same digits, so separators are not stripped.
  if grep -qF -- "$secret" "$TMP/ours.log"; then
    where=$(grep -F -- "$secret" "$TMP/ours.log" | cut -d'|' -f1 | tr -d ' ' | sort -u | tr '\n' ' ' || true)
    echo "FAIL an identity number used in the test appears in the logs of: ${where:-the bank services}"
    exit 1
  fi
done
echo "PASS $lines log lines: no card numbers$([ $# -gt 0 ] && echo ", and the test's identity number is not in the bank's services' logs")"
