#!/usr/bin/env python3
"""Prints one Tempo trace (JSON from /api/traces/<id> on stdin) as a timeline: when each step started, how long it
took and which service ran it, indented under its parent. Used by scripts/demo-trace-payment.sh."""
import json
import sys


def main():
    spans = {}
    for rs in json.load(sys.stdin).get("batches", []):
        attrs = {a["key"]: a["value"].get("stringValue") for a in rs.get("resource", {}).get("attributes", [])}
        for ss in rs.get("scopeSpans", rs.get("instrumentationLibrarySpans", [])):
            for s in ss.get("spans", []):
                spans[s["spanId"]] = {
                    "svc": attrs.get("service.name", "?"), "name": s["name"], "parent": s.get("parentSpanId", ""),
                    "start": int(s["startTimeUnixNano"]), "end": int(s["endTimeUnixNano"]),
                    "error": s.get("status", {}).get("code") in (2, "STATUS_CODE_ERROR")}
    if not spans:
        sys.exit("the trace has no spans")
    t0 = min(s["start"] for s in spans.values())
    t1 = max(s["end"] for s in spans.values())

    def depth(s, hops=0):
        parent = spans.get(s["parent"])
        return 0 if parent is None or hops > 50 else 1 + depth(parent, hops + 1)

    print(f"  {'at (ms)':>8} {'took (ms)':>9}  service: step")
    for s in sorted(spans.values(), key=lambda s: s["start"]):
        mark = "  << error" if s["error"] else ""
        print(f"  {(s['start'] - t0) / 1e6:8.1f} {(s['end'] - s['start']) / 1e6:9.1f}  {'  ' * depth(s)}{s['svc']}: {s['name']}{mark}")
    services = sorted({s["svc"] for s in spans.values()})
    print(f"\n  {len(spans)} spans across {len(services)} services ({', '.join(services)}), {(t1 - t0) / 1e6:.0f} ms end to end.")


if __name__ == "__main__":
    main()
