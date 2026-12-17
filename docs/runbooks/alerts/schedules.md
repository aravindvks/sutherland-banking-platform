# Standing orders and Direct Debits

## StandingOrderMissed

**Means:** one or more standing orders or scheduled payments due today have not paid, 06:30 UK time being the
grace point. Label: `kind`. Customers' bills may go unpaid.

Each standing order or future-dated payment is its own Temporal workflow (`schedule-<scheduleId>`). It sleeps
until the due date at 06:00 UK time, then runs an ordinary payment as a child workflow. A run that fails for a
business reason (not enough money) is recorded and the standing order carries on.

**Check**
- Standing orders and Direct Debits dashboard: overdue schedules by kind.
- Temporal UI, workflow `schedule-<scheduleId>`: did the timer fire, and what did the child payment do?
- If many schedules missed at once, the orchestrator's workers were probably not running at 06:00
  (TemporalActivityFailures, ServiceDown).

**Act**
- Workers down: restart the orchestrator; the timers that fired are picked up and the payments run.
- Child payments failed technically: fix the cause (payments.md), then agree with the bank's payments
  operations whether to make the missed payments now or contact customers. Do not pay them by hand while the
  workflow may still run them.

**Escalate:** platform on-call lead; the bank's payments operations.

## DirectDebitNotSettled

**Means:** a Direct Debit collection has been PRESENTED for over 4 days, past the Bacs cycle. It should have
been paid or returned.

**Check:** the collection's workflow in Temporal UI; whether the Bacs settlement or ARUDD (returns) file for
that cycle arrived and was processed (orchestrator logs).

**Act:** if a file is missing, ask the Bacs bureau or the bank's payments operations for it. Do not settle the
collection by hand.

**Escalate:** the bank's payments operations.

## DirectDebitReturnsHigh

**Means:** more than 10 Direct Debits were returned (ARUDD) in the last day.

**Check:** the return reasons: many "instruction cancelled" or "no account" returns from one originator usually
means a mandate problem on the originator's side.

**Act:** report to the bank's payments operations with the reasons; it is usually a business follow-up, not a
technical fault.

**Escalate:** the bank's payments operations.
