# Onboarding and compliance

Onboarding runs as a saga in the orchestrator: identity and KYC through `atfinity-adapter`, the customer and
account in the core through `essence-adapter`, and a card through `thredd-adapter` when cards are on. A sanctions
match starts a freeze saga that waits for a compliance decision.

## IdentityEncryptionFailing

**Means:** sign-up is failing because identity numbers could not be encrypted (no key) or decrypted (the BFF
and the Atfinity adapter hold different keys, for example a half-finished key rotation). Every sign-up that
carries an identity number fails; values are never sent in clear. Labels: `application`, `reason`.

**Check**
- `reason` and `application` on the alert: which service, encrypt or decrypt.
- That `PBP_FIELD_ENCRYPTION_KEYS` in the BFF and in `atfinity-adapter` come from the same secret
  (`pbp-<env>-pbp-field-encryption-keys`) and both pods restarted after the last change.

**Act**
- Missing key: restore the secret from the secret store and restart the BFF and `atfinity-adapter`.
- Rotation: the new key goes first and the old key stays in the list until nothing encrypted with it is still in
  flight. Put the old key back in the list on both services, restart both, then finish the rotation properly.

**Escalate:** platform on-call lead and the bank's security team (key management).

## OnboardingStuck

**Means:** an onboarding has been at one step for over an hour. Label: `step`. The customer is waiting.

**Check**
- Onboarding and KYC dashboard: open sagas by step.
- Temporal UI, the onboarding's workflow (ID is the correlation ID `COR-ONB-…`): which activity is retrying and
  its error. A KYC step waiting for Atfinity's webhook is normal for a few minutes, not an hour.
- Vendor health for the partner at that step (platform.md, VendorErrorRateHigh).

**Act:** fix the partner path; the saga retries. If Atfinity's case is waiting for a person (a manual KYC
review), tell the bank's onboarding team.

**Escalate:** platform on-call lead; the KYC partner's support desk.

## ComplianceSagaStuck

**Means:** a sanctions freeze saga has been at one step for over 4 hours. Usually it is waiting for a compliance
officer to clear or confirm the match; the customer's account and cards stay frozen meanwhile.

**Act:** ask the bank's compliance team to decide the case in the Control Room review queue. If the decision was
made and the saga did not move, check its workflow in Temporal UI.

**Escalate:** the bank's compliance team lead.
