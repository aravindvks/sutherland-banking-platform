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

# The modules this stack was built with: card, credit card and reconciliation checks run only when theirs is on.
MODULES=${PBP_MODULES:-onboarding,payments,compliance}
module_on() { case ",$MODULES," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }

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
  if [ -n "${PBP_TEST_SCHEME_OPENS_IN:-}" ] && echo "$done_when" | grep -q QUEUED; then
    # The test bank treats schemes with hours as closed for a few seconds: the payment must queue, then be
    # released when the scheme opens and settle.
    p=$(wait_payment "$id" "QUEUED|COMPLETED|REJECTED|FAILED" 40)
    [ "$(pstatus "$id")" = QUEUED ] || fail "$want payment $id should queue while $want is closed, got: $(echo "$p" | head -c 900)"
    p=$(wait_payment "$id" "COMPLETED|REJECTED|FAILED" 90)
    echo "$p" | grep -q 'is closed; the payment will be sent when it opens' \
      || fail "$want payment $id history does not show it queued: $(echo "$p" | head -c 900)"
    done_when=COMPLETED
    HOURS_ID=$id; HOURS_SCHEME=$want
  else
    p=$(wait_payment "$id" "$done_when|REJECTED|FAILED" 40)
  fi
  st=$(pstatus "$id")
  echo "$st" | grep -qE "^($done_when)$" || fail "$want payment $id ended $st: $(echo "$p" | head -c 900)"
  type=$(echo "$p" | field paymentType)
  [ "$type" = "$want" ] || fail "Expected scheme $want, the payment went by $type: $(echo "$p" | head -c 600)"
  echo "$p" | grep -q 'No payee name check in this market' || fail "The payment history does not show the name check skipped"
  pass "$want payment $id is $st (scheme $type, name check skipped$([ "$done_when" = COMPLETED ] && echo "$t" | grep -q QUEUED && echo ", queued until $want opened"))"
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

if module_on cards; then
  step "Debit card: a tap in $CUR through the EHI responder"
  auth=$(curl -sf -X POST "$EHI/ehi/v1/messages" -H 'Content-Type: application/json' \
    -d "{\"messageId\":\"EHI-$(uuid)\",\"messageType\":\"AUTHORISATION\",\"cardToken\":\"$TOKEN\",\"amount\":\"3.50\",\"currency\":\"$CUR\",\"merchant\":{\"name\":\"Bean There Cafe\",\"mcc\":\"5814\",\"channel\":\"contactless\"}}")
  echo "$auth" | grep -q '"decision":"APPROVE"' && pass "Approved in $CUR: $auth" || fail "Expected APPROVE, got $auth"

  step "Debit card: the new customer's card is held, settled and declined like the UK's, in $CUR"
  NEW_ACC=$(echo "$st" | field accountId)
  NEW_CARD=$(curl -sf "$MAPPING/v1/customers/$NEW/graph" | { grep -o '"entityType":"CARD","externalId":"[^"]*"' || true; } | head -1 | sed 's/.*"externalId":"\([^"]*\)"/\1/')
  [ -n "$NEW_CARD" ] || fail "Onboarding issued no card for customer $NEW"
  curl -sf -X POST "$SIM/essence/v1/sim/inbound" -H 'Content-Type: application/json' \
    -d "{\"creditAccountId\":\"$NEW_ACC\",\"amount\":\"100.00\",\"debtorName\":\"Arjun Mehta\",\"reference\":\"Welcome\"}" >/dev/null
  for _ in $(seq 1 20); do bal=$(curl -sf "$SIM/essence/v1/accounts/$NEW_ACC/balance"); echo "$bal" | grep -q '"available":"100.00"' && break; sleep 1; done
  echo "$bal" | grep -q '"available":"100.00"' || fail "Expected 100.00 in the new account, got $bal"
  tap=$(curl -sf -X POST "$SIM/thredd/v1/sim/card-tap" -H 'Content-Type: application/json' \
    -d "{\"token\":\"$NEW_CARD\",\"amount\":\"3.50\",\"merchant\":\"Bean There Cafe\"}")
  echo "$tap" | grep -q '"decision":"APPROVE"' || fail "Expected APPROVE, got $tap"
  held=$(curl -sf "$SIM/essence/v1/accounts/$NEW_ACC/balance")
  echo "$held" | grep -q '"available":"96.50"' && echo "$held" | grep -q '"ledger":"100.00"' || fail "Expected a 3.50 hold, got $held"
  curl -sf -X POST "$SIM/thredd/v1/sim/settle" -H 'Content-Type: application/json' \
    -d "{\"token\":\"$NEW_CARD\",\"messageId\":\"$(echo "$tap" | field messageId)\",\"amount\":\"3.50\"}" >/dev/null
  after=$(curl -sf "$SIM/essence/v1/accounts/$NEW_ACC/balance")
  echo "$after" | grep -q '"ledger":"96.50"' || fail "Expected ledger 96.50 after settlement, got $after"
  big=$(curl -sf -X POST "$SIM/thredd/v1/sim/card-tap" -H 'Content-Type: application/json' \
    -d "{\"token\":\"$NEW_CARD\",\"amount\":\"200.00\",\"merchant\":\"Volt Electronics\"}")
  echo "$big" | grep -q '"reason":"INSUFFICIENT_FUNDS"' && pass "Card $NEW_CARD: tap held, settled (ledger 96.50), and 200.00 declined INSUFFICIENT_FUNDS" \
    || fail "Expected INSUFFICIENT_FUNDS, got $big"
