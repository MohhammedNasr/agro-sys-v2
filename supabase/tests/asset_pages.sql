-- Included in asset_books.sql. Test pages against mixed non-asset operations,
-- two accounting books, numbers that sort differently as strings and distinct
-- states, using the same public operation RPC as the app.
savepoint asset_pages;
reset role;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $fixtures$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  actor uuid:=auth.uid();
  b jsonb;
begin
  assert not has_function_privilege('authenticated','agronova_private.asset_page(uuid,jsonb)','execute');
  assert not has_table_privilege('authenticated','agronova_private.asset_operation_rows','select');
  insert into public.employees(id,company_id,user_id,name,email,role) values
    (gen_random_uuid(),c,'00000000-0000-0000-0000-000000000002','Finance','manager@example.test','manager');
  select body into strict b from agronova_private.finance_items where company_id=c and kind='asset' and body->>'number'='A1';
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
    select c,'book','Extra','active',body,actor,actor from agronova_private.finance_items
      where company_id=c and kind='book' and code='AgroNova Book';
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
    select c,'asset','Example '||i,'new',b||jsonb_build_object('number',i::text,'origin','Warehouse',
      'description','أثاث','serial','X-'||i,'invoice','INV-'||i,'supplier','Alex','project','A','po','PO-1'),actor,actor
    from generate_series(41,1,-1) i;
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by) values
    (c,'asset','S','hold',b||'{"number":"01"}'::jsonb,actor,actor),
    (c,'asset','T','posted',b||'{"number":"100"}'::jsonb,actor,actor),
    (c,'asset','U','retired',b||'{"number":"050"}'::jsonb,actor,actor),
    (c,'asset','V','new',b||'{"number":"ABC","serial":"X-10","book":"Extra"}'::jsonb,actor,actor),
    (c,'event','W','posted',b||'{"number":"100","action":"move"}'::jsonb,actor,actor);
end $fixtures$;
set local role authenticated;
do $pages$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  q jsonb:='{"assetView":"asset","book":"AgroNova Book","limit":500}';
  a jsonb;
  b jsonb;
  d jsonb;
  k text;
