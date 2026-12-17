#!/usr/bin/env python3
"""Journey SLOs as code (SBP-O11y design, The banking layer). Generates ../prometheus/slo-rules.yml.

Edit the SLOS list below, not the YAML: python3 infra/observability/slo/generate_slo_rules.py

For each SLO it writes:
  - recording rules slo:error_ratio:rate<window> for 5m, 30m, 1h, 2h, 6h, 1d, 3d and 30d;
  - slo:objective:ratio and slo:error_budget_remaining:ratio (over the 30-day window), which the
    journey SLO dashboard reads;
  - two multi-window, multi-burn-rate alerts: SloBurnFast (page) and SloBurnSlow (ticket);
  - for each important business service (IBS below): ibs:disrupted, ibs:disrupted_minutes:24h and
    ibs:impact_tolerance:minutes, and two alerts: IbsHalfTolerance and IbsToleranceBreached (both page).

Every series carries slo and journey (the correlation-ID journey type: ONB, PAY, CRD, TXN, CUS, REC).
Objectives are the recommended starting targets (17 Dec 2026). Every one marked DECISION is pending the pilot
baseline: measure four weeks, then the bank agrees each target just below what the system delivers. Only standard-library Python, like generate_dashboards.py.
"""
import pathlib

OUT = pathlib.Path(__file__).resolve().parent.parent / "prometheus" / "slo-rules.yml"
WINDOWS = ["5m", "30m", "1h", "2h", "6h", "1d", "3d", "30d"]
BUDGET_WINDOW = "30d"

# error and total are PromQL with {w} for the window. The SLI is 1 - error / total.
SLOS = [
    {
        "id": "fps-completion",
        "journey": "PAY",
        "name": "Faster Payments complete within 15 s",
        "objective": 0.995,  # DECISION, pending pilot baseline: 0.999 once four weeks show the platform holds it
        "total": 'sum(rate(pbp_payment_completion_seconds_count{{type="FPS"}}[{w}]))',
        "error": 'sum(rate(pbp_payment_completion_seconds_count{{type="FPS"}}[{w}]))'
                 ' - sum(rate(pbp_payment_completion_seconds_bucket{{type="FPS",le="15.0"}}[{w}]))',
        "dashboard": "pbp-payments",
    },
    {
        "id": "payments-processing",
        "journey": "PAY",
        "name": "Outbound payments processed without a technical failure",
        "objective": 0.999,  # DECISION, pending pilot baseline: business rejections are excluded, so 1 in 1,000
        # FAILED is a technical failure; REJECTED is a business decision (compliance, limits) and is not counted.
        "total": 'sum(rate(pbp_payment_transitions_total{{status="INITIATED"}}[{w}]))',
        "error": 'sum(rate(pbp_payment_transitions_total{{status="FAILED"}}[{w}]))',
        "dashboard": "pbp-payments",
    },
    {
        "id": "card-auth-latency",
        "journey": "TXN",
        "name": "Card authorisations answered within 1 s",
        # DECISION, pending pilot baseline. Half the card processor's limit (about 2 s; EhiOverTimeBudget still
        # alerts at 2 s), leaving room for the network. p99 under 500 ms is tracked on the dashboard, not an SLO.
        "objective": 0.999,
        "total": 'sum(rate(pbp_ehi_decision_seconds_count{{type!~"PRESENTMENT|REVERSAL"}}[{w}]))',
        "error": 'sum(rate(pbp_ehi_decision_seconds_count{{type!~"PRESENTMENT|REVERSAL"}}[{w}]))'
                 ' - sum(rate(pbp_ehi_decision_seconds_bucket{{type!~"PRESENTMENT|REVERSAL",le="1.0"}}[{w}]))',
        "dashboard": "pbp-cards",
    },
    {
        "id": "card-auth-availability",
        "journey": "TXN",
        "name": "Card authorisations not declined for a technical fault",
        "objective": 0.9995,  # DECISION, pending pilot baseline: 0.9999 later
        "total": 'sum(rate(pbp_ehi_decision_seconds_count{{type!~"PRESENTMENT|REVERSAL"}}[{w}]))',
        "error": 'sum(rate(pbp_ehi_decision_seconds_count{{type!~"PRESENTMENT|REVERSAL",reason="CORE_UNAVAILABLE"}}[{w}]))',
        "dashboard": "pbp-cards",
    },
    {
        "id": "onboarding-decided",
        "journey": "ONB",
        "name": "Onboarding reaches a decision without a technical failure",
        "objective": 0.99,  # DECISION, pending pilot baseline
        "total": 'sum(rate(pbp_events_published_total{{type="onboarding.start"}}[{w}]))',
        "error": 'sum(rate(pbp_events_published_total{{type="onboarding.failed"}}[{w}]))',
        "dashboard": "pbp-onboarding",
    },
    {
        "id": "onboarding-decided-in-time",
        "journey": "ONB",
        "name": "Onboarding decided within 10 minutes (manual referrals excluded)",
        "objective": 0.95,  # DECISION, pending pilot baseline
        # pbp_onboarding_decision_seconds: sign-up to decision, recorded by the onboarding saga; referred="true"
        # waited for a person and is left out.
        "total": 'sum(rate(pbp_onboarding_decision_seconds_count{{referred="false"}}[{w}]))',
        "error": 'sum(rate(pbp_onboarding_decision_seconds_count{{referred="false"}}[{w}]))'
                 ' - sum(rate(pbp_onboarding_decision_seconds_bucket{{referred="false",le="600.0"}}[{w}]))',
        "dashboard": "pbp-onboarding",
    },
]