fi

if module_on creditcards; then
  step "Credit card: apply, accept, tap within the limit and repay, in $CUR"
  cc() { curl -sf "$BFF/v1/credit-cards" -H "$PRIYA_H"; }
  cc_wait() { local j; for _ in $(seq 1 30); do j=$(cc); echo "$j" | grep -qE "$1" && break; sleep 1; done; echo "$j"; }
  accounts() { echo "$1" | sed -n 's/.*"accounts":\[\(.*\)/\1/p'; }
  j=$(cc)
  if ! accounts "$j" | grep -qE '"status":"(ACTIVE|ARREARS)"'; then
    APP=$(curl -sf -X POST "$BFF/v1/credit-cards/applications" -H 'Content-Type: application/json' -H "$PRIYA_H" \
      -d '{"name":"Priya Shah","annualIncome":"42000","employmentStatus":"EMPLOYED","monthlyHousing":"1100","monthlyCommitments":"150","requestedLimit":"1500","consentToSoftSearch":true}' | field applicationId)
    [ -n "$APP" ] || fail "Credit card application was not accepted"
    j=$(cc_wait "\"applicationId\":\"$APP\",\"status\":\"(OFFERED|DECLINED|REFERRED)\"")
    echo "$j" | grep -q "\"applicationId\":\"$APP\",\"status\":\"OFFERED\"" || fail "Expected an offer: $(echo "$j" | head -c 400)"
    curl -sf -X POST "$BFF/v1/credit-cards/applications/$APP/accept" -H 'Content-Type: application/json' -H "$PRIYA_H" -d '{"agreementVersion":"v1"}' >/dev/null
    j=$(cc_wait '"accounts":\[\{"accountId":"thr_cca_')
  fi
  CC=$(accounts "$j" | field accountId); CC_TOKEN=$(accounts "$j" | field cardToken)
  [ -n "$CC" ] && [ -n "$CC_TOKEN" ] || fail "No credit card account: $(echo "$j" | head -c 400)"
  tap=$(curl -sf -X POST "$SIM/thredd/v1/sim/card-tap" -H 'Content-Type: application/json' \
    -d "{\"token\":\"$CC_TOKEN\",\"amount\":\"40.00\",\"merchant\":\"Volt Electronics\",\"channel\":\"chip\"}")
  echo "$tap" | grep -q '"decision":"APPROVE"' || fail "Expected APPROVE on the credit card, got $tap"
  REP=$(curl -sf -X POST "$BFF/v1/credit-cards/$CC/repayments" -H 'Content-Type: application/json' -H "$PRIYA_H" \
    -d '{"debitAccount":"ACC-5501","amount":"25.00"}' | field repaymentId)
  j=$(cc_wait "\"repaymentId\":\"$REP\",\"amount\":\"25.00\",\"status\":\"(COMPLETED|FAILED|REFUNDED)\"")
  echo "$j" | grep -q "\"repaymentId\":\"$REP\",\"amount\":\"25.00\",\"status\":\"COMPLETED\"" \
    && pass "Credit account $CC: 40.00 tap approved on the limit, 25.00 repayment COMPLETED" \
    || fail "Expected the repayment COMPLETED: $(echo "$j" | head -c 500)"
fi

if module_on recon; then
  step "Reconciliation: today's $MARKET payments$(module_on cards && echo " and card settlements") all match Essence"
  rec=$(curl -s -w '\n%{http_code}' -X POST "$BFF/v1/staff/recon/runs" -H "$STAFF_H")
  code=$(echo "$rec" | tail -1); rec=$(echo "$rec" | sed '$d')
  [ "$code" = 200 ] || fail "Reconciliation run returned HTTP $code: $rec"
  echo "$rec" | grep -q '"source":"PAYMENTS","matched":[1-9][0-9]*,"exceptions":0' \
    || fail "Payments did not reconcile cleanly: $rec"
  if module_on cards; then
    echo "$rec" | grep -q '"source":"CARDS","matched":[1-9][0-9]*,"exceptions":0' || fail "Card settlements did not reconcile cleanly: $rec"
  fi
  pass "Reconciled: $(echo "$rec" | grep -o '"source":"[A-Z]*","matched":[0-9]*,"exceptions":[0-9]*' | tr '\n' ' ')"
