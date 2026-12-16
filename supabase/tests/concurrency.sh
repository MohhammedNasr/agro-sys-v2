# Sourced by local.sh inside its disposable cluster.
"${db[@]}" >/dev/null <<'SQL'
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select id from public.companies where code = 'MAIN' \gset
select public.create_employee(
  '20000000-0000-0000-0000-000000000002', :'id', 'Second Admin', 'manager@example.test', 'admin');
select public.create_contract(
  '30000000-0000-0000-0000-000000000001', :'id', 'INSTALL-1', 'Contract',
  'Customer', 'installation', 'active', 'Install pivot', null, null);
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select public.claim_employees();
SQL

wait_for_marker() {
  local marker="$1"
  for ((attempt = 0; attempt < 100; attempt++)); do
    if [[ -f "$test_dir/$marker" ]]; then
      return
    fi
    sleep 0.05
  done
  printf '%s\n' "Timed out waiting for $marker." >&2
  return 1
}

"${db[@]}" >"$test_dir/admin-one.log" 2>&1 <<'SQL' &
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
begin;
select id from public.employees where user_id = auth.uid() \gset
select public.update_employee(:'id', 1, 'Main Administrator', 'viewer', true);
\! touch "$AGR_TEST_SYNC_DIR/admin-ready"
\! for i in $(seq 1 100); do test -f "$AGR_TEST_SYNC_DIR/admin-release" && exit 0; sleep 0.10; done; exit 1
commit;
SQL
admin_one=$!
wait_for_marker admin-ready

PGAPPNAME=agronova-admin-two "${db[@]}" >"$test_dir/admin-two.log" 2>&1 <<'SQL' &
set role authenticated;
set statement_timeout = '8s';
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select public.update_employee(
  '20000000-0000-0000-0000-000000000002', 2, 'Second Admin', 'admin', false);
SQL
admin_two=$!

# Confirm that the second update actually reached the first transaction's lock.
"${db[@]}" <<'SQL'
do $$
begin
  for attempt in 1..100 loop
    perform pg_stat_clear_snapshot();
    if exists (select 1 from pg_stat_activity
      where application_name = 'agronova-admin-two' and wait_event_type = 'Lock') then
      return;
    end if;
    perform pg_sleep(0.05);
  end loop;
  raise exception 'Second administrator update did not reach the transaction lock.';
end
$$;
SQL
touch "$test_dir/admin-release"

wait "$admin_one"
if wait "$admin_two"; then
  echo 'Unexpected success when concurrently removing the last administrator.' >&2
  exit 1
fi
if [[ $(<"$test_dir/admin-two.log") != *'must keep at least one active linked administrator'* ]]; then
  cat "$test_dir/admin-two.log" >&2
  exit 1
fi

"${db[@]}" >"$test_dir/history-one.log" 2>&1 <<'SQL' &
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
begin;
select public.add_contract_history('50000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'First', '', '2026-10-05', 'Certificate 10');
\! touch "$AGR_TEST_SYNC_DIR/history-ready"
\! for i in $(seq 1 100); do test -f "$AGR_TEST_SYNC_DIR/history-release" && exit 0; sleep 0.10; done; exit 1
commit;
SQL
history_one=$!
wait_for_marker history-ready

"${db[@]}" >/dev/null <<'SQL'
set role authenticated;
set statement_timeout = '3s';
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select public.add_contract_history('50000000-0000-0000-0000-000000000002',
  '30000000-0000-0000-0000-000000000001', 'Second', '', '2026-10-07', 'Certificate 11');
SQL
touch "$test_dir/history-release"
wait "$history_one"

"${db[@]}" <<'SQL'
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
do $$
begin
  if (select count(*) from public.contract_history) <> 2 then
    raise exception 'Concurrent history additions did not both persist.';
  end if;
  if (select count(*) from public.employees where role = 'admin' and active) <> 1 then
    raise exception 'Concurrent administrator changes did not preserve one active administrator.';
  end if;
end
$$;
SQL
