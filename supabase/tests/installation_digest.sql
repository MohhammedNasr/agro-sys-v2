-- Run with psql in a disposable database. The HTTP adapter runs only with test doubles.
begin;

create function pg_temp.assert_true(p_ok boolean, p_message text) returns void
language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'Assertion failed: %', p_message;
  end if;
end
$$;

insert into auth.users (id, email, email_confirmed_at) values
  ('35000000-0000-0000-0000-000000000001', 'digest-operator@example.invalid', now()),
  ('35000000-0000-0000-0000-000000000002', 'digest-other@example.invalid', now());

insert into public.companies (id, name, code) values
  ('35000000-0000-0000-0000-000000000011', 'Digest company', 'DIGEST-TEST'),
  ('35000000-0000-0000-0000-000000000012', 'Other digest company', 'DIGEST-OTHER');

insert into public.employees (id, company_id, user_id, name, email, role) values
  ('35000000-0000-0000-0000-000000000021', '35000000-0000-0000-0000-000000000011',
   '35000000-0000-0000-0000-000000000001', 'Fatma', 'digest-operator@example.invalid', 'employee'),
  ('35000000-0000-0000-0000-000000000022', '35000000-0000-0000-0000-000000000012',
   '35000000-0000-0000-0000-000000000002', 'Other employee', 'digest-other@example.invalid', 'admin');

insert into public.contracts (id, company_id, reference, title, client, kind, status, scope)
values ('35000000-0000-0000-0000-000000000031', '35000000-0000-0000-0000-000000000011',
  'DIGEST-TEST-1', 'Test contract', 'Customer', 'installation', 'active', 'Installation');

insert into agronova_private.install_settings (company_id, contract_id, operator_id)
values ('35000000-0000-0000-0000-000000000011', '35000000-0000-0000-0000-000000000031',
  '35000000-0000-0000-0000-000000000021');

insert into agronova_private.install_pivots (id, company_id, contract_id, code)
values ('35000000-0000-0000-0000-000000000041', '35000000-0000-0000-0000-000000000011',
  '35000000-0000-0000-0000-000000000031', 'G25');

insert into agronova_private.install_digest_config (contract_id, sender, vault_secret_name)
values ('35000000-0000-0000-0000-000000000031', 'Digest <sender@example.invalid>', 'test_install_digest');

insert into agronova_private.install_issues (company_id, contract_id, pivot_id, title, due_on, blocking, resolved_at)
select '35000000-0000-0000-0000-000000000011'::uuid, '35000000-0000-0000-0000-000000000031'::uuid,
  '35000000-0000-0000-0000-000000000041'::uuid, i.title, i.due_on, i.blocking, i.resolved_at
from (values
  ('Due today', date '2026-12-06', true, null::timestamptz),
  ('Overdue', date '2026-12-05', false, null),
  ('Upcoming', date '2026-12-07', true, null),
  ('Closed', date '2026-12-04', true, now())
) as i(title, due_on, blocking, resolved_at);

set local role authenticated;
set local request.jwt.claim.sub = '35000000-0000-0000-0000-000000000001';
select pg_temp.assert_true(public.install_operator('35000000-0000-0000-0000-000000000031') =
  '{"id":"35000000-0000-0000-0000-000000000021","name":"Fatma"}', 'active operator is visible in their own company');
set local request.jwt.claim.sub = '35000000-0000-0000-0000-000000000002';
do $$
begin
  perform public.install_operator('35000000-0000-0000-0000-000000000031');
  raise exception 'Other company unexpectedly read the assigned operator';
exception when insufficient_privilege then null;
end
$$;
reset role;

do $$
declare
  v_contract constant uuid := '35000000-0000-0000-0000-000000000031';
  v_company constant uuid := '35000000-0000-0000-0000-000000000011';
  v_payload jsonb;
begin
  perform pg_temp.assert_true(not exists (
    select 1 from agronova_private.install_digest_recipients() where contract_id = v_contract
  ), 'digest is disabled by default');
  update agronova_private.install_digest_config set enabled = true where contract_id = v_contract;
  perform pg_temp.assert_true((select email from agronova_private.install_digest_recipients()
    where contract_id = v_contract) = 'digest-operator@example.invalid', 'only the designated verified employee receives mail');
  v_payload := agronova_private.install_digest_payload(
    v_company, v_contract, 'Test contract', '2026-12-06', 'digest-operator@example.invalid', 'sender@example.invalid');
  perform pg_temp.assert_true(
    v_payload -> 'to' = '["digest-operator@example.invalid"]' and
    strpos(v_payload ->> 'text', 'Overdue') < strpos(v_payload ->> 'text', 'Due today') and
    strpos(v_payload ->> 'text', 'Closed') = 0 and strpos(v_payload ->> 'text', 'Upcoming') = 0,
    'payload has the authorized recipient and only open due items');
