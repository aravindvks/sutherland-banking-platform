#!/usr/bin/env bash
# End-to-end smoke test for a market other than the UK (docs/design/market-packs.md, Stage 2), on the simulators.
# Needs the stack built and started with the same market:
#   PBP_MARKET=us ./gradlew bootJar && PBP_MARKET=us PBP_BANK_CODE=026009593 docker compose ... up -d
#   PBP_MARKET=us scripts/smoke-market.sh
# Checks that the BFF describes the market, that the market's account check refuses a bad account, that each of the
# market's payment schemes goes from the BFF through Kafka, Temporal, the Essence adapter and the simulator to a final
# status with no payee name check, that a same-bank payment by the market's account details moves the money, that a
# payee saves by those details, and that an inbound credit arrives by the market's scheme. UK banks use scripts/smoke.sh.
set -Eeuo pipefail
trap 'rc=$?; printf "  \033[31mFAIL\033[0m line %s exited %s: %s\n" "$LINENO" "$rc" "$BASH_COMMAND" >&2' ERR

HERE=$(cd "$(dirname "$0")" && pwd)
MARKET=${PBP_MARKET:-}
[ -n "$MARKET" ] && [ "$MARKET" != uk ] || { echo "Set PBP_MARKET to a market other than uk (us, jm, ae, co)"; exit 2; }

DOMAIN=setup
. "$HERE/smoke/lib.sh"
DOMAIN=$MARKET

# Per market: currency, a valid payee account, an invalid one, and each scheme to try with what the customer picks
# (empty: the router's default) and the statuses that count as done. A scheme with opening hours may be QUEUED,
# depending on the time of the run; that is the queue working, not a failure.
case "$MARKET" in
  us)
    CUR=USD
    GOOD='{"scheme":"US_ABA","fields":{"routingNumber":"021000021","accountNumber":"000123456789","accountType":"CHECKING"}}'
    BAD='{"scheme":"US_ABA","fields":{"routingNumber":"021000022","accountNumber":"000123456789","accountType":"CHECKING"}}'
    TRIES="RTP:-:COMPLETED ACH:ACH:COMPLETED WIRE:WIRE:COMPLETED|QUEUED"
    LANGS='"en-US"'; DECIMALS=2
    OWN_BANK=026009593; INBOUND=RTP; KYC=US_CIP_INDIVIDUAL; MISSING=taxId; SECRET=123-45-6789
    ID='{"taxId":"123-45-6789","dateOfBirth":"1990-04-01","addressLine1":"1 Main St","city":"Albany","state":"NY","zipCode":"12207"}'
    ID_BAD='{"dateOfBirth":"1990-04-01","addressLine1":"1 Main St","city":"Albany","state":"NY","zipCode":"12207"}'
    RAVI='{"scheme":"US_ABA","fields":{"routingNumber":"026009593","accountNumber":"41550198","accountType":"CHECKING"}}' ;;
  jm)
    CUR=JMD
    GOOD='{"scheme":"JM_ACCOUNT","fields":{"bankCode":"12","branchCode":"10101","accountNumber":"123456789"}}'
    BAD='{"scheme":"JM_ACCOUNT","fields":{"bankCode":"12","branchCode":"10101","accountNumber":"12"}}'
    TRIES="ACH:-:COMPLETED RTGS:RTGS:COMPLETED|QUEUED"
    LANGS='"en-JM"'; DECIMALS=2
    OWN_BANK=77; INBOUND=ACH; KYC=JM_KYC_INDIVIDUAL; MISSING=trn; SECRET=123-456-789
    ID='{"trn":"123-456-789","idType":"PASSPORT","idNumber":"A1234567","dateOfBirth":"1990-04-01"}'
    ID_BAD='{"idType":"PASSPORT","idNumber":"A1234567","dateOfBirth":"1990-04-01"}'
    RAVI='{"scheme":"JM_ACCOUNT","fields":{"bankCode":"77","branchCode":"1","accountNumber":"41550198"}}' ;;
  ae)
    CUR=AED
    GOOD='{"scheme":"IBAN","fields":{"iban":"AE420260001015333439101"}}'
    BAD='{"scheme":"IBAN","fields":{"iban":"AE430260001015333439101"}}'
    TRIES="AANI:-:COMPLETED UAEFTS:UAEFTS:COMPLETED|QUEUED"
    LANGS='"en-AE","ar-AE"'; DECIMALS=2
    OWN_BANK=033; INBOUND=AANI; KYC=AE_KYC_INDIVIDUAL; MISSING=emiratesId; SECRET=784-1990-1234567-1
    ID='{"emiratesId":"784-1990-1234567-1","dateOfBirth":"1990-04-01"}'
    ID_BAD='{"dateOfBirth":"1990-04-01"}'
    RAVI='{"scheme":"IBAN","fields":{"iban":"AE110330000000041550198"}}' ;;
  co)
    CUR=COP
    GOOD='{"scheme":"CO_ACCOUNT","fields":{"bankCode":"1007","accountNumber":"123456789","accountType":"SAVINGS"}}'
    BAD='{"scheme":"CO_ACCOUNT","fields":{"bankCode":"1007","accountNumber":"123456789","accountType":"AHORROS"}}'
    TRIES="BREB:-:COMPLETED ACH:ACH:COMPLETED CUD:CUD:COMPLETED|QUEUED"
    LANGS='"es-CO","en-US"'; DECIMALS=0
    OWN_BANK=1001; INBOUND=BREB; KYC=CO_KYC_INDIVIDUAL; MISSING=documentNumber; SECRET=1023456789
    ID='{"documentType":"CC","documentNumber":"1023456789","dateOfBirth":"1990-04-01"}'
    ID_BAD='{"documentType":"CC","dateOfBirth":"1990-04-01"}'
    RAVI='{"scheme":"CO_ACCOUNT","fields":{"bankCode":"1001","accountNumber":"41550198","accountType":"SAVINGS"}}' ;;
  *) echo "No smoke test for market '$MARKET'"; exit 2 ;;