# Operational resilience (SBP-O11y design, The banking layer): the bank's important business services, each made
# of journey SLOs, with the impact tolerance the bank has set for it (UK operational-resilience rules; DORA in the
# EU; the market pack says which). A service is disrupted in any 5-minute window where more than disrupted_above
# of the requests of one of its SLOs fail that SLO. Every value here is a DECISION for the bank's board: these are
# the recommended starting tolerances (17 Dec 2026), pending the pilot baseline. Recover well within them.
IBS = [
    {"id": "make-a-payment", "name": "Make a payment", "slos": ["fps-completion", "payments-processing"],
     "tolerance_minutes": 240, "disrupted_above": 0.05},    # DECISION: 4 h; aim to recover within 1 h
    {"id": "pay-by-card", "name": "Pay by card", "slos": ["card-auth-latency", "card-auth-availability"],
     "tolerance_minutes": 120, "disrupted_above": 0.05},    # DECISION: 2 h (card network stand-in softens it); recover within 30 min
    {"id": "open-an-account", "name": "Open an account", "slos": ["onboarding-decided", "onboarding-decided-in-time"],
     "tolerance_minutes": 1440, "disrupted_above": 0.05},   # DECISION: 24 h
]

# Multi-window, multi-burn-rate alerts (Google SRE workbook): (long window, short window, burn rate).
FAST = [("1h", "5m", 14.4), ("6h", "30m", 6)]
SLOW = [("1d", "2h", 3), ("3d", "6h", 1)]


def q(s):
    """A YAML double-quoted scalar."""
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def labels(slo):
    return f'slo="{slo["id"]}", journey="{slo["journey"]}"'


def burn(slo, pairs):
    budget = round(1 - slo["objective"], 6)
    sel = f'{{slo="{slo["id"]}"}}'
    parts = [f"(slo:error_ratio:rate{lw}{sel} > {rate} * {budget} and slo:error_ratio:rate{sw}{sel} > {rate} * {budget})"
             for lw, sw, rate in pairs]
    return "\n              or ".join(parts)