begin
  -- Company and role checks are unchanged for every new op_list variant.
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
  perform pg_temp.expect_error('op_list',q,'access_denied');
  perform pg_temp.expect_error('op_list','{"assetJournal":1}','access_denied');
  perform pg_temp.expect_error('op_list','{"assetMetadata":"AgroNova Book"}','access_denied');
  perform pg_temp.expect_error('op_list','{"assetNumbers":["1"],"book":"AgroNova Book"}','access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
  begin
    perform public.finance_operations(gen_random_uuid(),'op_list',q);
    raise exception 'cross-company read';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  perform pg_temp.expect_error('op_list','{"assetJournal":"1"}','op_invalid');
  perform pg_temp.expect_error('op_list','{"assetJournal":1}','stale');
  assert jsonb_typeof(public.finance_operations(c,'op_list'))='array';
  a:=public.finance_operations(c,'op_list',q);
  assert jsonb_array_length(a->'books')=2 and a->>'book'='AgroNova Book';
  assert jsonb_array_length(a->'rows')=20 and a#>>'{rows,0,body,number}'='01'
    and a#>>'{rows,1,body,number}'='1' and a#>>'{rows,-1,body,number}'='19';
  assert a#>'{rows,0}' ?& array['id','version','catalogId','catalogVersion','catalogNumber','journal_status']
    and not (a#>'{rows,0}') ?| array['company_id','created_by','updated_by'];
  b:=public.finance_operations(c,'op_list',q||jsonb_build_object('cursor',a->'next'));
  d:=public.finance_operations(c,'op_list',q||jsonb_build_object('cursor',b->'next'));
  assert jsonb_array_length(b->'rows')=20 and b#>>'{rows,0,body,number}'='20'
    and d#>>'{rows,0,body,number}'='40' and d#>>'{rows,2,body,number}'='A1'
    and d#>>'{rows,-1,body,number}'='A3' and jsonb_array_length(d->'rows')=5 and d->'next'='null';
  assert (select count(distinct t->>'id')=45 from jsonb_array_elements((a->'rows')||(b->'rows')||(d->'rows')) t);
  perform pg_temp.expect_error('op_list',q||jsonb_build_object('cursor',a->'next','book','Extra'),'op_invalid');
  perform pg_temp.expect_error('op_list',q||'{"assetView":"order"}'::jsonb,'op_invalid');
  perform pg_temp.expect_error('op_list',q||'{"filters":{"code":"X"}}'::jsonb,'op_invalid');
  a:=public.finance_operations(c,'op_list',q||'{"assetView":"source","search":"اثاث","filters":{"supplier":"alex","invoice":"inv-٤١","po":"PO-1","project":"A"}}'::jsonb);
  assert jsonb_array_length(a->'rows')=1 and a#>>'{rows,0,body,number}'='41' and a->'next'='null';
  a:=public.finance_operations(c,'op_list',q-'book');
  assert a->>'book'='Extra' and jsonb_array_length(a->'rows')=1 and a#>>'{rows,0,body,number}'='ABC';
  a:=public.finance_operations(c,'op_list',q||'{"queue":"hold"}'::jsonb);
  assert jsonb_array_length(a->'rows')=1 and a#>>'{rows,0,body,number}'='01';
  a:=public.finance_operations(c,'op_list',q||'{"assetView":"inquiry"}'::jsonb);
  assert jsonb_array_length(a->'rows')=2 and a#>>'{rows,0,state}'='retired' and a#>>'{rows,1,state}'='posted';
  foreach k in array array['depreciation','move','adjust','disposal','event'] loop
    a:=public.finance_operations(c,'op_list',q||jsonb_build_object('assetView',k));
    assert jsonb_array_length(a->'rows')=1 and a#>>'{rows,0,body,number}'='100'
      and (a#>>'{rows,0,kind}'='event')=(k='event');
  end loop;
  foreach k in array array['category','book'] loop
    a:=public.finance_operations(c,'op_list',q||jsonb_build_object('assetView',k,'limit',1));
    b:=public.finance_operations(c,'op_list',q||jsonb_build_object('assetView',k,'limit',1,'cursor',a->'next'));
    assert jsonb_array_length(a->'rows')=1 and jsonb_array_length(b->'rows')=1 and b->'next'='null'
      and (a#>>'{rows,0,id}')::bigint>(b#>>'{rows,0,id}')::bigint;
  end loop;
  a:=public.finance_operations(c,'op_list','{"assetMetadata":"AgroNova Book"}');
  assert jsonb_array_length(a)=2 and a#>>'{0,kind}'='category' and a#>>'{1,kind}'='category';
  assert public.finance_operations(c,'op_list','{"assetMetadata":"Extra"}')='[]';
  a:=public.finance_operations(c,'op_list','{"book":"AgroNova Book","assetNumbers":["x-10","X-10","a2","41"]}');
  assert jsonb_array_length(a)=3 and a @> '[{"body":{"number":"10"}},{"body":{"number":"A2"}},{"body":{"number":"41"}}]';
  assert public.finance_operations(c,'op_list','{"book":"AgroNova Book","assetNumbers":[""]}')='[]';
  assert jsonb_array_length(public.finance_operations(c,'op_list',q||'{"queue":"exception"}'::jsonb)->'rows')=3;
  assert public.finance_operations(c,'op_list',q||'{"queue":"ready"}'::jsonb)->'rows'='[]';
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
  perform public.finance_periods(c,'period_open','{"first":true,"month":"2026-01","module":"FA"}');
  assert jsonb_array_length(public.finance_operations(c,'op_list',q||'{"queue":"ready"}'::jsonb)->'rows')=3;
  assert public.finance_operations(c,'op_list',q||'{"queue":"exception"}'::jsonb)->'rows'='[]';
end $pages$;
reset role;
do $disabled$
declare c uuid:=current_setting('agronova.test_company')::uuid;
begin
  assert agronova_private.asset_exception(c,'{"day":"2026-01-01","expense":["01","00","700003"]}','{"2:700003":true}');
  assert not agronova_private.asset_exception(c,'{"day":"2026-01-01","expense":["01","00","700003"]}','{"1:700003":true}');
end $disabled$;
rollback to asset_pages;
reset role;
