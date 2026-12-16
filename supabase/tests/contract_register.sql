-- Disposable fixtures, separate from the phase 1 and concurrency checks.
begin;

create function pg_temp.assert_true(p_ok boolean, p_message text) returns void
language plpgsql as $$
begin
  if p_ok is not true then raise exception 'Assertion failed: %', p_message; end if;
end
$$;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

do $$
declare
  main_company uuid := (select id from public.companies where code = 'MAIN');
  other_company uuid := '10000000-0000-0000-0000-000000000111';
  first_id uuid := '30000000-0000-0000-0000-000000000111';
  page jsonb;
begin
  perform public.create_company(other_company, 'Other', 'OTHER');
  perform public.create_contract(first_id, main_company, '0007-A',
    'تَرْكِيبُ أَجْهِزَة الرّي', 'الشركة الحديثة', 'installation', 'active', 'Scope', '2026-11-19', null);
  perform public.create_contract(gen_random_uuid(), main_company, 'X_%',
    'Literal', 'Customer', 'installation', 'draft', '', null, null);
  perform public.create_contract(gen_random_uuid(), other_company, '0007-A',
    'Other company', 'Customer', 'installation', 'closed', 'Scope', null, null);
  for i in 1..65 loop
    perform public.create_contract(
      ('30000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
      main_company, 'REG-' || lpad(i::text, 3, '0'), 'Shared name',
      'Customer', 'installation', 'draft', '', null, null);
  end loop;

  page := public.list_contract_register(main_company, 'reg-', 'draft', 'title', true, 1, 30);
  perform pg_temp.assert_true(
    page->>'total' = '65' and page->>'page' = '1' and jsonb_array_length(page->'records') = 30,
    'filtered total and second page size'
  );
  perform pg_temp.assert_true(page->'records'->0->>'reference' = 'REG-031', 'stable ID tie break');
  perform pg_temp.assert_true(page->'records'->29->>'reference' = 'REG-060', 'stable final row');

  page := public.list_contract_register(main_company, 'REG-', 'draft', 'reference', false, 100, 30);
  perform pg_temp.assert_true(
    page->>'page' = '2' and page->'records'->0->>'reference' = 'REG-005',
    'out-of-bounds page clamps to the last page of descending results'
  );

  page := public.list_contract_register(main_company, '٠٠۰۷-a', null, 'reference', false, 0, 30);
  perform pg_temp.assert_true(page->>'total' = '1' and page->'records'->0->>'reference' = '0007-A',
    'Arabic and Persian digits match without changing the reference');

  page := public.list_contract_register(main_company, 'تركيب اجهزه الري', 'active', 'startDate', false, 0, 30);
  perform pg_temp.assert_true(page->>'total' = '1', 'Arabic title normalization');
  page := public.list_contract_register(main_company, 'الشركه', 'active', 'client', true, 0, 30);
  perform pg_temp.assert_true(page->>'total' = '1', 'Arabic client normalization');
  page := public.list_contract_register(main_company, '_%', null, 'reference', false, 0, 30);
  perform pg_temp.assert_true(page->>'total' = '1' and page->'records'->0->>'reference' = 'X_%',
    'underscores and percentages are literal');
  perform pg_temp.assert_true(public.count_contracts(main_company) = '{"draft": 66, "active": 1}'::jsonb,
    'status counts include all pages of the selected company');
  perform pg_temp.assert_true(
    public.find_contract_reference(main_company, ' 0007-a ')->>'id' = first_id::text,
    'duplicate lookup matches the existing reference uniqueness rule'
  );

  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000006', true);
  page := public.list_contract_register(main_company, '', null, 'reference', false, 0, 30);
  perform pg_temp.assert_true(page->>'total' = '0' and page->'records' = '[]'::jsonb,
    'an authenticated outsider receives no contract data');
  perform pg_temp.assert_true(public.count_contracts(main_company) = '{}'::jsonb,
    'an authenticated outsider receives no counts');
  perform pg_temp.assert_true(public.find_contract_reference(main_company, '0007-A') is null,
    'an authenticated outsider cannot resolve a reference');
end
$$;

set role anon;
do $$
begin
  perform public.list_contract_register(null, '', null, 'reference', false, 0, 30);
  raise exception 'Anonymous register execution unexpectedly succeeded';
exception when insufficient_privilege then
  null;
end
$$;

rollback;
