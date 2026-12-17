# Platform

## ServiceDown

**Means:** Prometheus has not been able to scrape a service for 2 minutes. Label: `service`.

**Check:** `kubectl -n <namespace> get pods -l app.kubernetes.io/name=<service>`: CrashLoopBackOff, OOMKilled,
Pending? `kubectl -n <namespace> describe pod <pod>` and its logs from the last run (`--previous`).

**Act:** a bad release: roll it back (`kubectl -n <namespace> rollout undo deploy/<service>`). Out of memory:
raise the limit in the Helm values. Pending: cluster capacity. The database or Kafka unreachable: those first.

**Escalate:** platform on-call lead.

## ServiceErrorRateHigh

**Means:** more than 5% of a service's requests failed with 5xx over 5 minutes. Label: `application`.

**Check:** Platform dashboard, 5xx ratio and p95 by endpoint; error traces for that service; its logs at
ERROR level (Loki: `{service="<service>", level="ERROR"}`).

**Act:** roll back a recent release; otherwise fix what the errors name (a dependency, the database, a partner).

**Escalate:** platform on-call lead.

## VendorErrorRateHigh

**Means:** more than 5% of an adapter's calls to its partner failed (server error or no answer) over 5 minutes.
Labels: `application` (the adapter), `client_name` (the partner).

**Check**
- Journey SLOs dashboard, Partner health row; Platform dashboard, Vendors row.
- The partner's status page.
- Error traces: `{ resource.service.name = "<adapter>" && status = error }`. Timeouts point at the network or the
  partner's load; 5xx at the partner.

**Act**
- Open a case with the partner, with the times, the endpoint and a few request IDs from the traces.
- Check our egress (NAT, firewall, certificates) if every call fails at once.
- Tell the bank which journeys depend on that partner (the SLO alerts will say if customers are affected).

**Escalate:** the partner's support desk; platform on-call lead.

## EventDeliverySlow

**Means:** the 95th-percentile time from writing an event to the outbox to its listener receiving it has been
over 10 s for 5 minutes. Label: `topic`. Payments, onboarding and card events are delayed.

**Check:** the outbox connector's status (`curl <connect>/connectors/pbp-outbox/status`); Kafka Connect's logs;
Kafka health; consumer lag (ConsumerLagHigh).

**Act:** connector FAILED: restart it; the outbox keeps every event, so nothing is lost. Kafka unhealthy: that
first.

**Escalate:** platform on-call lead.

## ConsumerLagHigh

**Means:** a consumer group has been more than 100 messages behind on a topic for 10 minutes. Labels:
`consumergroup`, `topic`.

**Check:** the consuming service's pods (running, how many), its listener time on the Platform dashboard, its
errors (a message failing and retrying holds up the partition).

**Act:** scale the consumer out if it is simply behind; if one message fails repeatedly, it goes to the
dead-letter topic after its retries (DeadLetterReceived).

**Escalate:** platform on-call lead.

## DeadLetterReceived

**Means:** messages arrived on a dead-letter topic (`.DLT`): they failed every retry and were set aside. Each one
is a step of a customer journey that did not happen. Label: `topic`.

**Check:** read the messages on the topic (their headers carry the exception); find each journey by its
correlation ID.

**Act:** replay is not built yet. Fix the cause, then with the service owner decide for each message how to
complete its journey, and record what was done. Do not delete the topic's messages.

**Escalate:** the service owner of the consuming service.

## TemporalActivityFailures

**Means:** Temporal activities have been failing at more than 0.1 per second for 10 minutes. Retries hide most
of these from customers, but something is failing repeatedly.

**Check:** Platform dashboard, activity failures by activity type; the failing activity's error in Temporal UI.
The activity type names the partner call.

**Act:** usually a partner or the database: follow VendorErrorRateHigh. If it keeps up, SLO alerts follow.

**Escalate:** platform on-call lead.
