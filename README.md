# Sutherland Banking Platform

> **This repository is the platform's next version.** It began as a copy of `aravindvks/bank-prototype` (with its history), which is now frozen at the prototype: demo fixes only. New work happens here: feature modules (plug and play), cloud runbooks with one-click deploy, market packs for new regions, and disaster recovery. The local stack runs as the Compose project `sbp`, so its containers and volumes never mix with the prototype's `pbp`. Both use the same ports: run `make down` in one before `make up` in the other.

**The SBP family.** This repository is the **SBP Integration Hub (SBP-IH)**: the integration layer of the
Sutherland Banking Platform, which connects a bank's channels to its core banking, card and identity partners.
Beside it are **SBP Quality Assurance (SBP-QA)**, the QA team's test tool, which tests any bank's integration from
its bank profile; **SBP O11y Services (SBP-O11y)**, observability on any cloud, built here under
`infra/observability`; and **SBP Deployment Services (SBP-DS)**, which will deploy all three through Git and Argo CD
(designed; its own repository, `sbp-deployment-services`, is not started). How to test
everything end to end on a laptop, with the result to expect at each step: `docs/testing/end-to-end.md`.

A UK real-time web bank on Oracle Cloud Infrastructure that integrates three vendor sandboxes:

| Vendor | Role | Our component |
| --- | --- | --- |
| Finastra Fusion Essence | Core banking and UK payments (FPS, CHAPS, Bacs routing) | `essence-adapter` |
| Thredd | Card issuing and processing, real-time authorisations over EHI | `thredd-adapter`, `ehi-responder` |
| Atfinity | KYC and KYB | `atfinity-adapter` |

The design is in the HLD and LLD documents ("Sutherland Banking Platform – High-Level Design" and "– Low-Level Design"). This repository follows the LLD's names, contracts, topics, tables and error codes.

## Status

| Phase | Scope | Status |
| --- | --- | --- |
| 0 | Build, local stack, schemas, topics, service skeletons, simulators, one same-bank payment and one card tap end to end | Done |
| 1 | Priya end to end: onboarding and KYC saga, card issue, EHI with cache, holds, limits and settlement, sanctions freeze, outbound UK payments with scheme status, inbound payments, customer web app; simulator and sandbox connectors per vendor (`vendor.<name>.mode`) | **Done** |
| 2 | Staff portal (review queue, clear or confirm, journey search), card controls, live push (Server-Sent Events), reconciliation matching, transactional outbox relayed by Debezium, login with roles (Keycloak standing in for Identity Domains) | **Done** |
| 3 | OCI Terraform (network with reserved egress IP, OKE, PostgreSQL, Streaming topics, Cache, Vault, Object Storage with retention lock, OCIR, API Gateway, WAF, logging, APM), Helm chart (LLD section 13 sizing, dedicated EHI load balancer, Debezium Connect, Vault-synced secrets) and the release pipeline | **Built and validated; not yet applied** |
| 2b | More UK payment types: Confirmation of Payee, standing orders and scheduled payments, Direct Debits (Bacs, with returns and the Direct Debit Guarantee), Bacs Direct Credits, CHAPS (hours, high-value approval, fee) | **Done** (simulator) |
| 2c | Observability for every flow: traces across HTTP, Kafka (through the outbox) and Temporal; flow metrics and "stuck" gauges from the orchestration tables; dashboards per flow; alert rules; logs in Loki linked to traces; smoke checks that a payment and a card tap are each one trace | **Done** locally; OCI wiring written, not applied |
| 2d | Credit cards on Thredd credit processing: application with a soft search and a decision engine (new credit adapter), underwriting referrals, offer and agreement, card issue, card taps against Thredd's open-to-buy, repayments from the current account, statements, missed payments (late fee, arrears), 14-day withdrawal | **Done** (simulator) |
| A | Version 2: feature modules and module switches, five UK banks tested on every change | **Done** |
| Markets | Market packs: UK rules in `markets/uk` (no change in behaviour); US, Jamaica, UAE and Colombia packs with a test bank each; identity numbers encrypted end to end; replay test; observability per market | **Stage 1 steps 1–7 done**; the four packs **built and tested on simulators, upcoming** |
| 4 | Switch each adapter from simulator to vendor sandbox as credentials arrive | |

## Deploying to OCI (Phase 3)

Validated in CI (`terraform validate`, `helm lint`, `kubeconform`) but not yet applied to a tenancy.

1. **Infrastructure** (`infra/terraform/oci`; Azure, AWS and GCP in `infra/terraform/azure`, `infra/terraform/aws` and `infra/terraform/gcp`): copy `terraform.tfvars.example` and `backend.hcl.example`, then
   `terraform init -backend-config=backend.hcl && terraform apply`. Give the `nat_egress_ip` output to
   Finastra, Thredd and Atfinity for their allow-lists.
2. **Cluster add-ons** (once per cluster): Temporal (official Temporal Helm chart, namespace `temporal`,
   persistence on the same PostgreSQL), External Secrets Operator with an OCI Vault `ClusterSecretStore`,
   and the `ocir` image pull secret and `ehi-tls` certificate secret.
3. **Secrets in Vault**: Terraform creates `pbp-<env>-db-user`, `-db-password`, `-webhook-secret` and
   `-spring-kafka-properties-sasl-jaas-config` (from `streaming_user` and `streaming_auth_token`), the dynamic group
   and policy that let External Secrets read them, a PostgreSQL configuration with `wal_level=logical`, and the
   Kafka Connect configuration (`connect_harness_id` → Helm `connect.ociConnectHarnessId`). Provisioning steps:
   `docs/runbooks/`.
4. **Release**: run the `deploy` workflow (Actions → deploy → environment). It builds and tests, pushes all
   images to OCIR tagged with the commit, and runs `helm upgrade --install pbp-<env>`.
