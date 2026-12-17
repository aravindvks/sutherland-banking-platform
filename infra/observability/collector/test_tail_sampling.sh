#!/usr/bin/env bash
# Proves the base collector's tail sampling (README.md, "Tail sampling"): with healthy traces at 0%, a healthy,
# a failed and a slow trace go in, and only the failed and the slow one come out. Needs docker, curl, python3.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"; trap 'docker rm -f pbp-tail-test >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
chmod 777 "$work"
# Same configuration, shorter decision wait, and a file exporter in place of Tempo.
sed 's/decision_wait: 10s/decision_wait: 2s/' "$here/otel-collector.yaml" > "$work/base.yaml"
cat > "$work/out.yaml" <<'YAML'
exporters:
  file/out:
    path: /work/out.json
service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [attributes/scrub, transform/redact, tail_sampling, batch]
      exporters: [file/out]
YAML
docker run -d --name pbp-tail-test -p 14318:4318 -v "$work:/work" -e PBP_TRACE_KEEP_PERCENT=0 \
  otel/opentelemetry-collector-contrib:0.111.0 --config=/work/base.yaml --config=/work/out.yaml >/dev/null
for i in $(seq 1 30); do curl -s -o /dev/null http://localhost:14318/v1/traces -d '{}' -H 'Content-Type: application/json' && break; sleep 1; done
now=$(python3 -c 'import time; print(time.time_ns())')
send() { # trace id, span name, duration in ns, status code (1 ok, 2 error)
  python3 - "$@" "$now" <<'PY' | curl -sf -o /dev/null -H 'Content-Type: application/json' --data-binary @- http://localhost:14318/v1/traces
import json, sys
tid, name, dur, code, now = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
span = {"traceId": tid, "spanId": tid[:16], "name": name, "kind": 2,
        "startTimeUnixNano": str(now - dur), "endTimeUnixNano": str(now), "status": {"code": code}}
print(json.dumps({"resourceSpans": [{"resource": {"attributes": [{"key": "service.name", "value": {"stringValue": "payments"}}]},
                                     "scopeSpans": [{"spans": [span]}]}]}))
PY
}
send 11111111111111111111111111111111 healthy-fast 50000000 1
send 22222222222222222222222222222222 failed 50000000 2
send 33333333333333333333333333333333 healthy-slow 3000000000 1
sleep 8
got=$(python3 - "$work/out.json" <<'PY'
import json, sys, os
p = sys.argv[1]
names = [] if not os.path.exists(p) else [s["name"] for line in open(p) for r in json.loads(line)["resourceSpans"]
                                          for ss in r["scopeSpans"] for s in ss["spans"]]
print(" ".join(sorted(names)))
PY
)
echo "kept: ${got:-nothing}"
[ "$got" = "failed healthy-slow" ] || { echo "tail sampling: expected 'failed healthy-slow'"; docker logs pbp-tail-test | tail -20; exit 1; }