fi

# Observability for this market: the payment on a scheme with hours is one trace, its metrics carry the market and
# scheme, its log lines are in Loki, and no identity number or card number reached any log.
if [ -n "${HOURS_ID:-}" ] && curl -sf "$PROM/-/ready" >/dev/null 2>&1; then
  # Prometheus up means the observability stack runs: Tempo and Loki must answer too (they take ~20 s to be ready).
  for _ in $(seq 1 45); do curl -sf "$TEMPO/ready" >/dev/null 2>&1 && curl -sf "$LOKI/ready" >/dev/null 2>&1 && break; sleep 2; done
  curl -sf "$TEMPO/ready" >/dev/null 2>&1 || fail "Prometheus is up but Tempo is not ready at $TEMPO"
  curl -sf "$LOKI/ready" >/dev/null 2>&1 || fail "Prometheus is up but Loki is not ready at $LOKI"
  step "Observability: the $HOURS_SCHEME payment is one trace, counted with market=$MARKET, and its logs are in Loki"
  HP=$(curl -sf "$BFF/v1/payments/$HOURS_ID" -H "$PRIYA_H"); HCORR=$(echo "$HP" | field correlationId)
  [ -n "$HCORR" ] || fail "No correlationId on payment $HOURS_ID"
  found=""
  for _ in $(seq 1 30); do
    for t in $(curl -s -G "$TEMPO/api/search" --data-urlencode "q={ span.pbp.correlation_id = \"$HCORR\" }" --data-urlencode limit=20 \
        --data-urlencode "start=$(( $(date +%s) - 3600 ))" --data-urlencode "end=$(( $(date +%s) + 60 ))" | { grep -o '"traceID":"[0-9a-f]*"' || true; } | sed 's/.*:"\(.*\)"/\1/'); do
      svc=$(curl -s "$TEMPO/api/traces/$t" | { grep -o '"key":"service.name","value":{"stringValue":"[^"]*"' || true; } | sed 's/.*"stringValue":"\(.*\)"/\1/' | sort -u | tr '\n' ' ')
      echo " $svc " | grep -q " bff " && echo " $svc " | grep -q " orchestrator " && echo " $svc " | grep -q " essence-adapter " && { found="$t ($svc)"; break 2; }
    done
    sleep 2
  done
  [ -n "$found" ] || fail "No single trace for $HCORR spans bff, orchestrator and essence-adapter"
  promq() { curl -s -G "$PROM/api/v1/query" --data-urlencode "query=$1" | { grep -o '"value":\[[^]]*\]' || true; } | head -1 | sed 's/.*,"\(.*\)"\]/\1/'; }
  for _ in $(seq 1 30); do
    done_n=$(promq "sum(pbp_payment_transitions_total{market=\"$MARKET\",type=\"$HOURS_SCHEME\",status=\"COMPLETED\"})")
    queued_n=$(promq "sum(pbp_payment_transitions_total{market=\"$MARKET\",type=\"$HOURS_SCHEME\",status=\"QUEUED\"})")
    win=$(promq "max(pbp_scheme_window_open{market=\"$MARKET\",scheme=\"$HOURS_SCHEME\"})")
    [ -n "$done_n" ] && [ -n "$queued_n" ] && [ -n "$win" ] && break
    sleep 3
  done
  [ -n "$done_n" ] && [ -n "$queued_n" ] || fail "No $HOURS_SCHEME QUEUED and COMPLETED transitions with market=$MARKET in Prometheus"
  [ -n "$win" ] || fail "No pbp_scheme_window_open for $HOURS_SCHEME with market=$MARKET"
  lines=""
  for _ in $(seq 1 20); do
    lines=$(curl -s -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query={service=\"orchestrator\"} |= \"cid=$HCORR\"" \
      --data-urlencode limit=5 --data-urlencode "start=$(( $(date +%s) - 3600 ))000000000" | { grep -o '"values":\[\[' || true; })
    [ -n "$lines" ] && break
    sleep 3
  done
  [ -n "$lines" ] || fail "No orchestrator log lines in Loki for cid=$HCORR"
  pass "Trace $found; $HOURS_SCHEME transitions QUEUED=$queued_n COMPLETED=$done_n and window gauge for market=$MARKET; Loki has its log lines"
fi

if command -v docker >/dev/null 2>&1; then
  step "Logs: no card number anywhere, and the test's identity number nowhere in the bank's services"
  out=$("$HERE/check-logs.sh" "$SECRET") && pass "${out#PASS }" || fail "$out"
fi

echo
echo "All checks passed ($MARKET market)."
