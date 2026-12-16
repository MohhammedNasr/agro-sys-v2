-- Run via local.sh. All fixture data belongs to its disposable cluster.
begin;

create function pg_temp.check(p_result boolean, p_message text) returns void
language plpgsql as $$
begin
  if p_result is distinct from true then
    raise exception 'Assertion failed: %', p_message;
  end if;
end
$$;

create function pg_temp.expect_error(p_sql text, p_code text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlstate = p_code then return; end if;
    raise;
  end;
  raise exception 'Expected SQLSTATE % for %', p_code, p_sql;
end
$$;

set role anon;
do $$
begin
  perform pg_temp.expect_error('select * from public.companies', '42501');
  perform pg_temp.expect_error('select public.claim_employees()', '42501');
end
$$;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000006';
do $$
begin
  perform pg_temp.check((select count(*) = 0 from public.companies), 'unrostered access');
  perform pg_temp.expect_error(
    $q$select public.create_company('10000000-0000-0000-0000-000000000002', 'Other', 'OTHER')$q$,
    '42501'
  );
end
$$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
do $admin$
declare
  v_main uuid := (select id from public.companies where code = 'MAIN');
  v_other uuid := '10000000-0000-0000-0000-000000000002';
  v_manager uuid := '20000000-0000-0000-0000-000000000002';
  v_employee uuid := '20000000-0000-0000-0000-000000000003';
  v_viewer uuid := '20000000-0000-0000-0000-000000000004';
  v_contract uuid := '30000000-0000-0000-0000-000000000001';
  v_own_id uuid := (select id from public.employees where company_id = v_main);
  v_draft uuid := '30000000-0000-0000-0000-000000000004';
begin
  perform pg_temp.check(v_main is not null, 'bootstrap workspace visible');
  perform pg_temp.expect_error(
    'update public.companies set name = ''Direct write''', '42501');
  perform pg_temp.expect_error(
    format('select agronova_private.accept_create(''company'', %L, ''[]'')', v_other), '42501');

  perform pg_temp.check(public.create_company(v_other, 'Other', 'OTHER') = v_other, 'new workspace');
  perform public.update_company(v_other, 1, 'Other Updated', 'OTHER');
  perform public.create_company(v_other, 'Other', 'OTHER');
  perform pg_temp.check((select name = 'Other Updated' from public.companies where id = v_other),
    'replay preserved subsequent company edit');
  perform pg_temp.expect_error(
    format('select public.update_company(%L, 1, ''Stale'', ''OTHER'')', v_other), 'P0001');
  perform pg_temp.expect_error(
    format('select public.create_company(%L, ''Changed'', ''OTHER'')', v_other), '23505');
  perform pg_temp.expect_error(
    $$select public.create_company('10000000-0000-0000-0000-000000000003', 'Duplicate', ' other ')$$,
    '23505');

  perform public.create_employee(v_manager, v_main, 'Manager', ' Manager@Example.Test ', 'manager');
  perform public.create_employee(v_manager, v_main, 'Manager', 'manager@example.test', 'manager');
  perform public.create_employee(v_employee, v_main, 'Employee', 'employee@example.test', 'employee');
  perform public.create_employee(v_viewer, v_main, 'Viewer', 'viewer@example.test', 'viewer');
  perform public.create_employee('20000000-0000-0000-0000-000000000005', v_main,
    'Unverified', 'unverified@example.test', 'admin');
  perform pg_temp.expect_error(format(
    $$select public.create_employee('20000000-0000-0000-0000-000000000006', %L, 'Duplicate',
      'MANAGER@example.test', 'viewer')$$, v_main), '23505');
  perform pg_temp.expect_error(
    format('select public.update_employee(%L, 1, ''Main Administrator'', ''viewer'', true)', v_own_id),
    '23514');

  perform public.create_contract(v_contract, v_main, ' INSTALL-1 ', 'Main Contract',
    'Customer', 'installation', 'draft', 'Install pivot', '2026-11-01', null);
  perform public.create_contract('30000000-0000-0000-0000-000000000002', v_other,
    'install-1', 'Other Contract', 'Customer', 'installation', 'draft', 'Install pivot', null, null);
  perform pg_temp.expect_error(format(
    $$select public.create_contract('30000000-0000-0000-0000-000000000003', %L, 'install-1',
      'Duplicate', 'Customer', 'installation', 'draft', 'Install pivot', null, null)$$, v_main),
    '23505');
  perform pg_temp.expect_error(format(
    $$select public.create_contract('30000000-0000-0000-0000-000000000003', %L, 'BAD-DATES',
      'Invalid', 'Customer', 'installation', 'draft', 'Install pivot', '2026-11-02', '2026-11-01')$$,
    v_main), '23514');
  -- Use the other company so this draft does not change the manager's read fixture.
  perform public.create_contract(v_draft, v_other, 'EARLY-DRAFT', 'Initial Registration',
    '', 'installation', 'draft', '', null, null);
  perform pg_temp.check((
    select client = '' and scope = '' and start_date is null and end_date is null
    from public.contracts where id = v_draft
  ), 'sparse draft fields persist');
  perform pg_temp.expect_error(format(
    $$select public.update_contract(%L, 1, 'EARLY-DRAFT', 'Initial Registration',
      '', 'active', '', null, null)$$, v_draft), '23514');
  perform pg_temp.expect_error(format(
    $$select public.update_contract(%L, 1, 'EARLY-DRAFT', 'Initial Registration',
      E'\t', 'closed', 'Install pivot', null, null)$$, v_draft), '23514');
  perform pg_temp.expect_error(format(
    $$select public.update_contract(%L, 1, 'EARLY-DRAFT', 'Initial Registration',
      'Customer', 'active', ' ', null, null)$$, v_draft), '23514');
  perform public.update_contract(v_draft, 1, 'EARLY-DRAFT', 'Initial Registration',
    'Customer', 'active', 'Install pivot', null, null);
  perform pg_temp.check((
    select status = 'active' and version = 2 from public.contracts where id = v_draft
  ), 'draft can activate after both details are filled');
  perform pg_temp.check((select count(*) = 0 from public.contract_history),
    'creating a contract does not create history');
end
$admin$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000005';
select public.claim_employees();
do $$
begin
  perform pg_temp.check((select count(*) = 0 from public.companies), 'unverified Auth cannot claim');
end
$$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select public.claim_employees();
select public.claim_employees();
do $manager$
declare
  v_main uuid := (select id from public.companies);
  v_contract uuid := '30000000-0000-0000-0000-000000000001';
  v_other_contract uuid := '30000000-0000-0000-0000-000000000002';
  v_goal uuid := '40000000-0000-0000-0000-000000000001';
  v_history uuid := '50000000-0000-0000-0000-000000000001';
begin
  perform pg_temp.check((select count(*) = 1 from public.companies), 'manager company isolation');
  perform pg_temp.check((select count(*) = 5 from public.employees), 'manager directory visibility');
  perform pg_temp.check((select count(*) = 1 from public.contracts), 'manager contract isolation');
  perform pg_temp.check((select version = 2 from public.employees where user_id = auth.uid()),
    'matched claim version advances once');
  perform pg_temp.expect_error(format(
    $$select public.create_employee(gen_random_uuid(), %L, 'Unauthorized', 'x@example.test', 'admin')$$,
    v_main), '42501');
  perform pg_temp.expect_error(format(
    $$select public.update_employee(%L, 2, 'Unauthorized', 'admin', true)$$,
    '20000000-0000-0000-0000-000000000002'), '42501');
  perform pg_temp.expect_error(format(
    $$select public.add_contract_goal(%L, %L, 'Cross-tenant', '', null)$$, v_goal, v_other_contract),
    '42501');

  perform public.update_contract(v_contract, 1, 'INSTALL-1', 'Updated', 'Customer',
    'active', 'Install pivot', '2026-11-01', null);
  perform public.create_contract(v_contract, v_main, 'INSTALL-1', 'Main Contract',
    'Customer', 'installation', 'draft', 'Install pivot', '2026-11-01', null);
  perform pg_temp.expect_error(format(
    $$select public.update_contract(%L, 1, 'INSTALL-1', 'Stale', 'Customer',
      'active', 'Install pivot', '2026-11-01', null)$$, v_contract), 'P0001');
  perform pg_temp.check((select title = 'Updated' and version = 2 from public.contracts),
    'stale edit and replay preserved current contract');

  perform public.add_contract_goal(v_goal, v_contract, 'Deliver pivot', 'Agreed scope', '2026-11-30');
  perform public.add_contract_goal(v_goal, v_contract, 'Deliver pivot', 'Agreed scope', '2026-11-30');
  perform pg_temp.expect_error(format(
    $$select public.add_contract_goal(%L, %L, 'Changed goal', 'Agreed scope', '2026-11-30')$$,
    v_goal, v_contract), '23505');
  perform public.add_contract_history(v_history, v_contract, 'Survey conducted', 'Prior survey',
    '2026-10-05', 'Certificate 10');
  perform public.add_contract_history(v_history, v_contract, 'Survey conducted', 'Prior survey',
    '2026-10-05', 'Certificate 10');
  perform pg_temp.check((select count(*) = 1 from public.contract_goals), 'one goal after replay');
  perform pg_temp.check((select count(*) = 1 from public.contract_history), 'one entry after replay');
end
$manager$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003';
select public.claim_employees();
do $$
begin
  perform pg_temp.check((select count(*) = 1 from public.employees), 'employee own entry only');
  perform pg_temp.check((select count(*) = 1 from public.contract_history), 'employee can read deal');
end
$$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000004';
select public.claim_employees();
do $viewer$
begin
  perform pg_temp.check((select count(*) = 1 from public.employees), 'viewer own entry only');
  perform pg_temp.check((select count(*) = 1 from public.contract_goals), 'viewer can read goal');
  perform pg_temp.expect_error(
    $$select public.add_contract_history(gen_random_uuid(), '30000000-0000-0000-0000-000000000001',
      'Unauthorized', '', '2026-11-10', 'Certificate')$$, '42501');
end
$viewer$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
do $$
declare
  v_manager uuid := '20000000-0000-0000-0000-000000000002';
begin
  perform public.update_employee(v_manager, 2, 'Manager', 'manager', false);
  perform pg_temp.expect_error(
    format('select public.update_employee(%L, 2, ''Manager'', ''admin'', true)', v_manager),
    'P0001');
end
$$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select public.claim_employees();
do $$
begin
  perform pg_temp.check((select count(*) = 0 from public.companies), 'revoked company read');
  perform pg_temp.check((select count(*) = 0 from public.employees), 'revoked directory read');
  perform pg_temp.check((select count(*) = 0 from public.contracts), 'revoked contract read');
  perform pg_temp.check((select count(*) = 0 from public.contract_goals), 'revoked goals read');
  perform pg_temp.check((select count(*) = 0 from public.contract_history), 'revoked history read');
end
$$;

reset role;
do $tenant$
declare
  v_other uuid := (select id from public.companies where code = 'OTHER');
begin
  perform pg_temp.expect_error(format(
    $$insert into public.contract_goals (id, company_id, contract_id, title)
      values (gen_random_uuid(), %L, '30000000-0000-0000-0000-000000000001', 'Invalid tenant')$$,
    v_other), '23503');
end
$tenant$;

rollback;
