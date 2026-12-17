# Payment schemes outside the UK

These alerts cover the schemes of other markets (market packs). Each market pack publishes its schemes'
opening hours and holidays as `pbp_scheme_window_open{scheme, instant}`, so these alerts only fire when the
scheme is open. The UK's schemes have their own alerts in payments.md.

## InstantSchemePaymentStuck

**Means:** a payment on an instant scheme has been in one status for over 5 minutes while the scheme is open.
Labels: `type` (the scheme), `status`.

**Check and act:** as FasterPaymentStuck in payments.md: the workflow fails a payment on its own when a partner
does not answer, so a payment stuck this long means the workflow is not moving (outbox, consumer or Temporal
workers).

**Escalate:** platform on-call lead; the scheme operator or the bank's scheme sponsor.

## SchemePaymentStuck

**Means:** a payment on a non-instant scheme has been in one status for over an hour while the scheme is open.

**Check and act:** as above.

**Escalate:** the bank's payments operations.

## SchemeQueuedWhileWindowOpen

**Means:** payments on a scheme have been QUEUED for over 15 minutes although the market pack says the scheme
is open.

**Check:** that the market pack's calendar is right for today (a holiday it does not know about); in Temporal
UI, the queued payment's timer and when it fires; that the orchestrator's workers are running.

**Act:** workers down: restart the orchestrator. Wrong calendar: correct the market pack (a reviewed change);
payments already queued wait for their timer, so tell the bank's payments operations.

**Escalate:** platform on-call lead.
