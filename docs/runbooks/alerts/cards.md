# Card authorisation (EHI)

The card processor sends each card authorisation to `ehi-responder`, which must answer within the processor's
time limit. It checks the card, places a hold in the core banking system through `essence-adapter` and replies.
If it cannot answer in time, the processor stands in and decides on its own rules.

## EhiOverTimeBudget

**Means:** the 99th-percentile time to answer an authorisation has been over 2 s for 5 minutes. 2 s is a
placeholder for the processor's real limit (DECISION). Slow answers lead to stand-in decisions and declines at
the till.

**Check**
- Cards and EHI dashboard: decision time by type, and the "Essence hold and capture p95" panel.
- Traces: `{ resource.service.name = "ehi-responder" && duration > 1s }`; the long span is usually the hold call
  to the core.
- `ehi-responder` CPU and pod restarts; its cache hit rate in the logs.

**Likely causes:** the core banking system slow on holds; `ehi-responder` short of CPU or replicas; the
database slow; network between the processor and the bank.

**Act**
- If the core is slow, follow VendorErrorRateHigh in platform.md and open a priority case with the core
  banking partner.
- If `ehi-responder` is saturated, scale it out: `kubectl -n <namespace> scale deploy/ehi-responder --replicas=<n>`.

**Escalate:** platform on-call lead; the card processor if the delay is on their side of the connection.

## EhiCoreUnavailable

**Means:** authorisations are being declined with `CORE_UNAVAILABLE`: the core banking system or the card
lookup did not answer. Every affected customer's card is declined.

**Check**
- Cards and EHI dashboard: declines by reason.
- `essence-adapter` health and its calls to the core (Platform dashboard, Vendors row).
- The mapping service (card token to account): `kubectl -n <namespace> logs deploy/mapping-service --since=15m`.

**Act**
- Restore the core path first: restart a failing `essence-adapter` or `mapping-service` pod; if the core itself is
  down, open a priority-1 case with the core banking partner.
- Tell the bank's card operations: customers are being declined.

**Escalate:** platform on-call lead and the core banking partner immediately.

## EhiDeclineRateHigh

**Means:** more than 30% of card authorisations were declined over 15 minutes. A ticket, because many
declines are correct (no funds, card blocked), but a jump usually has one cause.

**Check:** Cards and EHI dashboard, declines by reason. One reason dominating points at the cause:
`INSUFFICIENT_FUNDS` across many customers (a balance feed problem), `CARD_BLOCKED` or `CHANNEL_BLOCKED`
(a bulk block or card-control change), `CUSTOMER_FROZEN` (a compliance freeze), `CREDIT_LIMIT_EXCEEDED`, or
`CORE_UNAVAILABLE` (see above).

**Act:** if it is one technical reason, fix that; if it is customer behaviour (a fraud attack on cards), tell
the bank's fraud team.

**Escalate:** the bank's card operations and fraud team.
