#!/bin/sh
# READ-ONLY check: who set / changed / cleared the Cash opening balances, and what happened with expenses today.
# It only runs SELECT queries. Nothing is changed, nothing is added.
# Run from the server folder (where docker-compose.yml is):
#   cd /opt/hpos/server && git pull && sh scripts/check-cash-open.sh
# Optional first argument: the day to look at for expenses (default today), e.g.  sh scripts/check-cash-open.sh 2026-12-27
DAY="${1:-$(date +%F)}"
PSQL="${PSQL:-docker compose exec -T db psql -U hpos -d hpos -v ON_ERROR_STOP=1 -P pager=off}"
LOG="check-cash-open-$(date +%F-%H%M).log"
run() { echo "$1" | $PSQL 2>&1; }
{
echo "== 1. Devices (name, kind, active, last seen)"
run "select name, kind, active, to_char(last_seen at time zone 'Asia/Dubai', 'YYYY-MM-DD HH24:MI') as last_seen from devices order by name"
echo
echo "== 2. Every change of the Cash opening balances (drawer / bank), oldest first"
run "select e.seq, to_char(e.received_at at time zone 'Asia/Dubai', 'YYYY-MM-DD HH24:MI:SS') as received, d.name as device, e.type, e.payload->>'id' as which, e.payload->'r'->>'amt' as amount, e.payload->'r'->>'date' as from_date, to_char(to_timestamp(((e.payload->>'u')::numeric)/1000) at time zone 'Asia/Dubai', 'YYYY-MM-DD HH24:MI:SS') as device_clock from events e join devices d on d.id = e.device_id where e.type in ('rec','recdel') and e.payload->>'c' = 'cash.open' order by e.seq"
echo
echo "== 3. Expense events on $DAY (added / changed / deleted), oldest first"
run "select e.seq, to_char(e.received_at at time zone 'Asia/Dubai', 'YYYY-MM-DD HH24:MI:SS') as received, d.name as device, e.type, coalesce(e.payload->>'c','') as list, e.payload->>'id' as id, coalesce(e.payload->'r'->>'amt', e.payload->>'amt', '') as amount, coalesce(e.payload->'r'->>'from', '') as paid_from from events e join devices d on d.id = e.device_id where (e.type in ('expense','expense_update','expense_delete') or (e.type in ('rec','recdel') and e.payload->>'c' = 'exp.items')) and (e.received_at at time zone 'Asia/Dubai')::date = '$DAY'::date order by e.seq"
echo
echo "== 4. Cash entries and go-live resets in the last 10 days"
run "select e.seq, to_char(e.received_at at time zone 'Asia/Dubai', 'YYYY-MM-DD HH24:MI:SS') as received, d.name as device, e.type, coalesce(e.payload->>'c','') as list, e.payload->>'id' as id, coalesce(e.payload->'r'->>'kind', '') as kind, coalesce(e.payload->'r'->>'amt', '') as amount from events e join devices d on d.id = e.device_id where e.received_at > now() - interval '10 days' and (e.type in ('cash_entry','cash_delete','cash_out','reset','test_reset') or (e.type in ('rec','recdel') and e.payload->>'c' = 'cash.entries')) order by e.seq"
echo
echo "== 5. Event types the server has seen (to spot a reset event)"
run "select type, count(*) as n, to_char(max(received_at) at time zone 'Asia/Dubai', 'YYYY-MM-DD HH24:MI') as last from events group by type order by type"
} | tee "$LOG"
echo
echo "Saved to $LOG - send that text back."
