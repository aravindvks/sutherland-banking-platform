# Reconciliation

`recon-service` proves payments, fees, Bacs credits, Direct Debits and card settlements against the postings
in the core banking system. It runs nightly at 02:00 UTC for the previous day; staff with the compliance role
can also run it on demand from the Control Room.

## ReconExceptionsOpen

**Means:** reconciliation exceptions of one type have been open for over 30 minutes. Label: `type`. Money
moved in one place and not the other, or moved twice.

**Check:** Reconciliation dashboard: exceptions by type and queue. Each exception names the payment or
settlement; follow it by its correlation ID.

**Act:** the bank's reconciliation team works the exceptions in the Control Room. If many appeared at once, look
for a technical cause first (a failed posting, a duplicate event, a partner file loaded twice).

**Escalate:** the bank's finance operations.

## ReconNotRun

**Means:** a reconciliation source has not run for over 26 hours. Label: `source`. Breaks would go unnoticed.

**Check:** `recon-service` pod and logs; whether its input (the core's postings, the card processor's settlement
file) arrived.

**Act:** fix the cause and run it again from the Control Room (compliance role).

**Escalate:** the bank's finance operations; the partner if its file is missing.
