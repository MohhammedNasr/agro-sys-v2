begin;

create function pg_temp.assert_true(p_ok boolean, p_message text) returns void
language plpgsql as $$
begin
  if p_ok is not true then
    raise exception 'Assertion failed: %', p_message;
  end if;
end
$$;

insert into auth.users (id, email) values
  ('33000000-0000-0000-0000-000000000001', 'installation-admin@example.invalid'),
  ('33000000-0000-0000-0000-000000000002', 'installation-operator@example.invalid'),
  ('33000000-0000-0000-0000-000000000003', 'installation-viewer@example.invalid'),
  ('33000000-0000-0000-0000-000000000004', 'installation-other@example.invalid');

insert into public.companies (id, name, code) values
  ('33000000-0000-0000-0000-000000000011', 'Installation test company', 'INSTALLATION-TEST'),
  ('33000000-0000-0000-0000-000000000012', 'Other installation company', 'INSTALLATION-OTHER');

insert into public.employees (id, company_id, user_id, name, email, role) values
  ('33000000-0000-0000-0000-000000000021', '33000000-0000-0000-0000-000000000011',
   '33000000-0000-0000-0000-000000000001', 'Admin', 'installation-admin@example.invalid', 'admin'),
  ('33000000-0000-0000-0000-000000000022', '33000000-0000-0000-0000-000000000011',
   '33000000-0000-0000-0000-000000000002', 'Fatma', 'installation-operator@example.invalid', 'employee'),
  ('33000000-0000-0000-0000-000000000023', '33000000-0000-0000-0000-000000000011',
   '33000000-0000-0000-0000-000000000003', 'Viewer', 'installation-viewer@example.invalid', 'viewer'),
  ('33000000-0000-0000-0000-000000000024', '33000000-0000-0000-0000-000000000012',
   '33000000-0000-0000-0000-000000000004', 'Other', 'installation-other@example.invalid', 'admin');

insert into public.contracts (id, company_id, reference, title, client, kind, status, scope) values
  ('33000000-0000-0000-0000-000000000031', '33000000-0000-0000-0000-000000000011',
   'INSTALLATION-TEST-1', 'Test contract', 'Customer', 'installation', 'active', 'Installation'),
  ('33000000-0000-0000-0000-000000000032', '33000000-0000-0000-0000-000000000011',
   'INSTALLATION-TEST-2', 'Second contract', 'Customer', 'installation', 'active', 'Installation');

insert into agronova_private.install_pivots
  (id, company_id, contract_id, code, installed, electrical, held, coico_status, data) values
  ('33000000-0000-0000-0000-000000000041', '33000000-0000-0000-0000-000000000011',
   '33000000-0000-0000-0000-000000000031', 'H119', true, false, false, 'Batch 3',
   '{"install_date_review":true, "wet_recorded":true, "raw":{"P":"226","Q":"In Progress"}}'),
  ('33000000-0000-0000-0000-000000000042', '33000000-0000-0000-0000-000000000011',
   '33000000-0000-0000-0000-000000000031', 'G25', true, true, false, null, '{}'),
  ('33000000-0000-0000-0000-000000000043', '33000000-0000-0000-0000-000000000011',
   '33000000-0000-0000-0000-000000000031', 'O201', false, false, true, null, '{}');

set local role authenticated;
set local request.jwt.claim.sub = '33000000-0000-0000-0000-000000000001';

do $$
declare
  v_contract constant uuid := '33000000-0000-0000-0000-000000000031';
  v_other_contract constant uuid := '33000000-0000-0000-0000-000000000032';
  v_review constant uuid := '33000000-0000-0000-0000-000000000041';
  v_missing constant uuid := '33000000-0000-0000-0000-000000000042';
  v_held constant uuid := '33000000-0000-0000-0000-000000000043';
  v_request uuid := gen_random_uuid();
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_patch jsonb;
  v_result jsonb;
  v_created jsonb;
  v_issue jsonb;
  v_document jsonb;
