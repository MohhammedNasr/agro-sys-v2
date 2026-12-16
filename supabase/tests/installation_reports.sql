-- Verify opening counts, event attribution, drill-down parity and access.
begin;
create temp table installation_report_fixture as
select c.id company, gen_random_uuid() contract, e.id operator
from public.companies c
join public.employees e on e.company_id = c.id
where c.code = 'MAIN' and e.user_id = '00000000-0000-0000-0000-000000000001';
grant select on installation_report_fixture to authenticated;

insert into auth.users (id, email, email_confirmed_at)
values ('00000000-0000-0000-0000-000000000070', 'report-viewer@example.test', now());
insert into public.employees (id, company_id, user_id, name, email, role)
select gen_random_uuid(), company, '00000000-0000-0000-0000-000000000070',
  'Report viewer', 'report-viewer@example.test', 'viewer'
from installation_report_fixture;

insert into public.contracts (id, company_id, reference, title, client, kind, status, scope)
select contract, company, 'REPORT-FIXTURE', 'Install test', 'Future of Egypt', 'installation', 'active', 'Report fixture'
from installation_report_fixture;

insert into agronova_private.install_settings (contract_id, company_id, operator_id, target)
select contract, company, operator, 1700 from installation_report_fixture;

insert into agronova_private.install_pivots (
  company_id, contract_id, code, zone, contractor, installed_contractor,
  installed, installed_on, electrical, held, foe_on, dry_on, wet_on, data
)
select company, contract, v.*
from installation_report_fixture
cross join (values
  ('O1-01', 'O1', 'New contractor', 'UG company', true, date '2026-11-03',
    true, false, date '2026-11-05', date '2026-11-03', null::date, '{}'::jsonb),
  ('O2-01', 'O2', 'Another company', 'Another company', true, null,
    false, false, date '2026-11-05', null, null, '{"dry_recorded":true,"wet_recorded":true}'::jsonb),
  ('O2-02', 'O2', 'Not Assigned', null, false, null, false, true, null, null, null, '{}'::jsonb),
  ('O3-01', 'O3', 'Not Assigned', 'Not Assigned', true, date '2026-11-04',
    true, false, null, null, date '2026-11-04', '{}'::jsonb)
) v;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

do $$
declare
  v_contract uuid;
  v_all jsonb;
  v_period jsonb;
  v_points jsonb;
  v_matrix jsonb;
begin
  select contract into strict v_contract from installation_report_fixture;
  v_all := public.installation_report(v_contract, 'summary');
  if v_all->'totals' is distinct from '{
    "assigned":2,"received":4,"installed":3,"remaining":1,"dry":2,"wet":2,
    "handover":2,"coico_signed":0,"electricity_pending":1,"held":1,"undated_installation":1
  }'::jsonb or v_all->'progress' is distinct from '{"target":1700,"registered":4,"installed":3}'::jsonb then
    raise exception 'wrong opening summary: %', v_all;
  end if;

  v_period := public.installation_report(v_contract, 'summary', null, null, '2026-11-03', '2026-11-04');
  if v_period->'totals' is distinct from '{
    "assigned":2,"received":4,"installed":2,"remaining":1,"dry":1,"wet":1,
    "handover":0,"coico_signed":0,"electricity_pending":1,"held":1,"undated_installation":1
  }'::jsonb or v_period->'progress' is distinct from v_all->'progress' then
    raise exception 'wrong date-filtered summary: %', v_period;
  end if;

  v_matrix := public.installation_report(v_contract, 'matrix', 'O2', 'Another company');
  v_points := public.installation_report_points(v_contract, 'matrix', 'installed', 'O2', 'Another company');
  if v_points->>'total' is distinct from v_matrix#>>'{totals,installed}' or
      v_points#>>'{points,0,code}' is distinct from 'O2-01' then
    raise exception 'installation matrix/drill mismatch: % %', v_matrix, v_points;
  end if;

  v_matrix := public.installation_report(v_contract, 'matrix', 'O3', 'غير مسند');
  v_points := public.installation_report_points(v_contract, 'matrix', 'installed', 'O3', 'غير مسند');
  if v_points->>'total' is distinct from v_matrix#>>'{totals,installed}' or
      v_points#>>'{points,0,code}' is distinct from 'O3-01' then
    raise exception 'unassigned matrix/drill mismatch: % %', v_matrix, v_points;
  end if;

  perform public.install_set_contractor_group(v_contract, 'UG company', 'ug');
  v_matrix := public.installation_report(v_contract, 'handover', null, 'UG', '2026-11-05', '2026-11-05');
  v_points := public.installation_report_points(v_contract, 'handover', 'handover', null, 'UG', '2026-11-05', '2026-11-05');
  if v_matrix#>>'{totals,installed}' is distinct from '0' or
      v_matrix#>>'{totals,handover}' is distinct from '1' or
      v_points->>'total' is distinct from v_matrix#>>'{totals,handover}' or
      v_points#>>'{points,0,code}' is distinct from 'O1-01' then
    raise exception 'commissioned date/group drill mismatch: % %', v_matrix, v_points;
  end if;

  v_points := public.installation_report_points(
    v_contract, 'handover', 'handover', null, null, '2026-11-05', '2026-11-05', 1, 1
  );
  if v_points->>'total' is distinct from '2' or v_points#>>'{points,0,code}' is distinct from 'O2-01'
       or jsonb_array_length(v_points->'points') <> 1 then
    raise exception 'incorrect pagination: %', v_points;
  end if;

  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000070', true);
  if public.installation_report(v_contract, 'handover')->>'can_map' is distinct from 'false' then
    raise exception 'viewer can map contractor groups';
  end if;

  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000006', true);
  begin
    perform public.installation_report(v_contract, 'summary');
    raise exception 'cross-company summary allowed';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.installation_report_points(v_contract, 'summary', 'installed');
    raise exception 'cross-company drill allowed';
  exception when insufficient_privilege then null;
  end;
end
$$;

set local role anon;
do $$
begin
  if has_function_privilege('public.installation_report(uuid,text,text,text,date,date)', 'execute') or
      has_function_privilege('public.installation_report_points(uuid,text,text,text,text,date,date,integer,integer)', 'execute') then
    raise exception 'anonymous caller can execute installation report';
  end if;
end
$$;
rollback;
