# SBP-O11y handover: from Sutherland SRE to the bank's team

SBP-O11y design, step 8. Sutherland's SRE team runs SBP-O11y for the term of the agreement; this is how it
passes to the bank's own team at the end. The phases match the managed-service offer. Values in brackets are
set per client in the agreement.

## What transfers

| Item | Where it lives | Transferred by |
| --- | --- | --- |
| Collector configuration (redaction, tail sampling, backend) | `infra/observability/otel-collector.yaml`, `collector/` | Repository access |
| Journey SLOs, business services and impact tolerances | `infra/observability/slo/generate_slo_rules.py` | Repository access |
| Alert rules | `infra/observability/prometheus/alerts.yml`, generated `slo-rules.yml` | Repository access |
| Dashboards (Grafana and cloud-native) | `infra/observability/grafana/`, `cloud-dashboards/` | Repository access |
| Cloud resources for a native backend | `infra/terraform/<cloud>/observability.tf` | Terraform state and repository |
| Runbook for every alert | `docs/runbooks/alerts/` (CI keeps it complete) | Repository access |
| Demo and training material | `make demo-trace`, `docs/demo/trace-one-payment.md` | Repository access |
| On-call rota, escalation paths, partner contacts | The bank's paging tool | Re-created there (below) |
| Incident and change record | The bank's ITSM tool | Kept there from day one |
| Access and accounts | The bank's identity provider | Re-pointed (below) |

Nothing the bank relies on stays in a Sutherland-only system: incidents, changes and the rota live in the
bank's own tools from the start of the agreement.

## Access

| Role | Can | Granted to |
| --- | --- | --- |
| Viewer | See dashboards, logs and traces | Bank operations, service owners, Sutherland SRE |
| Responder | Viewer, plus silence and acknowledge alerts, read Temporal UI, restart services | On-call engineers |
| Administrator | Change collector, rules, dashboards and backend; run Terraform with sign-off | Platform leads (two named people at least) |
| Break-glass | Administrator in an emergency, logged and reviewed | Sealed, per the bank's policy |

- Every role is a group in the bank's identity provider; Grafana, the cloud console and the cluster read those
  groups. No individual or shared local accounts.
- Changes to SLOs, alerts and dashboards go through pull requests and the bank's change process, never through
  the Grafana editor (the JSON is generated and CI rejects hand edits).
- At exit, Sutherland's people are removed from every group, and the review of who holds Administrator is signed
  by the bank.

## On-call

| | During the agreement | After handover |
| --- | --- | --- |
| Primary (page-severity alerts) | Sutherland SRE, 24×7 | Bank team |
| Secondary | Sutherland SRE lead | Bank team lead |
| Incident manager | The bank's, with Sutherland SRE | The bank's |
| Escalation to partners | Through the bank's partner contacts | Same |

- Acknowledge a page within [15] minutes; triage a ticket within [1] working day; update the bank every [30]
  minutes during a page-severity incident; post-incident review within [5] working days.
- Rota in the bank's paging tool from day one, with Sutherland's engineers in it. Handover is changing who is on
  it, not moving the rota.
- Each alert's runbook names who to escalate to.

## Phases

Handover starts [__] months before the agreement ends.

| Phase | Who leads on call | Sutherland | Exit criterion |
| --- | --- | --- | --- |
| 1. Shadow | Sutherland | Leads; bank engineers join every page and incident call | Each bank engineer has followed at least [3] page-severity incidents and completed the training below |
| 2. Reverse shadow | Bank | Backs up every page; reviews each response | The bank team has led at least [5] incidents, including one SLO burn and one partner outage, without Sutherland taking over |
| 3. Standby | Bank, alone | Answers escalations only | [__] weeks with no escalation Sutherland had to resolve |
| 4. Exit | Bank | Hands over access, signs off | Access review signed; the checklist below complete |

## Training (knowledge transfer)

| Session | Covers | Proof of learning |
| --- | --- | --- |
| How a journey is observed | Correlation IDs, one payment traced end to end (`make demo-trace`), logs and traces linked | Trace a payment the trainer picks, unaided |
| SLOs and error budgets | The journey SLOs, burn-rate alerts, the Journey SLOs dashboard | Explain the current budget of each SLO and what would page |
| Operational resilience | Business services, impact tolerances, what to tell the bank's resilience owner | Walk through IbsHalfTolerance in a drill |
| The runbooks | Every alert's runbook; the common first five steps | Run two runbook drills on a test environment |
| Changing SLOs, alerts and dashboards | The generators, CI checks, the change process | Make and merge a reviewed change to a placeholder SLO in a test environment |
| The collector and backends | Redaction, tail sampling, backend files, Terraform per cloud | Validate a collector change in CI |

Drills run on a non-production environment by stopping a partner simulator or the orchestrator's workers, so the
real alerts fire and the runbook is followed end to end.

## Exit checklist

- [ ] Every page-severity alert has paged a bank engineer at least once (or been drilled)
- [ ] The bank's team has changed an SLO or alert through the repository and CI
- [ ] Rota, escalation paths and partner contacts are in the bank's tools, with no Sutherland names
- [ ] Sutherland removed from every access group; Administrator holders reviewed and signed by the bank
- [ ] Terraform state and any cloud accounts are owned by the bank
- [ ] Open incidents, problems and changes handed over in the bank's ITSM tool
- [ ] The last monthly service review held jointly, with the bank presenting
