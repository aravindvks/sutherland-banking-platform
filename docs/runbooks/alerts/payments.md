# UK payments

Payments are started by the BFF, written to the outbox, carried by Kafka to the orchestrator, and run as
Temporal workflows that call the core banking system (`essence-adapter`) and the scheme. Status moves
INITIATED → CHECKS_PASSED → SUBMITTED → ACCEPTED → COMPLETED, or to HELD, QUEUED, REJECTED or FAILED.

## PaymentFailureRateHigh

**Means:** more than 10% of one payment type's payments failed or were rejected over 15 minutes. Label: `type`.

**Check**
- Payments dashboard: transitions by status and type. FAILED is technical; REJECTED is a business decision
  (limits, compliance, the scheme).
- Error traces: `{ span.pbp.journey = "PAY" && status = error }`.
- If REJECTED: the rejection reasons in the orchestrator logs (`{service="orchestrator"} |= "REJECTED"`).

**Likely causes:** the core or the scheme failing (FAILED); a limit or compliance rule change (REJECTED);
a bad release.

**Act:** technical failures: follow VendorErrorRateHigh or roll back a recent release. Rejections: confirm with
the bank whether the rule change was intended.

**Escalate:** platform on-call lead; the bank's payments operations for rejections.

## FasterPaymentStuck

**Means:** a Faster Payment or internal transfer has been in one status (INITIATED, CHECKS_PASSED, SUBMITTED or
ACCEPTED) for over 5 minutes. Labels: `type`, `status`.

The payment workflow never waits that long on a partner: it fails a payment after 8 attempts to submit it, and
after 2 minutes without a scheme status. So a payment stuck for 5 minutes means **the workflow itself is not
moving**, not that a partner is slow.

**Check**
- INITIATED: the command did not reach the orchestrator, or its workflow did not start. Check the outbox
  connector (`curl <connect>/connectors/pbp-outbox/status`), consumer lag on the payments topic
  (Platform dashboard) and the orchestrator logs for the correlation ID.
- Any later status: the Temporal workers are not running the workflow. In Temporal UI open the workflow (its ID
  is the correlation ID): a pending workflow task or activity with no worker picking it up. On the Platform
  dashboard, "Workflow task schedule-to-start" rises when workers cannot keep up.
- Orchestrator pods: running, not restarting, connected to Temporal.

**Act**
- Connector FAILED: restart it (README, outbox relay); the events are still in the outbox and flow again.
- Workers down or disconnected: restart the orchestrator: `kubectl -n <namespace> rollout restart deploy/orchestrator`.
  Workflows carry on from where they stopped; nothing is lost.
- Never post the payment by hand in the core: the workflow would post it again.

**Escalate:** platform on-call lead; the Temporal service owner if Temporal itself is unhealthy.

## ChapsPaymentStuck

**Means:** a CHAPS payment has been in one status for over an hour. CHAPS is same-day and high value.

**Check and act:** as FasterPaymentStuck: past an hour the workflow is not moving. CHAPS cut-off matters: if the
window closes before it completes, tell the bank's payments operations so they can contact the customer.

**Escalate:** the bank's payments operations, early.

## ChapsQueuedWhileWindowOpen

**Means:** CHAPS payments have been QUEUED for over 15 minutes on a weekday between 07:00 and 16:00 UTC, when
CHAPS is open. A payment queued outside CHAPS hours waits on a timer set for the next opening, taken from the
market pack's hours and calendar. UK bank holidays are not known to this rule, so on a bank holiday this can be
a false alarm.

**Check**
- Whether today is a bank holiday.
- Temporal UI, the payment's workflow: the pending timer and when it fires. A timer set for a later day means the
  calendar treated today as closed.
- Orchestrator workers running (a timer that fired with no worker to pick it up looks the same).

**Act**
- Workers down: restart the orchestrator; the payments then go out.
- Wrong calendar: correct the market pack's calendar (a reviewed change) and tell the bank's payments operations,
  who decide whether the customer needs a call; the payments already queued wait for their timer.

**Escalate:** platform on-call lead; the bank's payments operations.

## PaymentHeldForReview

**Means:** a payment over the review threshold has been HELD for staff approval for over 48 hours. It is
rejected automatically at 72 hours.

**Act:** ask the bank's payments operations to approve or reject it in the Control Room (held payments). Not a
technical fault.

**Escalate:** the bank's payments operations team lead.

## InboundPaymentFlagged

**Means:** an incoming payment has been FLAGGED (for example by a sanctions or fraud check) for over 4 hours.

**Act:** ask the bank's compliance team to clear or confirm it in the Control Room review queue.

**Escalate:** the bank's compliance team lead.

## CopUnavailableRising

**Means:** more than 20% of Confirmation of Payee checks came back UNAVAILABLE over 30 minutes. By the bank's
current policy those payments go ahead without a name check; whether to keep paying or block them during an
outage is a DECISION for the bank.

**Check:** Payments dashboard, CoP results; the CoP partner's status page; vendor error rates.

**Act:** open a case with the CoP provider; tell the bank's payments operations so they can decide whether to
warn customers.

**Escalate:** the bank's payments operations.