begin
  perform pg_temp.assert_true(public.install_page(v_contract, '', 'all', null, null, null, null, 0, 20)
    ->> 'can_edit' = 'false', 'company admins require an explicit operator assignment to edit');
  begin
    perform public.install_save(v_contract, v_missing, 1, gen_random_uuid(), '{"electrical":true}');
    raise exception 'Unassigned admin unexpectedly edited a point';
  exception when insufficient_privilege then null;
  end;
  perform public.install_assign_operator(v_contract, '33000000-0000-0000-0000-000000000022');

  perform set_config('request.jwt.claim.sub', '33000000-0000-0000-0000-000000000002', true);
  perform pg_temp.assert_true(public.install_worklist(v_contract, 0, 20) ->> 'missing_dates' = '1',
    'ambiguous imported date is excluded from missing date count');
  perform pg_temp.assert_true(public.install_page(v_contract, '', 'date_review', null, null, null, null, 0, 20)
    ->> 'total' = '1', 'ambiguous imported date has a separate review filter');
  perform pg_temp.assert_true(public.install_page(v_contract, '', 'wet', null, null, null, null, 0, 20)
    ->> 'total' = '1', 'raw wet test counts in cumulative historic totals');

  v_result := public.install_save(v_contract, v_review, 1, gen_random_uuid(), '{"serial":" A-20 "}');
  perform pg_temp.assert_true(v_result ->> 'serial' = 'A-20' and v_result ->> 'coico_status' = 'Batch 3'
    and v_result -> 'data' -> 'raw' ->> 'P' = '226', 'unrelated edits preserve imported anomalies and original values');
  v_patch := jsonb_build_object('installed_on', v_today - 10, 'wet_on', null, 'foe_on', v_today - 7,
    'event_on', v_today - 7, 'source', 'WhatsApp');
  v_result := public.install_save(v_contract, v_review, 2, v_request, v_patch);
  perform pg_temp.assert_true(v_result = public.install_save(v_contract, v_review, 2, v_request, v_patch),
    'an identical save retries without a stale error or additional event');
  perform pg_temp.assert_true(v_result ->> 'version' = '3' and v_result -> 'data' -> 'wet_recorded' = 'false'
    and not ((v_result -> 'data') ? 'install_date_review'), 'corrections clear imported flags');
  begin
    perform public.install_save(v_contract, v_review, 2, gen_random_uuid(), '{"serial":"B21"}');
    raise exception 'Stale update unexpectedly succeeded';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'This record has changed%' then raise; end if;
  end;
  begin
    perform public.install_save(v_contract, v_review, 3, v_request, '{"serial":"B21"}');
    raise exception 'A request ID was reused with different values';
  exception when unique_violation then null;
  end;

  begin
    perform public.install_save(v_contract, v_held, 1, gen_random_uuid(), '{"held":false}');
    raise exception 'A hold was cleared without a release';
  exception when invalid_parameter_value then null;
  end;
  v_result := public.install_save(v_contract, v_held, 1, gen_random_uuid(),
    jsonb_build_object('held', false, 'hold_release_on', v_today, 'hold_release_reference', 'Release 7'));
  perform pg_temp.assert_true(v_result ->> 'held' = 'false', 'recorded release clears the hold');
  v_created := public.install_create(v_contract, gen_random_uuid(), 'O220', 'O2', null, '420', 'Contractor', null);
  perform pg_temp.assert_true(v_created ->> 'code' = 'O220', 'assigned operator can add a new point');
  begin
    perform public.install_create(v_contract, gen_random_uuid(), ' o220 ', null, null, null, null, null);
    raise exception 'A duplicate normalized point was accepted';
  exception when unique_violation then null;
  end;
  perform pg_temp.assert_true(public.install_set_contractor_group(v_contract, 'Contractor', 'ug') ->> 'Contractor' = 'ug',
    'assigned operator can map an existing contractor');
  v_issue := public.install_issue(v_contract, v_review, gen_random_uuid(), null, 'Blocking', null, true, false);
  perform public.install_issue(v_contract, v_review, gen_random_uuid(), null, 'Tomorrow', null, false, false);
  perform pg_temp.assert_true(public.install_worklist(v_contract, 0, 1) -> 'rows' -> 0 ->> 'id' = v_issue ->> 'id',
    'blocking issue is due today and orders before upcoming work');
  v_result := public.install_issue(v_contract, v_review, gen_random_uuid(), (v_issue ->> 'id')::uuid, null, null, null, true);
  perform pg_temp.assert_true(v_result ->> 'resolved' = 'true' and public.install_worklist(v_contract, 0, 10)
    ->> 'total' = '1', 'resolving one issue leaves the other open');

  begin
    perform public.install_attach(v_contract, gen_random_uuid(), 'coico', array[v_review, v_missing],
      'signed.pdf', 'application/pdf', 'JVBERi0=');
    raise exception 'Sign-off unexpectedly accepted a point without a handover date';
  exception when invalid_parameter_value then null;
  end;
  perform public.install_save(v_contract, v_missing, 1, gen_random_uuid(), jsonb_build_object('foe_on', v_today - 5));
  v_request := gen_random_uuid();
  v_document := public.install_attach(v_contract, v_request, 'coico', array[v_review, v_missing, v_missing],
    'signed.pdf', 'application/pdf', 'JVBERi0=');
  perform pg_temp.assert_true(public.install_attach(v_contract, v_request, 'coico', array[v_missing, v_review],
    'signed.pdf', 'application/pdf', 'JVBERi0=') = v_document, 'unordered duplicate links retry the same document');
  perform public.install_attach(v_contract, gen_random_uuid(), 'coico', array[v_review],
    'second.pdf', 'application/pdf', 'JVBERi0=');
  perform pg_temp.assert_true(public.install_page(v_contract, '', 'coico_signed', null, null, null, null, 0, 20)
    ->> 'total' = '2', 'a replacement certificate counts each point only once');
  perform pg_temp.assert_true(jsonb_array_length(public.install_detail(v_contract, v_missing) -> 'documents') = 1,
    'one shared document is visible on the second point without leaking its contents in the metadata');
  perform pg_temp.assert_true(public.install_document(v_contract, (v_document ->> 'id')::uuid) ->> 'base64' = 'JVBERi0=',
    'an authorized reader can retrieve the file bytes');
  begin
    perform public.install_document(v_other_contract, (v_document ->> 'id')::uuid);
    raise exception 'A document leaked between contracts';
  exception when no_data_found then null;
  end;

  perform set_config('request.jwt.claim.sub', '33000000-0000-0000-0000-000000000003', true);
  perform pg_temp.assert_true(public.install_detail(v_contract, v_review) ->> 'can_edit' = 'false',
    'the company viewer can read only');
  begin
    perform public.install_assign_operator(v_contract, '33000000-0000-0000-0000-000000000023');
    raise exception 'A viewer unexpectedly assigned themselves';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claim.sub', '33000000-0000-0000-0000-000000000004', true);
  begin
    perform public.install_page(v_contract, null, null, null, null, null, null, 0, 20);
    raise exception 'A different company unexpectedly read the installation register';
  exception when insufficient_privilege then null;
  end;
