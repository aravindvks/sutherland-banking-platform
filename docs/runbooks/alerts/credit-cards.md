# Credit cards

Credit card applications go through `credit-adapter` to the decision engine; referrals wait for an underwriter
in the Control Room; accounts, statements and repayments are with the card processor (`thredd-adapter`).

## CreditReferralWaiting

**Means:** a credit card application has waited over 48 hours for an underwriter. It expires at 5 days.

**Act:** ask the bank's underwriting team to decide it in the Control Room's underwriting panel.

**Escalate:** the bank's credit operations lead.

## CreditDecisionStuck

**Means:** a credit card application has had no decision for over 10 minutes. The decision engine normally
answers in seconds.

**Check:** `credit-adapter` calls to the decision engine (Credit cards dashboard); the application's workflow in
Temporal UI; VendorErrorRateHigh for `credit-adapter`.

**Act:** fix the decision engine path; the workflow retries. If the engine is down for long, tell the bank's
credit operations: applications wait, they are not declined.

**Escalate:** platform on-call lead; the decision engine's provider.

## CreditRepaymentsFailing

**Means:** more than 3 credit card repayments failed or were refunded in the last hour.

**Check:** Credit cards dashboard, repayments by status; the failing repayments' traces: the core (moving the
money) or the card processor (applying it to the card account).

**Act:** fix the failing partner path. A repayment that took money but was not applied must be put right with
the bank's card operations; do not repost it by hand.

**Escalate:** the bank's card operations.

## CreditArrearsRising

**Means:** more than 10 credit card minimum payments were missed today.

**Check:** whether the statements were produced and the customers' direct debits or reminders went out; a jump
after a statement run can be a technical miss, not customer behaviour.

**Act:** report to the bank's collections team; if a technical step was missed (statements or collections not
run), fix that first.

**Escalate:** the bank's collections and forbearance team.