esac
# Ravi's account details above use this bank's code; the stack must run with the same one.
[ "${PBP_BANK_CODE:-}" = "$OWN_BANK" ] || { echo "Run the $MARKET stack with PBP_BANK_CODE=$OWN_BANK (got '${PBP_BANK_CODE:-}')"; exit 2; }

# Priya's login and money first: every BFF call, /v1/market included, needs a signed-in customer.
fx_priya

step "The BFF describes the $MARKET market"
m=$(curl -sf "$BFF/v1/market" -H "$PRIYA_H")
# Scheme codes are also "code" fields (upper case), so look for the market's own entries rather than the first one.
echo "$m" | grep -q "\"code\":\"$MARKET\"" && echo "$m" | grep -q "\"currency\":\"$CUR\"" \
  && pass "GET /v1/market: $MARKET, $CUR" || fail "Expected $MARKET and $CUR, got $m"
echo "$m" | grep -q "\"languages\":\[$LANGS\]" && echo "$m" | grep -q "\"displayDecimals\":$DECIMALS" \
  && pass "Screens in $(echo "$LANGS" | tr -d '"'), money shown with $DECIMALS decimals" \
  || fail "Expected languages [$LANGS] and $DECIMALS decimals, got $m"
echo "$m" | grep -q '"nameCheck"' && fail "The $MARKET pack has no name check, but /v1/market lists one" \
  || pass "No payee name check in this market"


step "The market's account check refuses a bad payee account"
code=$(curl -s -o /tmp/bad.json -w '%{http_code}' -X POST "$BFF/v1/payments" -H 'Content-Type: application/json' \
  -H "Idempotency-Key: $(uuid)" -H "$PRIYA_H" \
  -d "{\"debtorAccount\":\"ACC-5501\",\"creditor\":{\"name\":\"Pat Lee\",\"account\":$BAD},\"amount\":{\"value\":\"5.00\",\"currency\":\"$CUR\"},\"remittanceInfo\":\"Bad account\"}")
[ "$code" = 400 ] && pass "Refused with 400: $(head -c 300 /tmp/bad.json)" || fail "Expected 400, got $code: $(cat /tmp/bad.json)"