5. **After the first deploy**: set `bff_backend_url` (the web app's private load balancer) and
   `ehi_load_balancer_id` (the `ehi-public` load balancer) in Terraform and apply again to wire API Gateway
   and WAF.

## Running on Azure, AWS or GCP (same code, a cloud module each)

The services, simulator and web app use no cloud SDK: they reach PostgreSQL, Kafka, Redis, Temporal, OIDC and
OTLP through those protocols, so the same images run on every cloud. What changes per cloud is one Terraform
module and one Helm values file, with the same outputs and the same chart:

| Need | OCI (`infra/terraform/oci`) | AWS (`infra/terraform/aws`) | Azure (`infra/terraform/azure`) | GCP (`infra/terraform/gcp`) |
|---|---|---|---|---|
| Kubernetes | OKE | EKS (private API, Pod Identity) | AKS (private, workload identity) | GKE regional (private, Workload Identity) |
| PostgreSQL 16, logical replication | OCI Database with PostgreSQL | RDS, `rds.logical_replication=1`, read replica | Flexible Server, `wal_level=logical`, zone-redundant HA | Cloud SQL, `cloudsql.logical_decoding=on`, regional HA, read replica |
| Kafka | OCI Streaming (Terraform streams) | MSK, SASL/SCRAM (chart's `kafka-topics` Job) | Event Hubs Premium, Kafka endpoint (Terraform hubs, compacted where needed) | Managed Service for Apache Kafka, SASL PLAIN with a service account key (Terraform topics) |
| Redis | OCI Cache | ElastiCache, TLS | Azure Cache for Redis Premium, TLS 6380 | Memorystore Standard, TLS 6378 (CA trusted through a Spring SSL bundle) |
| Secrets | Vault | KMS + Secrets Manager | Key Vault | Cloud KMS + Secret Manager (UK-only replication) |
| Archive, 7-year lock | Object Storage retention rule | S3 Object Lock (compliance) | Blob immutability policy | Cloud Storage retention policy (Bucket Lock) |
| Registry | OCIR | ECR (node role pulls) | ACR (AcrPull) | Artifact Registry (node service account pulls) |
| Public entry and WAF | API Gateway + WAF; EHI load balancer | ALB Ingress + WAF; EHI NLB, Thredd ranges only | Application Gateway WAF_v2 for web and EHI | GKE Ingress (global HTTPS load balancer) + Cloud Armor for web and EHI |
| Egress IP for vendors | NAT gateway | NAT gateway (one EIP) | NAT gateway | Cloud NAT (one reserved address) |

Deploy: `terraform apply` in the cloud's folder, copy the outputs into `deploy/helm/pbp/values-<cloud>.yaml`,
then `helm upgrade --install pbp-dev deploy/helm/pbp -f deploy/helm/pbp/values-<cloud>.yaml`. CI validates all
four modules and renders the chart for each cloud; none has been applied yet. Provisioning runbooks for each cloud:
`docs/runbooks/` (`00-common.md`, then `01-oci.md`, `02-azure.md`, `03-aws.md`, `04-gcp.md`).

Open points: the deploy workflow still pushes to OCIR only; the outbox connector is registered by a Helm hook Job
after every install or upgrade (`templates/connect-register.yaml`, the same settings as
`infra/compose/register-outbox-connector.sh` locally); the service user needs `REPLICATION`
on RDS and Flexible Server; login stays on Keycloak (brokering to Cognito or Entra ID) so the web app is
unchanged, and the BFF can read Cognito or Entra ID tokens directly with `PBP_AUTH_ROLES_CLAIM`.

## Continuous integration

Every push runs four GitHub Actions jobs: **build** (compile and unit tests, including the Temporal workflows on Temporal's test server and `ReplayTest`, which replays recorded workflow histories), **infra** (Terraform for all four clouds, Helm, and the alert rules through promtool), **e2e** (five UK banks: starts the whole stack in Docker and runs `scripts/smoke.sh`) and **e2e-market** (one bank per upcoming market: `scripts/smoke-market.sh`). Every e2e job ends with `scripts/check-logs.sh`. The **deploy** workflow is run by hand per environment. Failures are reported as annotations on the commit.

## Run it

Prerequisites: JDK 21, Docker Desktop with Compose v2, `make`. Gradle 8.10 must run on Java 21 or older: if your default `java` is newer (for example 25, which fails with "Unsupported class file major version 69"), `make` picks up an installed Java 21 automatically; without make, set `JAVA_HOME` to Java 21 first.

```bash
make up       # builds all jars, starts infrastructure + services + vendor simulator
make smoke    # end-to-end check of every flow, including traces, metrics and logs
./scripts/smoke.sh credit recon   # only some domains; each sets up what it needs
make down     # stop (keeps data);  make clean  removes data too
```

Infrastructure only, for running services from the IDE: `make infra`.

| What | URL |
| --- | --- |
| **Customer web app** | **http://localhost:3000** (sign up, pay, card controls; demo bar on top) |
| **Staff portal** | **http://localhost:3000/#staff** (reviews, held payments, journey search) |
| BFF (customer API) | http://localhost:8080 |
| Orchestrator | http://localhost:8081 |
| Mapping service | http://localhost:8082 |
| EHI responder | http://localhost:8083 |
| Essence / Thredd / Atfinity adapters | :8084 / :8085 / :8086 |
| Credit adapter (bureau and decision engine) | :8089 |
| Recon service | http://localhost:8087 |
| Vendor simulator | http://localhost:8090 |
| Temporal UI | http://localhost:8233 (namespace `pbp-local`) |
| **Grafana** | **http://localhost:3001** (dashboards open without login; admin/admin to edit) |
| Prometheus · Tempo · Loki | http://localhost:9090 · :3200 · :3100 |
| PostgreSQL | localhost:5432, db `pbp`, user/password `pbp` |
| Kafka | localhost:9092 |

## Observability outside the UK

- **Market label:** every metric carries `market` (`uk`, `us`, `jm`, `ae`, `co`) and every trace the resource
  attribute `pbp.market`, so dashboards and alerts shared by several banks can tell them apart.
- **Scheme hours:** `pbp_scheme_window_open{scheme,instant}` is 1 while a scheme is open and 0 while closed,
  from the market pack's hours and calendar (bank holidays included).
- **Alerts for the markets' schemes** (group `payments-any-market`): `InstantSchemePaymentStuck` (5 minutes),
  `SchemePaymentStuck` for schemes with hours (1 hour), and `SchemeQueuedWhileWindowOpen`. The UK's own payment
  alerts are unchanged, and the UK's schemes are excluded from these so nothing pages twice.
- **Identity encryption:** `pbp_identity_encryption_failures_total{reason}` counts sign-ups refused for a missing
  key or a failed decryption (for example keys that differ between the BFF and the Atfinity adapter). The
  `IdentityEncryptionFailing` alert pages on any.
- **Proof in CI:** each market's test bank finds its scheme payment as one trace (BFF, orchestrator, Essence
  adapter), its QUEUED and COMPLETED transitions in Prometheus with its market label, the scheme's window gauge,
  and its log lines in Loki. `scripts/check-logs.sh` fails the run if any log holds a card number (any service) or
  the test's identity number (the bank's own services); every UK bank runs the card-number scan too.

## Workflows in flight survive a deploy (replay test)

A payment, onboarding, schedule or credit card statement already running in Temporal must keep working when new
code is deployed. `ReplayTest` (services/orchestrator, run by every build) replays recorded workflow histories
against today's workflow code, and fails with a non-determinism error if a change would make Temporal see different
steps for an old history.

- **Histories:** `services/orchestrator/src/test/resources/replay/<version>/<WorkflowType>/*.json`, simulator data
  only. Each folder is a version of the code that has run, recorded from the UK test bank with every module after
  its smoke test:
  - `uk-before-market-packs` — the UK before any market-pack work;
  - `uk-before-stage2-workflows` — just before the workflows changed for other markets;
  - `uk-main-2026-12-01` — main after cards and encryption outside the UK.
- **When the test fails:** wrap the change in `Workflow.getVersion`. Never re-record or delete a history to make
  it pass: that history is what a running workflow looks like.
- **Recording a new version:** run the `replay-record` workflow in GitHub Actions with
  `[{"label":"uk-main-<date>","ref":"main"}]`, then commit the histories it prints (or uploads) under a new folder.
  Do this after each release that changes a workflow.
- **Not covered yet:** other markets' histories (no market is live), and histories of workflows still running at
  the moment of recording (each recording caught them all finished; a finished history covers every step).

## What the smoke test proves

The checks are grouped by domain, one file each in `scripts/smoke/`: onboarding, payments, cards, compliance, recon, credit, platform and observability. `scripts/smoke.sh` runs them all in that order; `scripts/smoke.sh <domain>…` runs only those, and each domain sets up what it needs through the fixtures in `scripts/smoke/lib.sh` (Priya, Asha, a payment, a settled card payment). CI runs the whole set, then every domain alone. The checks are the ones below; the step numbers printed during a run follow the domain order, so they differ from this list.

1. Priya's master customer record linked to her Essence party and account
2. Card tap approved through the EHI responder with an Essence hold
3. Same-bank payment Priya → Ravi through BFF → Kafka → Temporal → Essence, with idempotent retry
4. Asha signs up: mapping → Atfinity case → KYC approved by webhook → Essence party and account → Thredd card → ACTIVE
5. A sign-up named "Reject …" ends REJECTED
6. £100 arrives by Faster Payment; Asha taps her new card (Thredd simulator → EHI responder)
7. The cafe settles the tap: presentment captures the hold
8. Declines with reasons: INSUFFICIENT_FUNDS and LIMIT_EXCEEDED (daily limit £300)
9. Sanctions hit: Atfinity rescreening freezes Asha within seconds; her next tap is CUSTOMER_FROZEN
10. Priya pays another bank: Finastra reports ACCEPTED then COMPLETED
11. A payment to sort code 99-xx-xx is rejected by the scheme (PAY-SCHEME-001)
12. Inbound payments are recorded: COMPLETED for an active customer, FLAGGED once frozen
13. The web app serves and reads the BFF through nginx
14. Staff clears Asha's case: she is ACTIVE, the held £5 is released and her card works again
15. Card controls: online switched off → CHANNEL_BLOCKED; £350 approved at a £1,000 limit; frozen card → CARD_BLOCKED
16. Live push: Priya's incoming payment arrives on her event stream
17. Confirmation of Payee: MATCH, CLOSE_MATCH (with the real name), NO_MATCH and UNAVAILABLE; a payment to a name that does not match is REJECTED (PAY-COP-001); a close match the customer confirmed goes through
18. Standing order: monthly, first payment today, next due a month later, then cancelled; a payment scheduled for tomorrow, made early with the demo "pay now"
19. Bacs Direct Credit: a salary file from ACME LTD is recorded as an inbound Bacs credit
20. Direct Debits: an originator's mandate (AUDDIS) becomes ACTIVE; a £30 collection is paid; one larger than her balance is returned unpaid (ARUDD 0); the £30 is refunded under the Direct Debit Guarantee; Priya cancels the mandate and the next collection is returned (ARUDD 1)
21. CHAPS: £12,000 is HELD for staff approval, appears in the Control Room, is approved, then settles with a £20 fee inside CHAPS hours, or waits QUEUED outside them
22. Reconciliation: payments, fees, Bacs credits, Direct Debits and card settlements match Essence with zero exceptions; a rogue posting is reported
23. Outbox relay: the Debezium connector is running after carrying every event above
24. Credit card: no consent to the soft search is refused; Priya applies, the decision engine approves £1,500 at 24.9%, she accepts the agreement and her Thredd credit account and credit card open
25. Credit card taps: £40 approved against Thredd's open-to-buy, a tap over the available credit declined CREDIT_LIMIT_EXCEEDED, the settlement posts to the Thredd balance and her Essence account is untouched
26. Repayment: £25 from her current account to the card (Essence → the bank's card repayment account → Thredd)
27. Statements: Thredd's statement is paid at the minimum; the next is missed, a £12 late fee is charged and the account is in ARREARS in the Control Room
28. Underwriting: Asha's £8,000 request is referred, approved by staff at £6,000 (22.9%), opened and withdrawn within 14 days; a "Decline …" applicant is declined BUREAU_ADVERSE
29. Tracing: Priya's £25 payment is a single trace across bff, orchestrator and essence-adapter (HTTP → outbox → Debezium → Kafka → Temporal → HTTP)
30. Tracing: a card tap is a single trace from ehi-responder to the Essence hold
31. Metrics, alerts and logs: Prometheus scrapes all 10 services, payment and card flow metrics are recorded, the alert rules are loaded, and Loki finds the payment's log lines by correlation ID
32. Login: no token → 401; customer on the staff API → 403; view-only staff cannot run reconciliation; Asha's login linked at sign-up

## Module switches (plug and play)

A bank gets only the modules it runs. One list decides it, in the build, the deployment and the screens:

| Module | Can be left out | What leaving it out removes |
| --- | --- | --- |
| onboarding, payments, compliance | No: every bank opens accounts, moves money and screens customers | |
| cards | Yes | Debit card screen and controls, their BFF routes, the card-controls saga and the debit card at onboarding (the account opens without one) |
| creditcards | Yes | Credit card screens, routes, sagas, the Control Room's underwriting panel and the credit-adapter deployment |
| recon | Yes | The reconciliation panel and routes, and the recon-service deployment |

With neither card module (`cards`, `creditcards`), Helm also leaves out the thredd-adapter, the ehi-responder and the
EHI load balancer: a bank without cards, such as a corporate bank, does not need Thredd at all. Onboarding decides
whether to issue a debit card when the saga starts (from the modules registered in the orchestrator); sagas started
before this switch existed keep issuing one (Temporal version marker `debit-card-follows-cards-module`).

```
PBP_MODULES=onboarding,payments,compliance,cards,recon make up      # local stack without credit cards ("Bank A")
./gradlew bootJar -Pmodules=onboarding,payments,compliance,cards,recon
helm upgrade --install ... --set 'modules={onboarding,payments,compliance,cards,recon}'
```

The deploy workflow takes the list as an input and uses it for both the jars and Helm. A module left out is not in
the jars at all: its routes answer 404 and its workflows are never registered. The BFF and the orchestrator list
what they run at `GET /v1/modules`; the web app reads the BFF's list and shows only those tabs, Control Room panels
and demo buttons. The database schema is the same for every bank (a left-out module's tables stay empty).

CI builds and tests five banks on every change, each from its own build:

| Bank | Modules | Smoke domains |
| --- | --- | --- |
| 1, everything | all six | all eight, then each domain alone |
| 2, no credit cards | onboarding, payments, compliance, cards, recon | all but credit |
| 3, corporate (no cards) | onboarding, payments, compliance, recon | all but cards and credit; onboarding must issue no card |
| 4, no reconciliation | onboarding, payments, compliance, cards, creditcards | all but recon |
| 5, core only | onboarding, payments, compliance | onboarding, payments, compliance, platform, observability |

`scripts/smoke.sh` reads `PBP_MODULES`: it runs only the domains of modules that are on, and checks that every module
that is off has no routes (404) and is missing from both apps' `/v1/modules`. Checks that need a debit card (card
taps during a sanctions freeze, card settlements in reconciliation) run only when `cards` is on. The chart check
renders all five banks and checks which services each one deploys.

Locally, Docker Compose still starts every service whatever `PBP_MODULES` says; only the jars and the screens follow
the list. A cloud deployment follows it fully through Helm.

## Market packs (one country's rules per build)

Design: `docs/design/market-packs.md`. A build carries one market pack, chosen like the module switches:

```bash
./gradlew bootJar -Pmarket=uk        # or PBP_MARKET=uk; uk is the default; us, jm, ae and co are upcoming
```

The pack (`markets/<code>`, behind `bank.pbp.common.market.MarketPack`) holds the market's currency, local time,
business calendar, account identifiers, payment schemes and their hours, limits and fees, name check and Direct
Debit scheme. Deploy with the same `PBP_MARKET`: a service whose built-in pack differs refuses to start.

Stage 1 moves today's UK rules into `markets/uk` step by step, with no change in behaviour. Done so far:

1. The interface and the UK pack, built into every service and simulator.
2. Currency, UK time, holidays, limits and fees come from the pack instead of being written into each service.
3. Account identifiers: the BFF takes `creditor.account {scheme, fields}` as well as the original sort code and
   account number, and commands carry both.
4. Storage: `name_check_result`, `creditor_account`, `account_identifier` and `originator_id` sit beside the old
   columns; the code writes both and reads the new one, falling back to the old.
5. Routing: the pack's `PaymentRouter` chooses the scheme (UK: same sort code → INTERNAL; CHAPS when the customer
   chose it; otherwise Faster Payments), and the limit and fee come from the routed scheme. CHAPS hours are the
   pack's `OperatingWindow`; the old `ChapsWindow` class is gone. `UkPaymentRouterTest` checks the router against
   the old rule, and `PaymentRoutingTest` checks limits, fees and error messages.

6. Forms: the web app's payment form takes its account fields, checks, scheme choices, fees, opening hours and
   name check from `GET /v1/market` (`web/src/shared/accountForm.ts`, tested with `npm test`). In the UK it renders
   the same form and sends the original request shape.

7. Full smoke tests: all five UK banks pass on every change. Step 8 (dropping the old columns and request shape) waits until a release with both has run cleanly.

**Other markets (Stage 2), all upcoming.** Each is built and passes its test bank end to end on the simulators; none has run against real scheme connections, and each client bank must confirm its settings first.

| Market | Status |
| --- | --- |
| US (`markets/us`) | Pack built and unit-tested: ABA routing numbers with the check digit, RTP, FedNow, ACH and wires, USD, US Eastern time, Federal Reserve holidays. **Passes its test bank with every module on the simulators (CI `e2e-market`); upcoming** (see below) |
| Jamaica (`markets/jm`) | Pack built and unit-tested: JMD, Jamaica time, ACH below the J$1 million threshold and JamClear-RTGS at or above it (or by choice, within the bank's RTGS hours). Account field formats (bank, branch, account number) and the holiday list are provisional until confirmed with the client bank and the ACH operator's rules. One pack for Jamaica alone: MCB's other jurisdictions are still undecided (one pack with country settings, or a pack each). **Passes its test bank with every module on the simulators (CI `e2e-market`); upcoming** |
| UAE (`markets/ae`) | Pack built and unit-tested: AED, UAE time, Saturday–Sunday weekend, IBAN with the mod-97 check, Aani up to the bank's limit (at most the platform's AED 50,000) and UAEFTS above it or by choice, within the bank's hours. Hijri-calendar holidays are expected dates until the moon sighting; no payee name check until the Aani name lookup is added. **Passes its test bank with every module on the simulators (CI `e2e-market`); upcoming** |
| Colombia (`markets/co`) | Pack built and unit-tested: COP, Colombia time, Spanish locale, Ley Emiliani holidays, Bre-B within the bank's limit (at most Bre-B's 1,000 UVB maximum), ACH otherwise, and the Banco de la República's CUD by choice within the bank's hours. Account formats are provisional; Bre-B keys and the masked-name check come with the Bre-B lookup. **Passes its test bank with every module on the simulators (CI `e2e-market`); upcoming** |

