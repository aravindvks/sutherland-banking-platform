# Alert runbooks

One section per alert, grouped as in `infra/observability/prometheus/alerts.yml` and the generated
`slo-rules.yml`. Every alert carries a `runbook` annotation that points here; CI fails if an alert has no
runbook or its section is missing (`scripts/check-runbooks.py`).

| File | Alerts |
| --- | --- |
| [slo.md](slo.md) | Journey SLO burn rate, important business services against impact tolerance |
| [cards.md](cards.md) | Card authorisation (EHI) |
| [payments.md](payments.md) | UK payments: failures, stuck payments, CHAPS, held and flagged payments, Confirmation of Payee |
| [schemes.md](schemes.md) | Payment schemes outside the UK (market packs) |
| [schedules.md](schedules.md) | Standing orders and Direct Debits |
| [onboarding.md](onboarding.md) | Onboarding, identity encryption, sanctions freezes |
| [credit-cards.md](credit-cards.md) | Credit card decisions, referrals, repayments, arrears |
| [reconciliation.md](reconciliation.md) | Reconciliation exceptions and runs |
| [platform.md](platform.md) | Services, vendor calls, events, Kafka, Temporal |

## Severity

- **page**: act now, day or night. A customer journey is failing or about to.
- **ticket**: the next working day. Something needs a person, but customers are not yet affected.

## Every investigation starts the same way

1. **Open the dashboard named in the alert** (the `dashboard` annotation). The Journey SLOs board
   (`pbp-journeys`) shows which journeys, partners and business services are affected.
2. **Find one affected journey.** Every payment, onboarding, card and saga has a correlation ID
   (`COR-PAY-…`, `COR-ONB-…`, `COR-TXN-…`). The Control Room's journey search, or the Overview dashboard with the
   ID in its `cid` box, gives its logs; each log line links to its trace in Tempo.
3. **Read the trace.** The slowest or failed span names the service and the partner. In Tempo:
   `{ span.pbp.correlation_id = "COR-…" }`, or for a whole journey type `{ span.pbp.journey = "PAY" && status = error }`.
4. **Check the workflow** for anything that runs as a saga: Temporal UI, namespace `pbp-<env>`, search by
   workflow ID (the correlation ID).
5. **Write down** the start time, the correlation IDs you looked at and what you did in the incident ticket.

## Tools

| What | Where |
| --- | --- |
| Dashboards and alerts | Grafana, folder *Sutherland Banking Platform* |
| Logs | Grafana Explore, Loki: `{service="orchestrator"} \|= "cid=COR-…"` |
| Traces | Grafana Explore, Tempo, or `make demo-trace` to see what a healthy payment looks like |
| Workflows | Temporal UI |
| Staff actions | Control Room (staff portal): reviews, held payments, journey search, reconciliation |
| Services | `kubectl -n <namespace> get pods`, `kubectl -n <namespace> logs deploy/<service>`; locally `docker compose -f infra/compose/docker-compose.yml ps` |

Partner names in these runbooks are the UK defaults (Essence for core banking, Thredd for cards, Atfinity for
KYC). The bank profile says which partners a bank actually uses.

Handing SBP-O11y over to the bank's own team (access, on-call, training): `docs/operations/o11y-handover.md`.
