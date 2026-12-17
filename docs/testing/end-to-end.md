# End-to-end test guide: SBP Integration Hub and SBP-O11y

How to build, run and verify the whole platform on a laptop, step by step, with the result to expect at each
step. It covers the **SBP Integration Hub (SBP-IH)**, this repository, and **SBP-O11y**, its observability. **SBP
Quality Assurance (SBP-QA)** is a separate tool built by the QA team; part 9 says what to check for it here.

Every step below is also run by CI on each change (`.github/workflows/build.yml`), so a failure on a laptop that
CI does not show is usually the laptop: see part 11.

## 0. Before you start

| You need | Check with | Expect |
| --- | --- | --- |
| JDK 21 (Gradle 8.10 must run on 21 or older) | `java -version` | `21.x` (or let `make` find an installed 21) |
| Docker Desktop with Compose v2 | `docker compose version` | `v2.x` |
| make, git, curl, python3 | `make -v; git --version; curl --version; python3 --version` | each prints a version |
| Memory for Docker | Docker Desktop, Settings, Resources | as much as you can give it: the stack runs 29 containers |
| Free ports | nothing else on 3000, 3001, 5432, 8080–8090, 8180, 8233, 9090, 9092, 3100, 3200 | |
| Internet | Maven Central and Docker Hub reachable | the first build downloads dependencies and images |

## 1. Get the code

```bash
git clone https://github.com/aravindvks/sutherland-banking-platform.git
cd sutherland-banking-platform
git log --oneline -1
```

