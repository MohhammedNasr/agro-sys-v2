#!/usr/bin/env bash
set -euo pipefail

supabase_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -n "${AGR_PG_BIN:-}" ]]; then
  export PATH="$AGR_PG_BIN:$PATH"
fi

test_dir="$(mktemp -d /tmp/agr-pg.XXXXXX)"
cleanup() {
  pg_ctl -D "$test_dir/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$test_dir"
}
trap cleanup EXIT

initdb --auth=trust -D "$test_dir/data" >/dev/null
pg_ctl -D "$test_dir/data" -l "$test_dir/server.log" \
  -o "-c listen_addresses='' -c unix_socket_directories='$test_dir'" -w start >/dev/null

db=(psql -X -q -v ON_ERROR_STOP=1 -h "$test_dir" -d postgres)
"${db[@]}" <<'SQL'
create role anon;
create role authenticated;
create role service_role bypassrls;
create schema auth;
create table auth.users (id uuid primary key, email text, email_confirmed_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema public, auth to anon, authenticated;
-- Mimic broad platform defaults so tests check the migration removes them.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'admin@example.test', now()),
  ('00000000-0000-0000-0000-000000000002', 'manager@example.test', now()),
  ('00000000-0000-0000-0000-000000000003', 'employee@example.test', now()),
  ('00000000-0000-0000-0000-000000000004', 'viewer@example.test', now()),
  ('00000000-0000-0000-0000-000000000005', 'unverified@example.test', null),
  ('00000000-0000-0000-0000-000000000006', 'outsider@example.test', now());
SQL

apply_migrations() {
  local LC_ALL=C
  for migration in "$supabase_dir"/migrations/*.sql; do
    "${db[@]}" -f "$migration"
  done
}
apply_migrations

sed -e "s/v_email text := 'replace-me@example.invalid'/v_email text := 'admin@example.test'/" \
  -e 's/Replace with administrator name/Main Administrator/' \
  -e 's/Replace with company name/Main Workspace/' \
  -e "s/v_company_code text := 'REPLACE-ME'/v_company_code text := 'MAIN'/" \
  "$supabase_dir/bootstrap.sql" > "$test_dir/bootstrap.sql"
"${db[@]}" -f "$test_dir/bootstrap.sql"
if "${db[@]}" -f "$test_dir/bootstrap.sql" >"$test_dir/rebootstrap.log" 2>&1; then
  echo 'Unexpected success when rerunning bootstrap.' >&2
  exit 1
fi
if [[ $(<"$test_dir/rebootstrap.log") != *'Bootstrap is only for the first one'* ]]; then
  cat "$test_dir/rebootstrap.log" >&2
  exit 1
fi

"${db[@]}" -f "$supabase_dir/tests/finance.sql"
"${db[@]}" -f "$supabase_dir/tests/ap_fx.sql"
"${db[@]}" -f "$supabase_dir/tests/asset_books.sql"
"${db[@]}" -f "$supabase_dir/tests/asset_integrity.sql"
"${db[@]}" -f "$supabase_dir/tests/projects.sql"
"${db[@]}" -f "$supabase_dir/tests/project_draft_links.sql"
"${db[@]}" -f "$supabase_dir/tests/project_finance.sql"
"${db[@]}" -f "$supabase_dir/tests/project_planning.sql"
"${db[@]}" -f "$supabase_dir/tests/ppm.sql"
"${db[@]}" -f "$supabase_dir/tests/phase_1.sql"
"${db[@]}" -f "$supabase_dir/tests/contract_register.sql"
"${db[@]}" -f "$supabase_dir/tests/workspace_pages.sql"
"${db[@]}" -f "$supabase_dir/tests/site_workforce.sql"
"${db[@]}" -f "$supabase_dir/tests/caravan_register.sql"
"${db[@]}" -f "$supabase_dir/tests/installation_reports.sql"
export AGR_TEST_SYNC_DIR="$test_dir"
source "$supabase_dir/tests/concurrency.sh"
printf '%s\n' 'Phase 1 SQL checks passed.'
