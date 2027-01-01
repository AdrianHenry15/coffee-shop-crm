#!/usr/bin/env bash

set -euo pipefail

CONTAINER="supabase_db_tgs-crm-commerce-002"
DATABASE="postgres"
ROOT="/d/TGS-Engineering/COFFEE-COMMERCE-002"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
LOG_DIR="$ROOT/concurrency/runs/$RUN_ID"

mkdir -p "$LOG_DIR"

sql() {
  docker exec "$CONTAINER" \
    psql -X -qAt -U postgres -d "$DATABASE" \
    -v ON_ERROR_STOP=1 "$@"
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

[[ "$(git branch --show-current)" == \
  "feature/coffee-commerce-002-foundation" ]] \
  || fail "Unexpected Git branch"

[[ "$(sql -c 'SELECT current_database()')" == "postgres" ]] \
  || fail "Unexpected database"

TABLE_COUNT="$(sql -c "
SELECT count(*)
FROM pg_tables
WHERE schemaname = 'public'
AND tablename LIKE 'commerce_%'
AND rowsecurity;
")"

[[ "$TABLE_COUNT" == "17" ]] \
  || fail "Unexpected Commerce schema"

run_session() {
  local name="$1"
  local statement="$2"

  docker exec \
    -e "PGAPPNAME=commerce-con-${RUN_ID}-${name}" \
    -e "PGOPTIONS=-c statement_timeout=30000 -c lock_timeout=15000" \
    "$CONTAINER" \
    psql -X -qAt -U postgres -d "$DATABASE" \
    -v ON_ERROR_STOP=1 \
    -v VERBOSITY=verbose \
    -c "$statement" \
    > "$LOG_DIR/$name.log" 2>&1
}

wait_for_sleep() {
  local name="$1"

  for ((i=0; i<80; i++)); do
    if [[ "$(sql -c "
      SELECT count(*)
      FROM pg_stat_activity
      WHERE application_name =
        'commerce-con-${RUN_ID}-${name}'
      AND wait_event = 'PgSleep';
    ")" == "1" ]]; then
      return 0
    fi

    sleep 0.1
  done

  fail "Session $name did not reach synchronization barrier"
}

echo "Commerce concurrency harness"
echo "Run ID: $RUN_ID"
echo "Container: $CONTAINER"
echo "Database: $DATABASE"
echo "RLS-enabled Commerce tables: $TABLE_COUNT"
echo "Log directory: $LOG_DIR"
echo "Harness preflight: PASS"

# Initialize committed synthetic fixtures.

FIXTURE="supabase/tests/integration/commerce-concurrency-fixture.sql.in"

docker exec -i "$CONTAINER" \
  psql -X -qAt -U postgres -d "$DATABASE" \
  -v ON_ERROR_STOP=1 \
  < "$FIXTURE" \
  > "$LOG_DIR/fixture.log" 2>&1 \
  || fail "Fixture initialization failed; inspect fixture.log"

FIXTURE_ROW="$(grep '^COMMERCE_FIXTURE|' "$LOG_DIR/fixture.log")"

IFS='|' read -r MARKER ORG_A ORG_B STORE_A STORE_B VARIANT REQUEST_KEY \
  <<< "$FIXTURE_ROW"

for value in "$ORG_A" "$ORG_B" "$STORE_A" "$STORE_B" "$VARIANT" "$REQUEST_KEY"; do
  [[ "$value" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] \
    || fail "Invalid fixture identifier"
done

echo "Committed synthetic fixtures: PASS"

# CON-001: Identical concurrent checkout requests.

CHECKOUT="
SELECT private.create_commerce_draft_order_once(
  '$ORG_A'::uuid,
  '$STORE_A'::uuid,
  '$VARIANT'::uuid,
  2,
  'concurrency@example.test',
  '$REQUEST_KEY'::uuid
);
"

run_session "con001-a" "
BEGIN ISOLATION LEVEL READ COMMITTED;
$CHECKOUT
SELECT pg_sleep(10);
COMMIT;
" &

PID_A=$!

wait_for_sleep "con001-a"

run_session "con001-b" "
BEGIN ISOLATION LEVEL READ COMMITTED;
$CHECKOUT
COMMIT;
" &

PID_B=$!

BLOCKED=0

for ((i=0; i<40; i++)); do
  BLOCKED="$(sql -c "
    SELECT count(*)
    FROM pg_stat_activity b
    JOIN pg_stat_activity a
      ON a.pid = ANY(pg_blocking_pids(b.pid))
    WHERE b.application_name =
      'commerce-con-${RUN_ID}-con001-b'
    AND a.application_name =
      'commerce-con-${RUN_ID}-con001-a';
  ")"

  [[ "$BLOCKED" == "1" ]] && break
  sleep 0.1
done

EXIT_A=0
EXIT_B=0

wait "$PID_A" || EXIT_A=$?
wait "$PID_B" || EXIT_B=$?

echo "CON-001 session A exit: $EXIT_A"
echo "CON-001 session B exit: $EXIT_B"
echo "CON-001 lock contention observed: $BLOCKED"

[[ "$EXIT_A" == "0" && "$EXIT_B" == "0" ]] \
  || fail "Checkout session failed"

[[ "$BLOCKED" == "1" ]] \
  || fail "Concurrent lock contention not demonstrated"

ORDER_A="$(grep -E '^[0-9a-f-]{36}$' "$LOG_DIR/con001-a.log")"
ORDER_B="$(grep -E '^[0-9a-f-]{36}$' "$LOG_DIR/con001-b.log")"

[[ -n "$ORDER_A" && "$ORDER_A" == "$ORDER_B" ]] \
  || fail "Checkout requests returned different orders"

COUNTS="$(sql -c "
SELECT
  (SELECT count(*) FROM public.commerce_orders
   WHERE organization_id = '$ORG_A'),
  (SELECT count(*) FROM public.commerce_idempotency_requests
   WHERE organization_id = '$ORG_A'),
  (SELECT count(*) FROM public.commerce_order_items
   WHERE order_id = '$ORDER_A'),
  (SELECT count(*) FROM public.commerce_payments
   WHERE organization_id = '$ORG_A');
")"

echo "CON-001 counts: $COUNTS"

[[ "$COUNTS" == "1|1|1|0" ]] \
  || fail "Unexpected committed transaction counts"

echo "CON-001: PASS"

# Reusable two-session transaction race.

run_race() {
  local name="$1"
  local statement_a="$2"
  local statement_b="$3"
  local isolation="${4:-READ COMMITTED}"

  run_session "${name}-a" "
    BEGIN ISOLATION LEVEL $isolation;
    $statement_a
    SELECT pg_sleep(10);
    COMMIT;
  " &

  local pid_a=$!

  wait_for_sleep "${name}-a"

  run_session "${name}-b" "
    BEGIN ISOLATION LEVEL $isolation;
    $statement_b
    COMMIT;
  " &

  local pid_b=$!

  RACE_BLOCKED=0

  for ((i=0; i<40; i++)); do
    RACE_BLOCKED="$(sql -c "
      SELECT count(*)
      FROM pg_stat_activity b
      JOIN pg_stat_activity a
        ON a.pid = ANY(pg_blocking_pids(b.pid))
      WHERE b.application_name =
        'commerce-con-${RUN_ID}-${name}-b'
      AND a.application_name =
        'commerce-con-${RUN_ID}-${name}-a';
    ")"

    [[ "$RACE_BLOCKED" == "1" ]] && break
    sleep 0.1
  done

  RACE_EXIT_A=0
  RACE_EXIT_B=0

  wait "$pid_a" || RACE_EXIT_A=$?
  wait "$pid_b" || RACE_EXIT_B=$?

  echo "$name session A exit: $RACE_EXIT_A"
  echo "$name session B exit: $RACE_EXIT_B"
  echo "$name contention: $RACE_BLOCKED"
}

checkout_sql() {
  local key="$1"
  local quantity="$2"

  printf "
    SELECT private.create_commerce_draft_order_once(
      '%s'::uuid,
      '%s'::uuid,
      '%s'::uuid,
      %s,
      'concurrency@example.test',
      '%s'::uuid
    );
  " "$ORG_A" "$STORE_A" "$VARIANT" "$quantity" "$key"
}

# CON-002: Conflicting payload under the same key.

KEY_002="$(sql -c 'SELECT gen_random_uuid()')"

run_race "con002" \
  "$(checkout_sql "$KEY_002" 2)" \
  "$(checkout_sql "$KEY_002" 3)"

[[ "$RACE_EXIT_A" == "0" ]] \
  || fail "CON-002 first checkout failed"

[[ "$RACE_EXIT_B" != "0" ]] \
  || fail "CON-002 conflicting checkout accepted"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-002 contention not demonstrated"

grep -q '22023' "$LOG_DIR/con002-b.log" \
  || fail "CON-002 unexpected rejection reason"

COUNT_002="$(sql -c "
SELECT count(*)
FROM public.commerce_idempotency_requests
WHERE organization_id = '$ORG_A'
AND idempotency_key = '$KEY_002';
")"

[[ "$COUNT_002" == "1" ]] \
  || fail "CON-002 unexpected ledger count"

echo "CON-002: PASS"

# CON-003: Independent concurrent checkout requests.

KEY_003_A="$(sql -c 'SELECT gen_random_uuid()')"
KEY_003_B="$(sql -c 'SELECT gen_random_uuid()')"

run_race "con003" \
  "$(checkout_sql "$KEY_003_A" 2)" \
  "$(checkout_sql "$KEY_003_B" 2)"

[[ "$RACE_EXIT_A" == "0" && "$RACE_EXIT_B" == "0" ]] \
  || fail "CON-003 independent checkout failed"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-003 contention not demonstrated"

COUNT_003="$(sql -c "
SELECT count(DISTINCT order_id)
FROM public.commerce_idempotency_requests
WHERE organization_id = '$ORG_A'
AND idempotency_key IN ('$KEY_003_A', '$KEY_003_B');
")"

[[ "$COUNT_003" == "2" ]] \
  || fail "CON-003 independent orders not preserved"

echo "CON-003: PASS"

FINAL_COUNTS="$(sql -c "
SELECT
  (SELECT count(*) FROM public.commerce_orders
   WHERE organization_id = '$ORG_A'),
  (SELECT count(*) FROM public.commerce_idempotency_requests
   WHERE organization_id = '$ORG_A'),
  (SELECT count(*) FROM public.commerce_order_items
   WHERE organization_id = '$ORG_A'),
  (SELECT count(*) FROM public.commerce_payments
   WHERE organization_id = '$ORG_A');
")"

echo "Checkout suite counts: $FINAL_COUNTS"

[[ "$FINAL_COUNTS" == "4|4|4|0" ]] \
  || fail "Unexpected checkout suite totals"

echo "Checkout concurrency suite: PASS"

# CON-004: Cross-tenant idempotency isolation.

docker exec -i "$CONTAINER" \
  psql -X -qAt -U postgres -d "$DATABASE" \
  -v ON_ERROR_STOP=1 \
  < "$FIXTURE" \
  > "$LOG_DIR/fixture-secondary.log" 2>&1 \
  || fail "Secondary fixture initialization failed"

SECONDARY_ROW="$(grep '^COMMERCE_FIXTURE|' \
  "$LOG_DIR/fixture-secondary.log")"

IFS='|' read -r MARKER_2 ORG_C ORG_D STORE_C STORE_D VARIANT_C KEY_C \
  <<< "$SECONDARY_ROW"

for value in "$ORG_C" "$STORE_C" "$VARIANT_C"; do
  [[ "$value" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] \
    || fail "Invalid secondary fixture identifier"
done

[[ "$ORG_A" != "$ORG_C" ]] \
  || fail "Tenant fixtures are not independent"

KEY_004="$(sql -c 'SELECT gen_random_uuid()')"

CHECKOUT_C="
SELECT private.create_commerce_draft_order_once(
  '$ORG_C'::uuid,
  '$STORE_C'::uuid,
  '$VARIANT_C'::uuid,
  2,
  'concurrency@example.test',
  '$KEY_004'::uuid
);
"

run_race "con004" \
  "$(checkout_sql "$KEY_004" 2)" \
  "$CHECKOUT_C"

[[ "$RACE_EXIT_A" == "0" && "$RACE_EXIT_B" == "0" ]] \
  || fail "CON-004 tenant checkout failed"

[[ "$RACE_BLOCKED" == "0" ]] \
  || fail "CON-004 unexpected cross-tenant contention"

COUNT_004="$(sql -c "
SELECT
  count(*),
  count(DISTINCT organization_id),
  count(DISTINCT order_id)
FROM public.commerce_idempotency_requests
WHERE organization_id IN ('$ORG_A', '$ORG_C')
AND idempotency_key = '$KEY_004';
")"

[[ "$COUNT_004" == "2|2|2" ]] \
  || fail "CON-004 tenant isolation violated"

echo "CON-004 counts: $COUNT_004"
echo "CON-004: PASS"

# CON-005: Concurrent fulfillment allocation.

ITEM_005="$(sql -c "
SELECT id
FROM public.commerce_order_items
WHERE organization_id = '$ORG_A'
AND order_id = '$ORDER_A';
")"

[[ "$ITEM_005" =~ ^[0-9a-f-]{36}$ ]] \
  || fail "CON-005 invalid order item"

FULFILLMENT_SQL="
INSERT INTO public.commerce_fulfillments (
  organization_id,
  order_item_id,
  fulfillment_type,
  quantity,
  status
)
VALUES (
  '$ORG_A',
  '$ITEM_005',
  'digital',
  2,
  'pending'
);
"

run_race "con005" \
  "$FULFILLMENT_SQL" \
  "$FULFILLMENT_SQL"

[[ "$RACE_EXIT_A" == "0" ]] \
  || fail "CON-005 initial allocation failed"

[[ "$RACE_EXIT_B" != "0" ]] \
  || fail "CON-005 excessive allocation accepted"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-005 contention not demonstrated"

grep -q '23514' "$LOG_DIR/con005-b.log" \
  || fail "CON-005 unexpected rejection reason"

COUNT_005="$(sql -c "
SELECT count(*), COALESCE(sum(quantity), 0)
FROM public.commerce_fulfillments
WHERE organization_id = '$ORG_A'
AND order_item_id = '$ITEM_005'
AND status <> 'cancelled';
")"

[[ "$COUNT_005" == "1|2" ]] \
  || fail "CON-005 fulfillment quantity exceeded"

echo "CON-005 counts: $COUNT_005"
echo "CON-005: PASS"

# CON-006: Duplicate provider events.

EVENT_006="$(sql -c 'SELECT gen_random_uuid()')"

EVENT_SQL="
INSERT INTO public.commerce_provider_events (
  organization_id,
  provider,
  provider_account_ref,
  provider_event_ref,
  event_type,
  payload_sha256,
  environment
)
VALUES (
  '$ORG_A',
  'stripe',
  'acct_mock_concurrency',
  '$EVENT_006',
  'payment_intent.succeeded',
  repeat('a', 64),
  'test'
);
"

run_race "con006" "$EVENT_SQL" "$EVENT_SQL"

[[ "$RACE_EXIT_A" == "0" && "$RACE_EXIT_B" != "0" ]] \
  || fail "CON-006 duplicate event protection failed"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-006 contention not demonstrated"

grep -q '23505' "$LOG_DIR/con006-b.log" \
  || fail "CON-006 unexpected rejection reason"

COUNT_006="$(sql -c "
SELECT count(*)
FROM public.commerce_provider_events
WHERE organization_id = '$ORG_A'
AND provider_event_ref = '$EVENT_006';
")"

[[ "$COUNT_006" == "1" ]] \
  || fail "CON-006 unexpected event count"

echo "CON-006: PASS"

# CON-007: Duplicate outbox operations.

KEY_007="$(sql -c 'SELECT gen_random_uuid()')"

OUTBOX_SQL="
INSERT INTO public.commerce_outbox (
  organization_id,
  order_id,
  operation,
  operation_key,
  payload,
  status
)
VALUES (
  '$ORG_A',
  '$ORDER_A',
  'create_payment_session',
  '$KEY_007',
  '{}'::jsonb,
  'held'
);
"

run_race "con007" "$OUTBOX_SQL" "$OUTBOX_SQL"

[[ "$RACE_EXIT_A" == "0" && "$RACE_EXIT_B" != "0" ]] \
  || fail "CON-007 duplicate outbox protection failed"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-007 contention not demonstrated"

grep -q '23505' "$LOG_DIR/con007-b.log" \
  || fail "CON-007 unexpected rejection reason"

COUNT_007="$(sql -c "
SELECT count(*)
FROM public.commerce_outbox
WHERE organization_id = '$ORG_A'
AND operation_key = '$KEY_007'
AND status = 'held';
")"

[[ "$COUNT_007" == "1" ]] \
  || fail "CON-007 unexpected outbox count"

echo "CON-007: PASS"

PAYMENT_COUNT="$(sql -c "
SELECT count(*)
FROM public.commerce_payments
WHERE organization_id IN ('$ORG_A', '$ORG_C');
")"

[[ "$PAYMENT_COUNT" == "0" ]] \
  || fail "Unexpected payment records"

echo "Payment isolation: PASS"
echo "CON-001 through CON-007: PASS"

# CON-008: Transaction rollback and successful retry.

KEY_008="$(sql -c 'SELECT gen_random_uuid()')"

BEFORE_008="$(sql -c "
SELECT count(*)
FROM public.commerce_orders
WHERE organization_id = '$ORG_A';
")"

run_session "con008-rollback" "
BEGIN;
$(checkout_sql "$KEY_008" 2)
SELECT 1 / 0;
COMMIT;
" && fail "CON-008 intentional failure did not occur"

grep -q '22012' "$LOG_DIR/con008-rollback.log" \
  || fail "CON-008 unexpected failure reason"

AFTER_008="$(sql -c "
SELECT count(*)
FROM public.commerce_orders
WHERE organization_id = '$ORG_A';
")"

LEDGER_008="$(sql -c "
SELECT count(*)
FROM public.commerce_idempotency_requests
WHERE organization_id = '$ORG_A'
AND idempotency_key = '$KEY_008';
")"

[[ "$BEFORE_008" == "$AFTER_008" ]] \
  || fail "CON-008 orphan order detected"

[[ "$LEDGER_008" == "0" ]] \
  || fail "CON-008 orphan ledger detected"

run_session "con008-retry" \
  "$(checkout_sql "$KEY_008" 2)"

RETRY_008="$(sql -c "
SELECT count(*)
FROM public.commerce_idempotency_requests r
JOIN public.commerce_orders o
  ON o.id = r.order_id
 AND o.organization_id = r.organization_id
JOIN public.commerce_order_items i
  ON i.order_id = o.id
 AND i.organization_id = o.organization_id
WHERE r.organization_id = '$ORG_A'
AND r.idempotency_key = '$KEY_008';
")"

[[ "$RETRY_008" == "1" ]] \
  || fail "CON-008 retry reconciliation failed"

echo "CON-008: PASS"

# Track integrity findings without skipping later scenarios.

INTEGRITY_FAILURES=0

# CON-009: Repeatable Read checkout.

KEY_009="$(sql -c 'SELECT gen_random_uuid()')"

run_race "con009" \
  "$(checkout_sql "$KEY_009" 2)" \
  "$(checkout_sql "$KEY_009" 2)" \
  "REPEATABLE READ"

COUNT_009="$(sql -c "
SELECT count(*), count(DISTINCT order_id)
FROM public.commerce_idempotency_requests
WHERE organization_id = '$ORG_A'
AND idempotency_key = '$KEY_009';
")"

[[ "$RACE_EXIT_A" == "0" ]] \
  || fail "CON-009 initial checkout failed"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-009 contention not demonstrated"

[[ "$COUNT_009" == "1|1" ]] \
  || fail "CON-009 duplicate checkout detected"

if [[ "$RACE_EXIT_B" != "0" ]]; then
  grep -Eq '23505|40001' "$LOG_DIR/con009-b.log" \
    || fail "CON-009 unexpected rejection"
else
  ID_009_A="$(grep -E '^[0-9a-f-]{36}$' "$LOG_DIR/con009-a.log")"
  ID_009_B="$(grep -E '^[0-9a-f-]{36}$' "$LOG_DIR/con009-b.log")"

  [[ "$ID_009_A" == "$ID_009_B" ]] \
    || fail "CON-009 different orders returned"
fi

run_session "con009-retry" \
  "$(checkout_sql "$KEY_009" 2)"

echo "CON-009 counts: $COUNT_009"
echo "CON-009: PASS"

# CON-010: Repeatable Read fulfillment.

KEY_010="$(sql -c 'SELECT gen_random_uuid()')"

ORDER_010="$(sql -c "$(checkout_sql "$KEY_010" 2)")"

ITEM_010="$(sql -c "
SELECT id
FROM public.commerce_order_items
WHERE organization_id = '$ORG_A'
AND order_id = '$ORDER_010';
")"

FULFILLMENT_010="
INSERT INTO public.commerce_fulfillments (
  organization_id,
  order_item_id,
  fulfillment_type,
  quantity,
  status
)
VALUES (
  '$ORG_A',
  '$ITEM_010',
  'digital',
  2,
  'pending'
);
"

# Unsupported isolation levels must fail closed.

expect_isolation_rejection() {
  local name="$1"
  local isolation="$2"
  local exit_code=0

  run_session "$name" "
    BEGIN ISOLATION LEVEL $isolation;
    $FULFILLMENT_010
    COMMIT;
  " || exit_code=$?

  [[ "$exit_code" != "0" ]] \
    || fail "$name unexpectedly accepted"

  grep -q '0A000' "$LOG_DIR/$name.log" \
    || fail "$name unexpected SQLSTATE"

  grep -q 'Commerce fulfillment requires READ COMMITTED isolation' \
    "$LOG_DIR/$name.log" \
    || fail "$name unexpected rejection reason"

  echo "$name: correctly rejected"
}

# Independent concurrent Repeatable Read attempts.

expect_isolation_rejection \
  "con010-rr-a" "REPEATABLE READ" &
PID_010_A=$!

expect_isolation_rejection \
  "con010-rr-b" "REPEATABLE READ" &
PID_010_B=$!

EXIT_010_A=0
EXIT_010_B=0

wait "$PID_010_A" || EXIT_010_A=$?
wait "$PID_010_B" || EXIT_010_B=$?

[[ "$EXIT_010_A" == "0" && "$EXIT_010_B" == "0" ]] \
  || fail "CON-010 Repeatable Read protection failed"

expect_isolation_rejection \
  "con010-serializable" "SERIALIZABLE"

expect_isolation_rejection \
  "con010-read-uncommitted" "READ UNCOMMITTED"

# No unsupported transaction may leave an allocation.

BEFORE_010="$(sql -c "
SELECT count(*), COALESCE(sum(quantity), 0)
FROM public.commerce_fulfillments
WHERE organization_id = '$ORG_A'
AND order_item_id = '$ITEM_010';
")"

echo "CON-010 unsupported isolation counts: $BEFORE_010"

[[ "$BEFORE_010" == "0|0" ]] \
  || fail "CON-010 unsupported allocation committed"

# Retry using supported isolation with actual contention.

run_race "con010-rc" \
  "$FULFILLMENT_010" \
  "$FULFILLMENT_010" \
  "READ COMMITTED"

[[ "$RACE_EXIT_A" == "0" ]] \
  || fail "CON-010 Read Committed retry failed"

[[ "$RACE_EXIT_B" != "0" ]] \
  || fail "CON-010 excessive allocation accepted"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-010 contention not demonstrated"

grep -q '23514' "$LOG_DIR/con010-rc-b.log" \
  || fail "CON-010 unexpected allocation rejection"

grep -q 'Fulfillment exceeds purchased quantity' \
  "$LOG_DIR/con010-rc-b.log" \
  || fail "CON-010 unexpected constraint rejection"

COUNT_010="$(sql -c "
SELECT count(*), COALESCE(sum(quantity), 0)
FROM public.commerce_fulfillments
WHERE organization_id = '$ORG_A'
AND order_item_id = '$ITEM_010'
AND status <> 'cancelled';
")"

echo "CON-010 final counts: $COUNT_010"

[[ "$COUNT_010" == "1|2" ]] \
  || fail "CON-010 fulfillment integrity violated"

echo "CON-010: PASS"

# CON-011: Serializable checkout safety.

KEY_011="$(sql -c 'SELECT gen_random_uuid()')"

run_race "con011" \
  "$(checkout_sql "$KEY_011" 2)" \
  "$(checkout_sql "$KEY_011" 2)" \
  "SERIALIZABLE"

[[ "$RACE_EXIT_A" == "0" ]] \
  || fail "CON-011 initial checkout failed"

[[ "$RACE_BLOCKED" == "1" ]] \
  || fail "CON-011 contention not demonstrated"

if [[ "$RACE_EXIT_B" != "0" ]]; then
  grep -Eq '40001|23505' "$LOG_DIR/con011-b.log" \
    || fail "CON-011 unexpected rejection"
else
  ID_011_A="$(grep -E '^[0-9a-f-]{36}$' "$LOG_DIR/con011-a.log")"
  ID_011_B="$(grep -E '^[0-9a-f-]{36}$' "$LOG_DIR/con011-b.log")"

  [[ "$ID_011_A" == "$ID_011_B" ]] \
    || fail "CON-011 different orders returned"
fi

run_session "con011-retry" \
  "$(checkout_sql "$KEY_011" 2)"

COUNT_011="$(sql -c "
SELECT count(*), count(DISTINCT order_id)
FROM public.commerce_idempotency_requests
WHERE organization_id = '$ORG_A'
AND idempotency_key = '$KEY_011';
")"

[[ "$COUNT_011" == "1|1" ]] \
  || fail "CON-011 duplicate order detected"

echo "CON-011: PASS"

# Final transaction reconciliation.

RECONCILIATION="$(sql -c "
SELECT
  (SELECT count(*) FROM public.commerce_orders
   WHERE organization_id IN ('$ORG_A', '$ORG_C')),
  (SELECT count(*) FROM public.commerce_idempotency_requests
   WHERE organization_id IN ('$ORG_A', '$ORG_C')),
  (SELECT count(*) FROM public.commerce_order_items
   WHERE organization_id IN ('$ORG_A', '$ORG_C')),
  (SELECT count(*) FROM public.commerce_payments
   WHERE organization_id IN ('$ORG_A', '$ORG_C'));
")"

echo "Final reconciliation: $RECONCILIATION"

[[ "$RECONCILIATION" == "10|10|10|0" ]] \
  || fail "Final transaction reconciliation failed"

echo "Integrity failures: $INTEGRITY_FAILURES"

if [[ "$INTEGRITY_FAILURES" == "0" ]]; then
  echo "CON-001 through CON-011: PASS"
else
  echo "Concurrency suite requires integrity hardening"
  exit 1
fi