**Platform support for other markets (built, and run end to end in each market's test bank):**

- **Name check:** the payment workflow skips it where the market has none.
- **Opening hours:** a payment on any scheme with opening hours waits for the next opening (CHAPS in the UK; wires,
  RTGS, UAEFTS and CUD elsewhere). This sits behind the Temporal version marker `scheme-window-any-market`, so
  payments started on the old code replay on the CHAPS-only path.
- **Core payments:** the Essence adapter and the vendor simulator take the market's schemes and its account
  identifier (`creditor.account {scheme, fields}`), checked by the pack.
- **The bank's own code:** set it with `PBP_BANK_CODE` (property `pbp.bank.code`). Without it, `BANK_SORT_CODE` is
  used, as today.
- **Payment notes:** workflow notes use the scheme's name and the market's currency symbol.

**Built for every market:**

- **Same-bank transfers:** the payee is given in the market's own account format. The router sees this bank's code
  in it; the core finds the account by the account number inside it (the pack's `localAccountNumber`: the account
  number, or the IBAN's domestic part in the UAE).
- **Saved payees:** the market's account details, unique per customer on a key built from them (BFF migration V6).
- **Inbound credits:** arrive by the market's scheme (RTP, ACH, Aani, Bre-B, …), with the payer's account in the
  market's format kept on the payment.
- **Sign-up:** each pack's `identity()` says what onboarding asks beyond name and e-mail, and which Atfinity
  workflow runs. The BFF checks the fields against the pack, the form builds itself from `GET /v1/market`, and the
  orchestrator opens the market's workflow with them.

  | Market | A person | A business | Atfinity workflows |
  | --- | --- | --- | --- |
  | UK | nothing more, as before | nothing more | `RETAIL_KYC_STANDARD`, `BUSINESS_KYB_STANDARD` |
  | US | SSN or ITIN, date of birth, US address | EIN, business address (beneficial owners in Atfinity) | `US_CIP_INDIVIDUAL`, `US_KYB_BUSINESS` |
  | Jamaica | TRN, photo ID type and number, date of birth | TRN, Companies Office number | `JM_KYC_INDIVIDUAL`, `JM_KYB_BUSINESS` |
  | UAE | Emirates ID, date of birth | trade licence number | `AE_KYC_INDIVIDUAL`, `AE_KYB_BUSINESS` |
  | Colombia | cédula (CC or CE) and number, date of birth | NIT with check digit (chamber certificate in Atfinity) | `CO_KYC_INDIVIDUAL`, `CO_KYB_BUSINESS` |

  The workflow codes are this platform's names, to match to each bank's Atfinity set-up.

  **Identity numbers:** the bank keeps no copy. Error messages name the field, never the value, and requests and
  commands print field names only.
  - **Encrypted in transit:** the BFF encrypts each value (AES-256-GCM, `bank.pbp.common.crypto.FieldCipher`, the
    field name authenticated with it) before the onboarding command is written. The outbox table, Kafka, the
    orchestrator and Temporal history only ever hold `enc:v1:…`. The Atfinity adapter decrypts just before calling
    Atfinity, and refuses values in clear.
  - **Idempotency hash:** the request hash in the idempotency store uses keyed fingerprints of the values, so it
    cannot be reversed by trying every 9-digit number.
  - **Keys:** `PBP_FIELD_ENCRYPTION_KEYS` (`kid:base64`, new key first when rotating), from the secret store
    (`pbp-<env>-pbp-field-encryption-keys`; each cloud's Terraform takes `field_encryption_keys`). Without a key,
    sign-up with identity fields is refused with 503, never sent in clear. UK sign-up has no identity fields and
    does not need one. Compose uses a public dev-only key.
  - **Proof:** each market's test bank reads the onboarding topic and fails if the identity number appears there
    in clear.

- **Customer screens:**
  - **Languages:** each pack lists the languages its screens use (`languages()`): English in the UK, US and
    Jamaica; English and Arabic in the UAE (right to left); Spanish then English in Colombia. Customers can switch
    where there are two. The text is in `web/src/shared/i18n`, with the English sentence as its own key, so English
    screens read exactly as written. A test fails if any sentence lacks its Spanish or Arabic version. The Spanish
    and Arabic are drafts, to be reviewed by native speakers before customers see them. Staff screens stay in
    English.
  - **Money:** shown with the pack's `displayDecimals()`; Colombian pesos are whole (`$ 1.234.567`). Amounts are
    still sent with two decimals.
  - **Own account details:** shown in the market's format, from the pack's `ownAccount()` and `PBP_BANK_CODE` (a
    routing number, an IBAN, bank and branch). `/v1/me` and the onboarding result carry them as `identifier`
    outside the UK.
  - **Demo amounts:** scaled to the market's currency.
  - **UK-only features stay UK-only on screen:** Bacs and Direct Debit buttons, the Direct Debits section and the
    name-check messages.

**Still UK-only (other markets refuse these clearly or do not offer them yet):**

- **Name check:** none of the four markets has one yet, so saving a payee skips it and the name-check endpoint
  answers 422.
- **Direct Debits.**

**Cards, credit cards and reconciliation outside the UK:** the market test banks run every module. Amounts are in
the market's currency; credit card repayments and refunds name the bank's own accounts in the market's format; the
offer's minimum payment text uses the market's currency symbol. The tariff numbers (a minimum payment floor of 5,
the late fee, the referral threshold) are still the UK's figures in the market's currency: each client bank and
Thredd set the real ones.

**CI test bank per market:** the `e2e-market` job builds each of `us`, `jm`, `ae` and `co` with its own pack, with
every module, and starts the stack on the simulators. `scripts/smoke-market.sh` then checks, through the BFF:

- the BFF describes that market (code and currency) and lists no name check;
- the market's account check refuses a bad account;
- each of the market's schemes reaches a final status, with the name check skipped. A scheme with opening hours
  may finish as QUEUED, depending on the time of the run;
- a same-bank payment by the market's account details completes, and the payee's balance moves;
- a payee saves by those details, and saving it again keeps one payee;
- an inbound credit arrives by the market's default scheme, with the payer's account on record;
- sign-up without a required identity field is refused, and with them it completes, running the market's Atfinity
  workflow with exactly those fields;
- the market publishes its languages and money decimals, and a new customer's account comes back in the market's
  format, from both the onboarding result and `/v1/me`;
- a debit card tap in the market's currency is approved; the new customer's card puts a hold on, settles, and is
  declined for not enough money;
- a credit card is applied for, offered and opened; a tap on it is approved and a repayment completes;
- a reconciliation run matches every payment and card settlement with Essence.

**Opening hours in CI:** schemes with hours (CHAPS, WIRE, RTGS, UAEFTS, CUD) would otherwise only be seen
QUEUED or COMPLETED depending on when CI runs. The market test banks and UK bank 1 set
`PBP_TEST_SCHEME_OPENS_IN=PT20S`: each such scheme counts as closed and opens 20 seconds later, so every run sees
the payment queue, be released when the scheme opens, and settle. The other UK banks keep real CHAPS hours. The
setting is refused unless `PBP_ENV=local`, so no real environment can turn it on.

The stack must run with the bank code the script expects: US `026009593`, Jamaica `77`, UAE `033`, Colombia
`1001`.

To run it locally:

```bash
PBP_MARKET=us ./gradlew bootJar
PBP_MARKET=us PBP_BANK_CODE=026009593 docker compose -f infra/compose/docker-compose.yml --profile apps up -d --build
PBP_MARKET=us scripts/smoke-market.sh
```

The placeholders in `pbp.market.<code>.*` are still to confirm with each client bank.

## Observability (LLD section 15)

One standard, set once in `libs/platform-common`, so no service wires it itself:

- **Traces**: OpenTelemetry through Micrometer, exported over OTLP to the collector when `OTEL_EXPORTER_OTLP_ENDPOINT` is set. Trace context crosses every hop: HTTP (RestClient), Kafka (producer and listener observations; for the outbox, a `traceparent` column that Debezium copies into a header) and Temporal (OpenTracing interceptors over an OpenTelemetry shim). Every span carries `pbp.correlation_id`, so a correlation ID finds its trace: in Grafana, *Explore → Tempo* `{ span.pbp.correlation_id = "COR-PAY-…" }`.
- **Logs**: `INFO [bff,trace=…,span=…,cid=COR-…] …`. Promtail ships them to Loki; each line links to its trace.
- **Metrics** on `/actuator/prometheus`. The flow metrics are counted from the orchestration tables by `FlowMetricsCollector`, so a payment that silently stops moving still shows: `pbp_payment_transitions_total`, `pbp_payment_completion_seconds`, `pbp_payments_open` and `pbp_payments_oldest_seconds` (time in the current status), `pbp_sagas_*`, `pbp_schedules_*`, `pbp_dd_mandates`. Plus `pbp_ehi_decision_seconds` (the EHI time budget), `pbp_cop_results_total`, `pbp_events_published_total` / `consumed_total`, `pbp_events_delivery_seconds` (outbox to listener), `pbp_recon_*`, HTTP server and vendor-call timers, Temporal SDK metrics and Kafka consumer lag. Labels are codes and statuses only: never customer, payment or correlation IDs.
- **Dashboards** (folder *Sutherland Banking Platform*): Overview, Payments, Cards and EHI, Standing orders and Direct Debits, Onboarding and KYC, Reconciliation, Platform, and Journey SLOs (SBP-O11y: error budget left per journey SLO, burn rate, partner health, money in motion). The same journey board for Google Cloud Monitoring is converted from it into `infra/observability/cloud-dashboards/gcp-journeys.json`, with the same PromQL (Google Managed Prometheus: `observability.googleManagedPrometheus.enabled`). Generated by `make dashboards` from `infra/observability/grafana/generate_dashboards.py`; edit that, not the JSON.
- **Alerts** in `infra/observability/prometheus/alerts.yml` (shown in Grafana under Alerting): EHI over budget or CORE_UNAVAILABLE, payment failure rate, FPS stuck > 5 min, CHAPS stuck or still QUEUED in CHAPS hours, HELD > 48 h, CoP UNAVAILABLE rising, standing order missed, Direct Debit not settled, onboarding stuck, recon exceptions or not run, service down, 5xx, vendor errors, slow event delivery, consumer lag, dead letters, Temporal activity failures. No Alertmanager locally; on OCI, route them from kube-prometheus-stack.
- **Links from the apps**: the web app is built with `VITE_GRAFANA_URL` (compose sets `http://localhost:3001`). The staff portal then shows **Observability ↗** in its top bar, and every correlation ID in the Control Room, plus the journey search result, opens the Overview dashboard filtered to that journey (`/d/pbp-overview?var-cid=…`), whose log lines link to the Tempo trace. The customer app shows the link only in the **Demo controls** band and on a payment's correlation ID. Leave `VITE_GRAFANA_URL` empty for a build real customers use and no link appears. On OCI, set the `GRAFANA_URL` repository variable for `deploy.yml`.
- **OCI**: the same stack from upstream charts (kube-prometheus-stack, Tempo, Loki, OpenTelemetry Collector). `deploy/helm/pbp` adds the PodMonitor, PrometheusRule and dashboard ConfigMaps when `observability.enabled=true`; traces are sampled at 10% (`PBP_TRACE_SAMPLING`). The collector can also export to OCI APM.

## Sign-in (local)

Keycloak (http://localhost:8180, admin / admin) stands in for OCI Identity Domains. Realm `pbp`:

| User | Password | Can do |
| --- | --- | --- |
| priya | priya123 | Customer (linked by `make smoke`) |
| asha | asha123 | Customer (linked when her sign-up completes) |
| aravind | staff123 | Staff portal with the compliance role: clear or confirm reviews, run reconciliation |
| ops | ops123 | Staff portal, view only |

New customers can register on the Keycloak sign-in page and then open an account in the app; the login is
linked to the new bank customer when onboarding completes. Running the BFF from the IDE without Keycloak uses
`pbp.auth.enabled=false` and the development headers `X-Customer-Id` / `X-Staff-User`.

## Simulator rules (for demos)

| To show | Do this |
| --- | --- |
| KYC rejected or referred | Sign up with a name containing "Reject" or "Refer" |
| Scheme rejection | Pay sort code 99-xx-xx |
| Slow, timed-out or failing vendor | Send header `X-Sim-Scenario: slow`, `timeout` or `error` to the simulator |
| Money arriving | Demo bar "Receive £20", or `POST :8090/essence/v1/sim/inbound` |
| Card purchase / settlement | Demo bar "Tap card", or `POST :8090/thredd/v1/sim/card-tap` and `/sim/settle` |
| Sanctions hit | Demo bar "Sanctions hit", or `POST :8090/atfinity/v1/sim/cases/{caseId}/rescreen-hit` |
| Confirmation of Payee outcomes | Same bank: the real holder's name matches; "R Kumar" for Ravi Kumar is a close match; another name is no match. Sort code 98-xx-xx: unavailable. Account 00000000: no match. Other banks match unless listed in the simulator's CoP directory (040004 12345678 Arjun Mehta, 309634 55667788 Northwind Lettings Ltd) |
| High-value approval | Pay £10,000 or more; approve or reject it in the staff portal |
| CHAPS hours | Choose CHAPS: 06:00–17:30 UK time on working days, otherwise QUEUED until the next opening (`CHAPS_OPENS`, `CHAPS_CUT_OFF`, `CHAPS_HOLIDAYS`) |
| Salary by Bacs | Demo bar "Salary (Bacs)", or `POST :8090/essence/v1/sim/bacs/credits` |
| Direct Debits | Demo bar "New Direct Debit" then "Collect Direct Debit", or `POST :8090/essence/v1/sim/dd/mandates` and `/sim/dd/collections` (optional `dueDate`; a collection waits for its due date at `DD_ENTRY_TIME`, 06:00 UK by default and 00:00 in Docker Compose so demos settle at once) |
| Standing order now | "Pay next now" beside a standing order (demo only; signals the schedule's workflow) |
| Credit card decision | The simulated decision engine: a name starting "Decline" → DECLINE (BUREAU_ADVERSE); UNEMPLOYED under £12,000 or an affordable limit under £250 → DECLINE (AFFORDABILITY); a limit over £5,000 or income over £150,000 → REFER to an underwriter; otherwise APPROVE at the lower of the request, 3 × monthly disposable income (income × 0.75 / 12 − housing − other credit) and £15,000. APR 24.9%, 22.9% from £5,000 |
| Credit card statement | Demo bar "Credit statement" (due in 60 s), or `POST :8090/thredd/v1/credit/sim/statement` with `accountId` and optional `dueInSeconds`. Thredd's rules: minimum = the greater of £5 and 1% of the balance plus interest and fees; interest at APR/12 on what was left unpaid from the last statement; a missed minimum gets the bank's £12 late fee (`CREDIT_LATE_FEE`) |

## Layout

```
libs/platform-common      correlation IDs, problem+json errors, event envelope, Kafka publisher
libs/bff-core             who is calling (Caller) and Idempotency-Key handling, shared by the BFF routes
libs/orchestration-core   Temporal task queues, worker registration, HTTP clients and activity rules shared by the sagas
domains/<domain>/orchestration  one module per business domain: onboarding, payments (with schedules and
                          Direct Debits), cards, creditcards, compliance. Each holds that domain's sagas, listeners and
                          controllers and registers its own Temporal workers
domains/<domain>/bff      that domain's BFF routes for the customer app and the Control Room (onboarding, payments,
                          cards, creditcards, compliance, recon)
services/bff              the one entry point for both portals: assembles the domains' routes and adds login, the
                          home screen (/v1/me), live push and the staff queue
services/orchestrator     the one deployable that assembles the domain modules: one Temporal worker per task queue,
                          Flyway migrations, flow metrics. tests/DomainBoundariesTest says which domain may use which
services/mapping-service  master customer ID ↔ Atfinity / Essence / Thredd IDs, audit, mapping-events
services/ehi-responder    POST /ehi/v1/messages: card → customer → status → Essence balance → decision
services/essence-adapter  balance (standard and EHI lanes), same-bank transfer
services/thredd-adapter   card issue (token only, PAN pattern guard)
services/atfinity-adapter open KYC/KYB case
services/recon-service    nightly run records (matching rules in Phase 2)
simulators/vendor-simulator  Essence, Thredd and Atfinity stand-ins; signed webhooks; X-Sim-Scenario
web/                      customer web app and Control Room (React + Vite), served by nginx in Docker; one folder
                          per module in web/src/modules (onboarding, payments, cards, creditcards), shared pieces in
                          web/src/shared
infra/compose             Docker Compose, topic creation, service image
services/credit-adapter   credit bureau and decision engine (vendor not chosen; simulator stand-in)
infra/observability       OpenTelemetry Collector, Prometheus and alert rules, Tempo, Promtail, Grafana dashboards
```

## Conventions (LLD section 1)

- **Correlation ID** `COR-<ONB|PAY|CRD|TXN|CUS|REC>-<12 base32>` on every call (`X-Correlation-ID`), Kafka record (`correlationId` header) and log line (`cid=COR-…`, next to the trace and span IDs). The first service of a journey creates it.
- **IDs** UUID v7. **Money** decimal strings with currency, never floating point. **Time** UTC ISO 8601.
- **Errors** RFC 9457 problem+json with `code`, `correlationId`, `retryable`; codes from LLD section 14.
- **Events** one envelope on every topic, keyed by customer ID.
- **Schemas** one PostgreSQL schema per service (`bff`, `orchestration`, `mapping`, `ehi`, `recon`), migrated by Flyway on start.

## Vendor connectors

Each adapter has one gateway interface and two connectors, chosen by `vendor.<name>.mode`:
`simulator` (default) calls the vendor simulator; `sandbox` is the real vendor connector. The sandbox
connectors fail with a clear `VND-UNAVAIL-001` until each vendor's API specification arrives; then only
that class is written. Nothing outside the adapter changes.

## Shortcuts still open (closed in later phases)

- Events are published directly to Kafka inside the request; the transactional outbox with Debezium replaces this in Phase 2. The `outbox` and `inbox` tables already exist.
- The BFF takes the customer from an `X-Customer-Id` header; Identity Domains login replaces it.
- Webhooks are verified and published directly by the adapters (no database); consumers rely on idempotent IDs rather than the inbox table.
- The BFF validates token signatures against Keycloak's keys but not the issuer, because the browser and the containers reach Keycloak by different host names locally.
- Vendor field names are placeholders until each vendor's API specification is received.

## Corrections to the LLD found while building

- Terraform is in `infra/terraform/oci`, with `azure`, `aws` and `gcp` beside it (the LLD names `infra/terraform`).
- GCP has one UK region (London), so a GCP deployment has no in-country standby region; zones inside London cover a zone failure (`docs/runbooks/04-gcp.md`, section 12).

- OCI Streaming keeps messages for at most 7 days, so the LLD's 30-day retention for event topics is set to 7 days; longer history comes from the archive bucket and the database.
- Identity Domains carries roles as group names in the `groups` claim; create groups `staff` and `compliance`. Keycloak locally uses realm roles.

- **Partitioned tables need the partition column in every unique key.** PostgreSQL rejects `payment_id UUID PRIMARY KEY` on a table partitioned by `created_at`. `payment` uses `PRIMARY KEY (payment_id, created_at)` and `UNIQUE (idempotency_key, created_at)`; the orchestrator always passes the command's `initiatedAt` as `created_at`, so retries stay idempotent. The LLD DDL should be updated to match.
- The LLD calls the correlation suffix base32, but its example `COR-PAY-7K2M9QXA4B1D` contains `9` and `1`. New IDs use base32; validation accepts `A-Z0-9` so both forms work.
- **Tables without a primary key need a replica identity.** The Debezium publication covers all tables, and PostgreSQL then refuses UPDATE or DELETE on a published table with no replica identity. `recon_match` and `recon_exception` partitions use `REPLICA IDENTITY FULL` (recon `V2__replica_identity.sql`); pg_partman's monthly partitions in OCI need the same.
- **More UK payment types (not in the LLD yet).** Added `payment_schedule` and `dd_mandate` tables and `cop_result`, `fee`, `schedule_id` columns on `payment` (orchestration `V3__uk_payment_types.sql`); payment type `DIRECT_DEBIT`; statuses `QUEUED`, `PRESENTED`, `REFUNDED`; endpoints `/v1/payees`, `/v1/schedules`, `/v1/direct-debits`, `/v1/staff/payments/{id}/decision`; commands `schedule.*` and `directdebit.*` on `payment-commands`; events `directdebit.*` and `schedule.*` on `payment-events`; error code `PAY-DD-002`. The HLD and LLD have been updated to match.
- **The orchestrator chooses FPS or CHAPS**, not Finastra: the customer picks CHAPS for large same-day payments, and the bank's CHAPS hours, fee and limits are its tariff. The LLD said Finastra routes to the scheme.
- **Confirmation of Payee is checked twice**: the app checks before the customer pays, and the payment saga checks again, so a client cannot skip it by sending `copResult: MATCH`. UNAVAILABLE goes ahead (bank policy left open in the LLD).
- `mapping_audit` is listed in the table set but had no DDL; it is defined in `services/mapping-service/src/main/resources/db/migration/V1__mapping_schema.sql`.
- **Observability as built differs from LLD section 15** (the LLD now has an "As built" part). Metric names follow Micrometer (`pbp_*`, `http_*_requests_seconds`) instead of the planned `ehi_decision_latency_ms` and friends; logs are plain text with trace and correlation IDs rather than JSON. Every outbox table has a `traceparent` column, and the Debezium connector copies `traceparent` and `created_at` into the Kafka headers `traceparent` and `occurredAt`. The orchestration schema adds `flow_metrics_watermark` (orchestration `V5__flow_metrics_watermark.sql`), so replicas count each status change once. The LLD's log format `[COR-…]` becomes `[service,trace=…,span=…,cid=COR-…]`.
- **Credit cards (added to the LLD in this change).** Tables `credit_application`, `credit_account`, `credit_statement`, `credit_repayment` (orchestration `V6__credit_cards.sql`); `auth_log.product` (ehi `V4__auth_log_product.sql`) so Essence reconciliation reads debit cards only; mapping entity type `CREDIT_ACCOUNT` (system THREDD), the parent of a credit card's `CARD` ref; card cache field `product`; commands `creditcard.apply|accept|repay|withdraw` on `card-commands`; events `creditcard.*` on `card-events`; new service `credit-adapter`; error codes `CARD-CREDIT-001` (over the limit), `-002` (account not open), `-003` (balance outstanding), `-005` (application not referred) and decline reason `CREDIT_LIMIT_EXCEEDED`. A credit card's daily spending control defaults to £5,000; its limit is Thredd's.
- **Credit card reconciliation against Thredd is not built.** Credit card presentments post to Thredd, not Essence, so the CARDS run leaves them out; repayments move money inside Essence under one reference and net to zero there.
- **The LLD is UK-only; the platform now has market packs** (`docs/design/market-packs.md`). UK rules moved into `markets/uk` in Stage 1 with no change in behaviour (steps 1 to 7; step 8 after a release). The US, Jamaica, UAE and Colombia packs are built and tested on simulators (upcoming); the LLD v2.1 has a section on them.