**Expect:** the latest `main` (merge of PR #43, `9fe83cb`, or later).

## 2. Checks that need no running stack

| # | Run | Expect |
| --- | --- | --- |
| 2.1 | `./gradlew build` | `BUILD SUCCESSFUL`. This compiles every service and runs the unit tests, the Temporal workflow tests and `ReplayTest` (workflows already running survive new code). |
| 2.2 | `python3 scripts/check-runbooks.py` | `36 alerts, 0 without a runbook` |
| 2.3 | `make slo-rules && git status --short` | nothing listed: the SLO rules and both journey dashboards match their generators |
| 2.4 | `docker run --rm -v "$PWD/infra/observability/prometheus:/p" --entrypoint promtool prom/prometheus:v2.54.1 check rules /p/alerts.yml /p/slo-rules.yml` | `SUCCESS: 32 rules found` and `SUCCESS: 87 rules found` |
| 2.5 | `docker run --rm -v "$PWD/infra/observability/prometheus:/p" -w /p --entrypoint promtool prom/prometheus:v2.54.1 test rules slo-rules.test.yml` | `SUCCESS` |
| 2.6 | `docker run --rm -v "$PWD/infra/observability:/o" otel/opentelemetry-collector-contrib:0.111.0 validate --config=/o/otel-collector.yaml` | no output, exit code 0 |
| 2.7 | `bash infra/observability/collector/test_tail_sampling.sh` | `kept: failed healthy-slow` (a healthy trace is dropped at 0%; the failed and the slow ones are kept) |

## 3. Start the stack (bank 1: every module, UK)

```bash
PBP_TEST_SCHEME_OPENS_IN=PT20S make up
docker compose -f infra/compose/docker-compose.yml --profile apps ps
```

`PBP_TEST_SCHEME_OPENS_IN=PT20S` treats CHAPS as closed for 20 seconds, so a queued CHAPS payment is seen
released at any hour, as in CI. Leave it out to keep real CHAPS hours.

**Expect:** the last line of `make up` prints the Web, Grafana and Temporal addresses; after a few minutes every
container shows `Up` (and `healthy` where it has a health check). Then:

| Check | Expect |
| --- | --- |
| http://localhost:3000 | the customer web app |
| http://localhost:8180/realms/pbp | Keycloak answers (sign-in) |
| http://localhost:3001 | Grafana opens without a login |
| http://localhost:8233 | Temporal UI, namespace `pbp-local` |
| `curl -s localhost:8081/v1/modules` (the orchestrator; the BFF's list needs a sign-in) | the six modules: onboarding, payments, compliance, cards, creditcards, recon |

## 4. The automated end-to-end test

```bash
make smoke
```

**Expect:** about 32 checks, each `PASS`, in domain order (onboarding, payments, cards, compliance, recon, credit,
platform, observability), ending `All checks passed (…)` and a correlation ID to follow in Grafana.
What each check proves is listed in the README, "What the smoke test proves". It covers, among others:
- Priya's payment to Ravi through BFF, Kafka, Temporal and the core, with an idempotent retry;
- Asha's sign-up through KYC to an active account and card; a rejected sign-up;
- card taps, settlement, declines with reasons, card controls;
- a sanctions hit that freezes the customer, and staff clearing it;
- Confirmation of Payee outcomes, standing orders, Bacs credits, Direct Debits, CHAPS approval and settlement;
- reconciliation with zero exceptions, then a rogue posting reported;
- credit cards: decision, taps, repayment, statements, arrears, underwriting;
- a payment and a card tap each found as one trace; metrics, alerts and logs present; sign-in roles.

Then, each domain on its own (each sets up what it needs):

```bash
for d in onboarding payments cards compliance recon credit platform observability; do ./scripts/smoke.sh $d || break; done
```

**Expect:** `All checks passed (<domain>)` for each.

## 5. Security checks on the logs

```bash
scripts/check-logs.sh
```

**Expect:** `PASS <n> log lines: no card numbers`. Card data is tokens and last four digits only.
If it fails on a number in a bank with no card module, look at the value before treating it as a leak: the scan
flags any 15 or 16 digit number that passes the card-number checksum, which about 1 in 10 random numbers do.

## 6. The trace demo (one payment end to end)

```bash
make demo-trace
```

**Expect:**
1. A £25 payment is made.
2. `Trace <id>` is printed.
3. A timeline follows: each row gives when the step started, how long it took, and which service ran it (BFF, orchestrator, core banking adapter), indented under its parent, with errors marked.
4. A summary line: `<n> spans across <m> services (…), <t> ms end to end`.
5. Three Grafana links: the trace as a waterfall, the payment's logs, and the journey SLO board.

Open the first link: the waterfall shows the same steps. The presenter's guide is
`docs/demo/trace-one-payment.md`.

## 7. By hand in the apps

| # | Do | Expect |
| --- | --- | --- |
| 7.1 | http://localhost:3000, sign in as `priya` / `priya123` | her accounts and balance |
| 7.2 | Pay Ravi £25 | the payment completes in seconds; a correlation ID `COR-PAY-…` is shown |
| 7.3 | Pay £12,000 by CHAPS | status HELD for staff approval |
| 7.4 | http://localhost:3000/#staff as `aravind` / `staff123`, held payments | the £12,000 payment; approve it; it settles with a £20 fee (or waits QUEUED outside CHAPS hours) |
| 7.5 | Staff portal, journey search: paste the correlation ID from 7.2 | the journey and an **Observability ↗** link to Grafana, filtered to it |
| 7.6 | Sign up a new customer whose name contains "Refer" | onboarding waits for a KYC review in the Control Room; clear it there |
| 7.7 | As `ops` / `ops123` try to run reconciliation | refused: view-only staff |

The simulator's rules for demos (rejections, slow partners, sanctions hits) are in the README, "Simulator rules".

## 8. SBP-O11y: dashboards, SLOs and alerts

| # | Check | Expect |
| --- | --- | --- |
| 8.1 | Grafana, folder *Sutherland Banking Platform* | 9 dashboards: Overview, Payments, Cards and EHI, Standing orders and Direct Debits, Onboarding and KYC, Credit cards, Reconciliation, Platform, Journey SLOs |
| 8.2 | Dashboard **Journey SLOs** after the smoke test | six SLO tiles with error budget left; partner health; three business services with minutes disrupted (0 when healthy); money in motion |
| 8.3 | Prometheus http://localhost:9090, query `slo:objective:ratio` | 6 series: fps-completion 0.995, payments-processing 0.999, card-auth-latency 0.999, card-auth-availability 0.9995, onboarding-decided 0.99, onboarding-decided-in-time 0.95 |
| 8.4 | Query `ibs:impact_tolerance:minutes` | 3 series: make-a-payment 240, pay-by-card 120, open-an-account 1440 |
| 8.5 | Query `pbp_onboarding_decision_seconds_count` | series with `outcome` and `referred` labels after sign-ups (`referred="true"` for the "Refer" sign-up in 7.6) |
| 8.6 | Prometheus, Status, Rules | 17 groups (8 hand-written, 9 generated); 50 alerts in all, none firing after a clean run |
| 8.7 | Grafana Explore, Tempo: `{ span.pbp.correlation_id = "COR-PAY-…" }` | the payment's single trace |
| 8.8 | Grafana Explore, Loki: `{service="orchestrator"} \|= "cid=COR-PAY-…"` | its log lines, each linked to the trace |
| 8.9 | Any span's attributes | `pbp.bank`, `pbp.market` and `pbp.journey`; no card number or email in clear |

### 8.10 Failure drill: does an SLO alert fire?

1. `docker compose -f infra/compose/docker-compose.yml stop vendor-simulator` (all partners down).
2. In the web app, make three or four payments as Priya.
3. Wait about 5 minutes: the payment workflow tries 8 times, then fails each payment.
4. In Prometheus, Alerts.

**Expect:**
- `SloBurnFast` pending, then firing after 2 minutes, for `payments-processing` (and `fps-completion` if those were
  Faster Payments).
- `VendorErrorRateHigh` for the core banking adapter.
- `ServiceDown` for `vendor-simulator`, since Prometheus scrapes it too.
- In Grafana, the Journey SLOs board shows the payments budget falling.
- Each alert's `runbook` annotation points at its section in `docs/runbooks/alerts/`; follow it.

Then `docker compose -f infra/compose/docker-compose.yml start vendor-simulator`. New payments complete, and the
alerts resolve once the burn windows recover.

## 9. SBP Quality Assurance (QA team's tool)

SBP-QA's code is the QA team's and is not in this repository. Here, check that the hub gives it what it needs:
- the bank profile's facts: `GET /v1/modules` on the orchestrator, and the market and bank code;
- correlation IDs on every journey;
- the events SBP-QA's SBP-IH driver would read.

The sample report and dashboard (see the register) show what a run looks like; their data is invented.

## 10. Other banks and markets

Stop and clear the stack between runs (`make clean`), then start with the settings below and run the test shown.

| Run | Start with | Test with | Expect |
| --- | --- | --- | --- |
| Bank 2: no credit cards | `PBP_MODULES=onboarding,payments,compliance,cards,recon make up` | `make smoke` | all checks pass; credit card checks skipped; `:8081/v1/modules` lists five |
| Bank 3: corporate (no cards) | `PBP_MODULES=onboarding,payments,compliance,recon make up` | `make smoke` | all pass; no card checks |
| Bank 4: no reconciliation | `PBP_MODULES=onboarding,payments,compliance,cards,creditcards make up` | `make smoke` | all pass |
| Bank 5: core only | `PBP_MODULES=onboarding,payments,compliance make up` | `make smoke` | all pass |
| Market US | `PBP_MARKET=us PBP_BANK_CODE=026009593 PBP_MODULES=onboarding,payments,compliance,cards,creditcards,recon PBP_TEST_SCHEME_OPENS_IN=PT20S make up` | `./scripts/smoke-market.sh` | `All checks passed (us market)` |
| Market Jamaica | the same with `PBP_MARKET=jm PBP_BANK_CODE=77` | `./scripts/smoke-market.sh` | `All checks passed (jm market)` |
| Market UAE | the same with `PBP_MARKET=ae PBP_BANK_CODE=033` | `./scripts/smoke-market.sh` | `All checks passed (ae market)` |
| Market Colombia | the same with `PBP_MARKET=co PBP_BANK_CODE=1001` | `./scripts/smoke-market.sh` | `All checks passed (co market)` |

The market packs are upcoming: these prove the build and the flows on simulators, not a market launch.

## 11. If something fails

- **A service is not `Up`:** `docker compose -f infra/compose/docker-compose.yml --profile apps logs --tail 60 <service>`.
- **Out of memory:** give Docker more memory, or run a smaller bank (part 10).
- **"No complete trace yet" in the demo:** Tempo indexes in a few seconds; run it again.
- **The stack won't start after switching bank or market:** run `make clean` first.
- **A port is in use:** `make down` in the prototype repo too; both use the same ports.
- **Any alert while testing:** its runbook is in `docs/runbooks/alerts/`; the README there gives the first five steps.

## 12. Sign-off

| Part | Result | Who | Date |
| --- | --- | --- | --- |
| 2. Checks without the stack | | | |
| 4. Smoke test, all and by domain | | | |
| 5. Logs | | | |
| 6. Trace demo | | | |
| 7. By hand in the apps | | | |
| 8. Dashboards, SLOs, alerts and the drill | | | |
| 10. Other banks and markets | | | |
