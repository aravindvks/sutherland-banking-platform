#!/usr/bin/env bash
# Banking Experience Centre demo (SBP-O11y design, step 6): trace one payment end to end.
# Makes one £25 same-bank payment, finds its single trace in Tempo, prints the journey as a timeline (every
# service, Kafka hop, Temporal activity and partner call with its timing) and the links to open it in Grafana.
# Needs the stack with observability (make up), plus curl and python3. Talk track: docs/demo/trace-one-payment.md.
#   scripts/demo-trace-payment.sh          GRAFANA=http://grafana.example scripts/demo-trace-payment.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
GRAFANA=${GRAFANA:-http://localhost:3001}
N=0; DOMAIN=demo
. "$HERE/smoke/lib.sh"          # addresses, the wait for services, sign-in, fx_payment
curl -sf "$TEMPO/ready" >/dev/null || { echo "Tempo is not reachable at $TEMPO: start the stack with observability (make up)"; exit 1; }

fx_payment                      # sets CORR, the payment's correlation ID

step "Find the payment's trace: one trace from the web front door to the core banking partner"
trace=""
for _ in $(seq 1 30); do
  for t in $(curl -s -G "$TEMPO/api/search" --data-urlencode "q={ span.pbp.correlation_id = \"$CORR\" }" \
               --data-urlencode "start=$(( $(date +%s) - 3600 ))" --data-urlencode "end=$(( $(date +%s) + 60 ))" \
             | { grep -o '"traceID":"[0-9a-f]*"' || true; } | sed 's/.*:"\(.*\)"/\1/'); do
    body=$(curl -s "$TEMPO/api/traces/$t")
    echo "$body" | grep -q '"stringValue":"essence-adapter"' && { trace=$t; break 2; }
  done
  sleep 2
done
[ -n "$trace" ] || fail "No complete trace for $CORR yet (Tempo can take a few seconds): run again"
pass "Trace $trace"

step "The journey, span by span"
curl -s "$TEMPO/api/traces/$trace" | python3 -I "$HERE/demo/trace_timeline.py"

step "Open it in Grafana"
panes=$(python3 -I -c 'import json,sys,urllib.parse; print(urllib.parse.quote(json.dumps({"a":{"datasource":"tempo","queries":[{"refId":"A","datasource":{"type":"tempo","uid":"tempo"},"queryType":"traceql","query":sys.argv[1]}],"range":{"from":"now-1h","to":"now"}}}, separators=(",",":"))))' "$trace")
echo "  The trace, as a waterfall:     $GRAFANA/explore?schemaVersion=1&panes=$panes"
echo "  The payment's logs and metrics: $GRAFANA/d/pbp-overview?var-cid=$CORR"
echo "  The journey against its SLO:    $GRAFANA/d/pbp-journeys"