def generate():
    ids = [s["id"] for s in SLOS]
    assert len(ids) == len(set(ids)), "SLO ids must be unique"
    out = ["# Generated by infra/observability/slo/generate_slo_rules.py: edit that file, not this one.",
           "# Journey SLOs (SBP-O11y design): error ratios, error budget left and burn-rate alerts.",
           "groups:"]
    for slo in SLOS:
        assert 0 < slo["objective"] < 1, slo["id"]
        lab = {"slo": slo["id"], "journey": slo["journey"]}
        out += [f"  - name: slo-{slo['id']}", "    rules:"]
        for w in WINDOWS:
            expr = f'({slo["error"].format(w=w)})\n            / ({slo["total"].format(w=w)})'
            out += [f"      - record: slo:error_ratio:rate{w}",
                    f"        expr: |\n          {expr}",
                    f"        labels: {{ slo: {lab['slo']}, journey: {lab['journey']} }}"]
        out += ["      - record: slo:objective:ratio",
                f"        expr: vector({slo['objective']})",
                f"        labels: {{ slo: {lab['slo']}, journey: {lab['journey']} }}",
                "      - record: slo:error_budget_remaining:ratio",
                f'        expr: 1 - slo:error_ratio:rate{BUDGET_WINDOW}{{slo="{slo["id"]}"}} / {round(1 - slo["objective"], 6)}',
                f"        labels: {{ slo: {lab['slo']}, journey: {lab['journey']} }}"]
        for alert, pairs, sev, words in (("SloBurnFast", FAST, "page", "fast enough to spend the 30-day error budget within days"),
                                         ("SloBurnSlow", SLOW, "ticket", "faster than the 30-day error budget allows")):
            out += [f"      - alert: {alert}",
                    f"        expr: |\n          {burn(slo, pairs)}",
                    "        for: 2m",
                    f"        labels: {{ severity: {sev}, slo: {lab['slo']}, journey: {lab['journey']} }}",
                    "        annotations:",
                    f"          summary: {q(slo['name'] + ': failures are burning the error budget ' + words)}",
                    f"          dashboard: {slo['dashboard']}",
                    f"          runbook: docs/runbooks/alerts/slo.md#{alert.lower()}"]
    known = set(ids)
    for svc in IBS:
        assert set(svc["slos"]) <= known, f'{svc["id"]}: unknown SLO'
        assert svc["tolerance_minutes"] % 2 == 0 and 0 < svc["disrupted_above"] < 1, svc["id"]
        sel = f'{{slo=~"{"|".join(svc["slos"])}"}}'
        lab = f'{{ ibs: {svc["id"]} }}'
        tol, half = svc["tolerance_minutes"], svc["tolerance_minutes"] // 2
        out += [f"  - name: ibs-{svc['id']}", "    rules:",
                "      - record: ibs:disrupted",
                f"        expr: max(slo:error_ratio:rate5m{sel} > bool {svc['disrupted_above']}) or vector(0)",
                f"        labels: {lab}",
                "      - record: ibs:impact_tolerance:minutes",
                f"        expr: vector({tol})",
                f"        labels: {lab}",
                "      - record: ibs:disrupted_minutes:24h",
                f'        expr: avg_over_time(ibs:disrupted{{ibs="{svc["id"]}"}}[24h]) * 1440',
                f"        labels: {lab}"]
        for alert, window, words in (("IbsHalfTolerance", half, f"disrupted for {half} minutes, half its impact tolerance"),
                                     ("IbsToleranceBreached", tol, f"disrupted for {tol} minutes: its impact tolerance is breached")):
            out += [f"      - alert: {alert}",
                    f'        expr: min_over_time(ibs:disrupted{{ibs="{svc["id"]}"}}[{window}m]) == 1',
                    f"        labels: {{ severity: page, ibs: {svc['id']} }}",
                    "        annotations:",
                    f"          summary: {q(svc['name'] + ' has been ' + words)}",
                    "          dashboard: pbp-journeys",
                    f"          runbook: docs/runbooks/alerts/slo.md#{alert.lower()}"]
    OUT.write_text("\n".join(out) + "\n")
    print(f"wrote {OUT.relative_to(pathlib.Path.cwd()) if OUT.is_relative_to(pathlib.Path.cwd()) else OUT} ({len(SLOS)} SLOs, {len(IBS)} business services)")


if __name__ == "__main__":
    generate()