end
$$;

do $$
declare
  contract constant uuid := '33000000-0000-0000-0000-000000000031';
  request uuid := gen_random_uuid();
  fields jsonb := '{"code":"INTAKE-TEST","zone":"G","zim_inspector":"اختبار","zim_dry":true,"zim_dry_on":"2026-01-01","check_wet":true,"foe_on":"2026-01-02","transported":true,"transport_on":"2026-01-01","issues":"فحص قطعة"}';
  result jsonb;
  detail jsonb;
  cert jsonb := '{"filename":"test.pdf","mime":"application/pdf","pivots":[],"base64":"JVBERi0="}';
begin
  perform set_config('request.jwt.claim.sub','33000000-0000-0000-0000-000000000002',true);
  result := public.install_intake(contract,request,fields,cert);
  perform pg_temp.assert_true(result=public.install_intake(contract,request,fields,cert),'one replay returns the same pivot');
  detail := public.install_detail(contract,(result->>'id')::uuid);
  perform pg_temp.assert_true(detail#>>'{pivot,data,zim_inspector}'='اختبار' and detail#>>'{pivot,dry_on}'='2026-01-01'
    and detail#>>'{pivot,data,wet_recorded}'='true' and detail#>>'{pivot,coico_signed}'='true'
    and jsonb_array_length(detail->'issues')=1 and jsonb_array_length(detail->'documents')=1,'stages, issues and evidence saved once');
  begin
    perform public.install_intake(contract,gen_random_uuid(),'{"code":"ROLLBACK-TEST","installed":true}',null);
    raise exception 'Missing date accepted';
  exception when invalid_parameter_value then null;
  end;
  perform pg_temp.assert_true(public.install_page(contract,'ROLLBACK-TEST','all',null,null,null,null,0,10)->>'total'='0','failed stage rolls back point');
  perform set_config('request.jwt.claim.sub','33000000-0000-0000-0000-000000000003',true);
  begin
    perform public.install_intake(contract,gen_random_uuid(),'{"code":"DENIED"}',null);
    raise exception 'Viewer intake accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;