for t in $TRIES; do
  want=${t%%:*}; rest=${t#*:}; chosen=${rest%%:*}; done_when=${rest#*:}
  [ "$chosen" = - ] && sch="" || sch=",\"scheme\":\"$chosen\""
  step "A ${want} payment from the BFF to a final status"
  id=$(pay "{\"debtorAccount\":\"ACC-5501\",\"creditor\":{\"name\":\"Pat Lee\",\"account\":$GOOD},\"amount\":{\"value\":\"10.00\",\"currency\":\"$CUR\"},\"remittanceInfo\":\"Smoke $want\"$sch}")
  [ -n "$id" ] || fail "The BFF did not accept the $want payment"
  p=$(wait_payment "$id" "$done_when|REJECTED|FAILED" 40)
  st=$(pstatus "$id")
  echo "$st" | grep -qE "^($done_when)$" || fail "$want payment $id ended $st: $(echo "$p" | head -c 900)"
  type=$(echo "$p" | field paymentType)
  [ "$type" = "$want" ] || fail "Expected scheme $want, the payment went by $type: $(echo "$p" | head -c 600)"
  echo "$p" | grep -q 'No payee name check in this market' || fail "The payment history does not show the name check skipped"
  pass "$want payment $id is $st (scheme $type, name check skipped)"
done

step "Same-bank payment: Priya pays Ravi by his $MARKET account details (no sort code)"
before=$(curl -sf "$SIM/essence/v1/accounts/ACC-5510/balance" | field available)
id=$(pay "{\"debtorAccount\":\"ACC-5501\",\"creditor\":{\"name\":\"Ravi Kumar\",\"account\":$RAVI},\"amount\":{\"value\":\"10.00\",\"currency\":\"$CUR\"},\"remittanceInfo\":\"Same bank\"}")
[ -n "$id" ] || fail "The BFF did not accept the same-bank payment"
p=$(wait_payment "$id" "COMPLETED|REJECTED|FAILED" 40)
[ "$(pstatus "$id")" = COMPLETED ] && [ "$(echo "$p" | field paymentType)" = INTERNAL ] \
  || fail "Expected an INTERNAL payment COMPLETED, got: $(echo "$p" | head -c 900)"
after=$(curl -sf "$SIM/essence/v1/accounts/ACC-5510/balance" | field available)
expected=$(awk "BEGIN { printf \"%.2f\", $before + 10 }")
[ "$after" = "$expected" ] && pass "INTERNAL payment $id COMPLETED; Ravi's balance $before → $after" \
  || fail "Ravi's balance is $after, expected $expected"

step "Saved payee by the market's account details, saved twice as one payee"
payee() { curl -sf -X POST "$BFF/v1/payees" -H 'Content-Type: application/json' -H "$PRIYA_H" \
  -d "{\"name\":\"$1\",\"reference\":\"Rent\",\"account\":$GOOD}"; }
P1=$(payee "Pat Lee" | field payeeId); P2=$(payee "Pat Lee (landlord)" | field payeeId)
[ -n "$P1" ] && [ "$P1" = "$P2" ] && pass "Payee $P1 saved, and saved again under a new name as the same payee" \
  || fail "Expected one payee, got $P1 and $P2"
list=$(curl -sf "$BFF/v1/payees" -H "$PRIYA_H")
echo "$list" | grep -q "\"payeeId\":\"$P1\"" && echo "$list" | grep -q 'Pat Lee (landlord)' \
  && pass "Payee list shows it with the new name" || fail "Payee $P1 not in the list: $(echo "$list" | head -c 600)"
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BFF/v1/payees/confirm" -H 'Content-Type: application/json' \
  -H "$PRIYA_H" -d "{\"name\":\"Pat Lee\",\"account\":$GOOD}")
[ "$code" = 422 ] && pass "Name check refused with 422: there is none in this market" || fail "Expected 422 from the name check, got $code"

step "Inbound credit: money arrives by $INBOUND from an account in the market's format"
r=$(curl -sf -X POST "$SIM/essence/v1/sim/inbound" -H 'Content-Type: application/json' \
  -d "{\"creditAccountId\":\"ACC-5501\",\"amount\":\"7.00\",\"debtorName\":\"Pat Lee\",\"reference\":\"Refund\",\"debtorAccount\":$GOOD}")
REF=$(echo "$r" | field finastraRef)
[ "$(echo "$r" | field scheme)" = "$INBOUND" ] || fail "Expected the simulator to report $INBOUND, got $r"
IN=""
for _ in $(seq 1 30); do
  list=$(curl -sf "$BFF/v1/payments" -H "$PRIYA_H")
  echo "$list" | grep -q "\"paymentType\":\"INBOUND\",\"status\":\"COMPLETED\",\"finastraRef\":\"$REF\"" && { IN=$(row_id "$list" "$REF"); break; }
  sleep 1
done
[ -n "$IN" ] || fail "Inbound credit $REF not COMPLETED: $(echo "$list" | head -c 600)"
p=$(curl -sf "$BFF/v1/payments/$IN" -H "$PRIYA_H")
echo "$p" | grep -q "$INBOUND" && echo "$p" | grep -q 'debtorAccount' \
  && pass "Inbound payment $IN COMPLETED by $INBOUND, with the payer's account on record" \
  || fail "Expected scheme $INBOUND and the payer's account, got: $(echo "$p" | head -c 900)"

step "Sign-up asks for the market's identity fields and runs the market's Atfinity workflow"
code=$(curl -s -o /tmp/onb.json -w '%{http_code}' -X POST "$BFF/v1/onboarding" -H 'Content-Type: application/json' \
  -H "$ASHA_H0" -H "Idempotency-Key: $(uuid)" \
  -d "{\"customerType\":\"INDIVIDUAL\",\"name\":\"Asha Patel\",\"email\":\"asha@example.com\",\"identity\":$ID_BAD}")
[ "$code" = 400 ] && grep -q "identity.$MISSING is required" /tmp/onb.json \
  && pass "Refused without $MISSING: $(head -c 240 /tmp/onb.json)" || fail "Expected 400 for a missing $MISSING, got $code: $(cat /tmp/onb.json)"
onb=$(curl -sf -X POST "$BFF/v1/onboarding" -H 'Content-Type: application/json' -H "$ASHA_H0" -H "Idempotency-Key: $(uuid)" \
  -d "{\"customerType\":\"INDIVIDUAL\",\"name\":\"Asha Patel\",\"email\":\"asha@example.com\",\"identity\":$ID}")
ONB=$(echo "$onb" | field onboardingId)
[ -n "$ONB" ] || fail "No onboardingId in $onb"
for _ in $(seq 1 45); do
  st=$(curl -s "$BFF/v1/onboarding/$ONB" -H "$ASHA_H0"); state=$(echo "$st" | field status)
  [ "$state" = COMPLETED ] || [ "$state" = FAILED ] || [ "$state" = REJECTED ] && break
  sleep 2
done
[ "$state" = COMPLETED ] || fail "Onboarding ended as '$state': $st"
NEW=$(echo "$st" | field customerId)
CASE=$(curl -sf "$MAPPING/v1/customers/$NEW/graph" | { grep -o '"entityType":"KYC_CASE","externalId":"[^"]*"' || true; } | sed 's/.*"externalId":"\([^"]*\)"/\1/')
info=$(curl -sf "$SIM/atfinity/v1/sim/cases/$CASE")
want=$(echo "$ID" | grep -o '"[a-zA-Z0-9]*":' | tr -d '":' | LC_ALL=C sort | tr '\n' ',' | sed 's/,$//')
got=$(echo "$info" | sed 's/.*"identityFields":\[\([^]]*\)\].*/\1/' | tr -d '"')
echo "$info" | grep -q "\"workflowCode\":\"$KYC\"" && [ "$got" = "$want" ] \
  && pass "Customer $NEW onboarded; Atfinity case $CASE ran $KYC with fields $got" \
  || fail "Expected workflow $KYC with fields $want, got: $info"

step "The identity number crossed Kafka encrypted (it is decrypted only in the Atfinity adapter)"
COMPOSE="$HERE/../infra/compose/docker-compose.yml"
if command -v docker >/dev/null 2>&1 && docker compose -f "$COMPOSE" ps kafka >/dev/null 2>&1; then
  msgs=$(docker compose -f "$COMPOSE" exec -T kafka /opt/kafka/bin/kafka-console-consumer.sh --bootstrap-server kafka:29092 \
    --topic onboarding-commands --from-beginning --timeout-ms 15000 2>/dev/null || true)
  ours=$(echo "$msgs" | grep "$ONB" || true)
  [ -n "$ours" ] || fail "No onboarding command for $ONB on the onboarding-commands topic"
  echo "$ours" | grep -q -- "$SECRET" && fail "The identity number is in clear on Kafka: $(echo "$ours" | head -c 400)"
  echo "$ours" | grep -q 'enc:v1:' && pass "The onboarding command on Kafka carries $MISSING as enc:v1:… and never in clear" \
    || fail "Expected encrypted identity in the onboarding command, got $(echo "$ours" | head -c 400)"
else
  echo "  SKIP Kafka not reachable through docker compose here"
fi

step "The new customer's account in the market's format, for others to pay"
ACC_NO=$(echo "$st" | field accountNumber)
# Key order inside the JSON varies, so look for the identifier and the bank's code in it.
echo "$st" | grep -q '"identifier":{' && echo "$st" | grep -o '"identifier":{.*' | grep -q "$OWN_BANK" \
  && pass "Onboarding result gives the account as $(echo "$st" | grep -o '"identifier":{[^}]*}}')" \
  || fail "Expected the account in the market's format with bank $OWN_BANK, got $st"
if [ "$AUTH" = 1 ]; then NEW_H="$ASHA_H0"; else NEW_H="X-Customer-Id: $NEW"; fi
me=$(curl -sf "$BFF/v1/me" -H "$NEW_H")
echo "$me" | grep -q '"identifier":{' && echo "$me" | grep -q "$ACC_NO" \
  && pass "Home screen data gives the same account: $(echo "$me" | grep -o '"identifier":{[^}]*}}')" \
  || fail "Expected /v1/me to carry the account in the market's format, got $(echo "$me" | head -c 600)"

echo
echo "All checks passed ($MARKET market)."
