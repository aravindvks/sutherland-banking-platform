#!/usr/bin/env python3
"""The journey SLO board for Google Cloud Monitoring (SBP-O11y design, step 4: prove the banking layer is portable).

Not written by hand: it converts the Grafana board pbp-journeys (../grafana/dashboards/pbp-journeys.json) tile by
tile, keeping the same PromQL. On GKE, Google Managed Prometheus scrapes the services and runs slo-rules.yml
(deploy/helm/pbp/templates/observability-gmp.yaml), so the queries need no change. Cloud Monitoring dashboards
take PromQL directly (timeSeriesQuery.prometheusQuery).

Run by generate_dashboards.py, so `make dashboards` writes both. Terraform deploys the result
(infra/terraform/gcp, o11y_native_backend). Only standard-library Python.
"""
import json
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
SOURCE = HERE.parent / "grafana" / "dashboards" / "pbp-journeys.json"
OUT = HERE / "gcp-journeys.json"

# Grafana units to Cloud Monitoring units (UCUM). Ratios stay ratios; Cloud Monitoring shows them as numbers.
UNITS = {"percentunit": "1", "s": "s", "m": "min", "reqps": "1/s", "short": "1"}

# The managed rule evaluator does not expose an ALERTS series, so "paging now" counts the fast-burn condition itself.
OVERRIDES = {
    "SLOs paging now": (
        "count((slo:error_ratio:rate1h / on (slo) (1 - slo:objective:ratio) > 14.4)"
        " and on (slo) (slo:error_ratio:rate5m / on (slo) (1 - slo:objective:ratio) > 14.4)) or vector(0)"
    ),
}


def unit(panel):
    return UNITS.get(panel.get("fieldConfig", {}).get("defaults", {}).get("unit", "short"), "1")


def steps(panel):
    return panel.get("fieldConfig", {}).get("defaults", {}).get("thresholds", {}).get("steps", [])


def query(panel, expr):
    return {"prometheusQuery": OVERRIDES.get(panel["title"], expr), "unitOverride": unit(panel)}


def scorecard_thresholds(panel):
    s = steps(panel)
    if s and s[0]["color"] == "red":      # red low (error budget): red below the next step, amber below the one after
        out = [{"value": s[1]["value"], "color": "RED", "direction": "BELOW"}] if len(s) > 1 else []
        if len(s) > 2:
            out.append({"value": s[2]["value"], "color": "YELLOW", "direction": "BELOW"})
        return out
    colours = {"orange": "YELLOW", "red": "RED"}   # rising: amber, then red
    return [{"value": x["value"], "color": colours[x["color"]], "direction": "ABOVE"} for x in s if x["color"] in colours]


def widget(panel):
    title = panel["title"]
    exprs = [t["expr"] for t in panel.get("targets", [])]
    kind = panel["type"]
    if kind == "row":
        return {"title": title, "sectionHeader": {"dividerBelow": True}}
    if kind == "stat":
        return {"title": title, "scorecard": {"timeSeriesQuery": query(panel, exprs[0]),
                                              "thresholds": scorecard_thresholds(panel),
                                              "sparkChartView": {"sparkChartType": "SPARK_LINE"}}}
    if kind == "timeseries":
        stacked = panel["fieldConfig"]["defaults"]["custom"]["stacking"]["mode"] == "normal"
        lines = [{"value": x["value"]} for x in steps(panel) if x["value"] is not None]
        return {"title": title, "xyChart": {
            "dataSets": [{"timeSeriesQuery": query(panel, e), "plotType": "STACKED_AREA" if stacked else "LINE"} for e in exprs],
            "thresholds": lines, "yAxis": {"scale": "LINEAR"}}}
    if kind == "table":
        return {"title": title, "timeSeriesTable": {"dataSets": [{"timeSeriesQuery": query(panel, e)} for e in exprs]}}
    raise ValueError(f"no Cloud Monitoring widget for Grafana panel type {kind!r} ({title})")


def convert(board):
    tiles = []
    for panel in board["panels"]:
        g = panel["gridPos"]   # Grafana: 24 columns; Cloud Monitoring mosaic: 48
        tiles.append({"xPos": g["x"] * 2, "yPos": g["y"] * 2, "width": g["w"] * 2, "height": max(g["h"] * 2, 2),
                      "widget": widget(panel)})
    return {"displayName": board["title"], "mosaicLayout": {"columns": 48, "tiles": tiles},
            "labels": {"sbp-o11y": ""}}


def generate():
    board = json.loads(SOURCE.read_text())
    OUT.write_text(json.dumps(convert(board), indent=2) + "\n")
    print("wrote gcp-journeys", len(board["panels"]), "tiles")


if __name__ == "__main__":
    generate()