end
$$;

select (to_regnamespace('net') is null and to_regnamespace('vault') is null) as can_run_mock \gset
\if :can_run_mock
select agronova_private.install_digest_run('2026-12-06 08:00 Africa/Cairo');
select pg_temp.assert_true(not exists (
  select 1 from agronova_private.install_digest_deliveries where contract_id = '35000000-0000-0000-0000-000000000031'
), 'optional networking dependencies do not produce fake deliveries');

create schema net;
create schema vault;
create table vault.decrypted_secrets (name text primary key, decrypted_secret text not null);
create table net.http_request_queue (
  id bigint generated always as identity primary key,
  url text not null,
  headers jsonb not null,
  body jsonb not null
);
create table net._http_response (id bigint, status_code integer, content text, created timestamptz default now());
create function net.http_post(
  url text, body jsonb default '{}', params jsonb default '{}',
  headers jsonb default '{}', timeout_milliseconds integer default 1000
) returns bigint language sql as $$
  insert into net.http_request_queue (url, headers, body) values ($1, $4, $2) returning id
$$;

do $$
declare
  v_contract constant uuid := '35000000-0000-0000-0000-000000000031';
  v_first net.http_request_queue;
  v_retry net.http_request_queue;
begin
  perform agronova_private.install_digest_run('2026-12-06 08:00 Africa/Cairo');
  perform pg_temp.assert_true((select count(*) from net.http_request_queue) = 0, 'missing Vault key prevents sends');
  insert into vault.decrypted_secrets values ('test_install_digest', 're_test_only');

  perform agronova_private.install_digest_run('2026-12-06 07:55 Africa/Cairo');
  perform pg_temp.assert_true((select count(*) from net.http_request_queue) = 0, 'Cairo morning window is respected');
  perform agronova_private.install_digest_run('2026-12-06 08:00 Africa/Cairo');
  perform agronova_private.install_digest_run('2026-12-06 08:01 Africa/Cairo');
  select * into strict v_first from net.http_request_queue;
  perform pg_temp.assert_true(v_first.url = 'https://api.resend.com/emails' and
    v_first.body -> 'to' = '["digest-operator@example.invalid"]' and v_first.headers ? 'Idempotency-Key',
    'first request sends one private digest');

  insert into net._http_response (id, status_code, content) values (v_first.id, 429, '{}');
  perform agronova_private.install_digest_run('2026-12-06 08:05 Africa/Cairo');
  perform pg_temp.assert_true((select count(*) from net.http_request_queue) = 1, 'retry backs off');
  perform agronova_private.install_digest_run('2026-12-06 08:10 Africa/Cairo');
  select * into strict v_retry from net.http_request_queue where id <> v_first.id;
  perform pg_temp.assert_true(v_retry.body = v_first.body and
    v_retry.headers ->> 'Idempotency-Key' = v_first.headers ->> 'Idempotency-Key', 'retry preserves body and key');

  insert into net._http_response (id, status_code, content) values (v_retry.id, 200, '{"id":"mock-email"}');
  perform agronova_private.install_digest_run('2026-12-06 08:15 Africa/Cairo');
  perform agronova_private.install_digest_run('2026-12-06 09:00 Africa/Cairo');
  perform pg_temp.assert_true((select count(*) from net.http_request_queue) = 2 and exists (
    select 1 from agronova_private.install_digest_deliveries where contract_id = v_contract
      and status = 'accepted' and attempts = 2 and provider_id = 'mock-email' and payload is null
  ), 'one accepted digest per operator, contract and date');

  update agronova_private.install_issues set resolved_at = now() where contract_id = v_contract;
  perform agronova_private.install_digest_run('2026-12-07 08:00 Africa/Cairo');
  perform pg_temp.assert_true((select count(*) from net.http_request_queue) = 2, 'closed issues stop delivery the next day');
  update agronova_private.install_issues set resolved_at = null where title = 'Upcoming' and contract_id = v_contract;
  update auth.users set email = 'digest-updated@example.invalid' where id = '35000000-0000-0000-0000-000000000001';
  perform agronova_private.install_digest_run('2026-12-07 08:05 Africa/Cairo');
  perform pg_temp.assert_true((select count(*) from net.http_request_queue) = 2,
    'mismatched employee and verified Auth emails suppress delivery');
end
$$;
\endif

rollback;
