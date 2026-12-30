-- Included in the rollback-only book fixture (three FA assets, no store).
savepoint unified_assets;
reset role;
do $$ begin
  assert not has_function_privilege('authenticated','agronova_private.asset_register(jsonb)','execute');
  assert not has_function_privilege('anon','public.asset_inbox(uuid,text,jsonb)','execute');
  assert not has_table_privilege('authenticated','agronova_private.finance_items','select');
end $$;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $existing$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  scope_ jsonb:=jsonb_build_object('_company',c,'kind','asset','unified',true);
  page jsonb; r jsonb;
begin
  page:=public.catalog_entry('register',scope_||'{"limit":2}'::jsonb);
  assert page->>'count'='3' and page->>'quantity'='6' and page->>'more'='true';
  r:=page#>'{rows,1}';
  assert r->>'editable'='false' and r->>'financeOnly'='true' and r->>'linked'='true';
  assert (r->>'id')::bigint=-(r->>'financeId')::bigint and r->>'financeBookCode'='AgroNova Book';
  assert r->>'financeBook' is not null and r#>>'{payload,description}'='Pivot';
  page:=public.catalog_entry('register',scope_||jsonb_build_object('before',r->'id','paged',true));
  assert page->>'count' is null and page->>'quantity' is null and page->>'more'='false';
  assert jsonb_array_length(page->'rows')=1 and (page#>>'{rows,0,id}')::bigint<(r->>'id')::bigint;
  assert public.catalog_entry('register',scope_||'{"trash":true}'::jsonb)->>'count'='0';
  assert jsonb_array_length(public.finance_operations(c,'op_list','{"assetContext":0}'))=3;
  begin perform public.catalog_entry('register',scope_||jsonb_build_object('_company',gen_random_uuid()));
    raise exception 'cross-company register'; exception when insufficient_privilege then null; end;
end $existing$;
reset role;
insert into public.employees(id,company_id,user_id,name,email,role) values
  (gen_random_uuid(),current_setting('agronova.test_company')::uuid,'00000000-0000-0000-0000-000000000002',
    'Accounting','manager@example.test','manager'),
  (gen_random_uuid(),current_setting('agronova.test_company')::uuid,'00000000-0000-0000-0000-000000000003',
    'Staff','employee@example.test','employee');
insert into agronova_private.inv_stores(company_id,code,name,site,unit,entity,state)
  select current_setting('agronova.test_company')::uuid,s,s,'Site','BU01','01','active' from unnest(array['A','B']) s;
insert into agronova_private.catalog_access(user_id,company_id,store,display_name,inventory_manager)
  select '00000000-0000-0000-0000-000000000006',company_id,id,'Warehouse',true
  from agronova_private.inv_stores where code='A';
select set_config('agronova.store_b',(select id::text from agronova_private.inv_stores where code='B'),true);
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';
do $single$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  wh uuid:=auth.uid();
  fin uuid:='00000000-0000-0000-0000-000000000002';
  adm uuid:='00000000-0000-0000-0000-000000000001';
  scope_ jsonb:=jsonb_build_object('_company',c,'kind','asset','unified',true);
  item jsonb:='{"number":"WH-99","sharedBarcode":"BARCODE-99","description":"Group","category":"Irrigation",
    "assetTracking":"quantity","location":"Site B","units":"3","notes":"restricted","serviceDate":"2026-01-02",
    "purchases":[{"quantity":"3","price":"200.15","currency":"EGP","invoice":"INV-99","supplier":"Supplier",
    "purchaseDate":"2025-12-25","orderRef":"private ref"}]}';
  page jsonb; r jsonb; data_ jsonb; result jsonb; context_ jsonb; asset jsonb; current_ jsonb; k text;
begin
  perform public.catalog_entry('asset',item||jsonb_build_object('key',gen_random_uuid(),'store',current_setting('agronova.store_b')));
  r:=public.catalog_entry('register','{"kind":"asset"}')#>'{rows,0}';
  assert r->>'linked'='false' and not r?'financeId' and r#>>'{purchases,0,price}'='200.15';
  page:=public.catalog_entry('register','{"kind":"asset","limit":2}');
  assert page->>'count'='4' and page->>'quantity'='9' and page->>'more'='true';
  current_:=page#>'{rows,1}';
  assert current_->>'readOnly'='true' and current_->>'editable'='false' and (current_->>'id')::int<0;
  assert current_-array['id','readOnly','editable','status','payload','quantity','purchases','files']='{}';
  assert current_->'purchases'='[]'::jsonb and current_->'files'='[]'::jsonb;
  assert (current_->'payload')-array['description','number','serial','units','location','manufacturer','model']='{}';
  assert current_#>>'{payload,description}'='Pivot' and current_#>>'{payload,number}'='A1';
  page:=public.catalog_entry('register',jsonb_build_object('kind','asset','before',current_->'id','paged',true));
  assert jsonb_array_length(page->'rows')=2 and page->>'more'='false' and page->>'count' is null;
  assert public.catalog_entry('register','{"kind":"asset","search":"Pivot","filters":{"location":"Field"}}')->>'count'='3';
  assert public.catalog_entry('register','{"kind":"asset","search":"AgroNova Book"}')->>'count'='0';
  assert public.catalog_entry('register','{"kind":"asset","search":"5000"}')->>'count'='0';
  assert public.catalog_entry('register','{"kind":"asset","filters":{"category":"Irrigation"}}')->>'count'='1';
  assert public.catalog_entry('register','{"kind":"asset","trash":true}')->>'count'='0';
  begin perform public.catalog_entry('history',jsonb_build_object('id',current_->'id')); raise exception 'history exposed';
    exception when insufficient_privilege then null; end;
  begin perform public.catalog_entry('delete',jsonb_build_object('id',current_->'id','version',1,'kind','asset'));
    raise exception 'projection deleted'; exception when raise_exception then assert sqlerrm='stale'; end;
  data_:=jsonb_build_object('id',r->'id','version',r->'version','body',
    '{"book":"AgroNova Book","queue":"ready","number":"FORGED","description":"forged","units":"999","serial":"forged"}'::jsonb);
  perform public.catalog_entry('attach',data_||'{"category":"invoice","data":"JVBERi0xLjQK"}'::jsonb);

  foreach k in array array[wh::text,'00000000-0000-0000-0000-000000000003'] loop
    perform set_config('request.jwt.claim.sub',k,true);
    begin perform public.catalog_entry('register',scope_); raise exception 'unauthorized accounting register';
      exception when insufficient_privilege then null; end;
    begin perform public.asset_inbox(c,'complete',data_); raise exception 'unauthorized accounting write';
      exception when insufficient_privilege then null; end;
    perform pg_temp.expect_error('op_list','{"assetContext":0}','access_denied');
  end loop;

  perform set_config('request.jwt.claim.sub',adm::text,true);
  page:=public.catalog_entry('register',scope_||'{"limit":2}'::jsonb);
  assert page->>'count'='4' and page->>'quantity'='9';
  assert page#>>'{rows,0,id}'=r->>'id' and page#>>'{rows,1,financeOnly}'='true';
  assert page#>>'{rows,0,store}'=current_setting('agronova.store_b') and page#>>'{rows,0,files,0}'='invoice';
  perform pg_temp.expect_error('op_add',
    '{"body":{"book":"AgroNova Book","number":"wh-99","queue":"new"}}','fa_serial_conflict');
  perform pg_temp.expect_error('op_upload',
    '{"body":{"book":"AgroNova Book"},"rows":[{"serial":"barcode-99","queue":"new"}]}','fa_serial_conflict');
  perform pg_temp.expect_error('op_migration_preview',
    '{"body":{"book":"AgroNova Book","cutover":"2026-01-01","drafts":false},
      "rows":[{"serial":"barcode-99","number":"B"}]}','fa_serial_conflict');
  begin perform public.asset_inbox(c,'complete',data_); raise exception 'outdated version';
    exception when raise_exception then assert sqlerrm='stale',sqlerrm; end;
  data_:=data_||jsonb_build_object('version',page#>'{rows,0,version}');
  begin perform public.asset_inbox(gen_random_uuid(),'complete',data_); raise exception 'cross-company write';
    exception when insufficient_privilege then null; end;
  begin perform public.asset_inbox(c,'complete',jsonb_set(data_,'{body,cost}','"20"')); raise exception 'unchecked cost';
    exception when raise_exception then assert sqlerrm='op_asset',sqlerrm; end;
  assert public.catalog_entry('register',scope_)#>>'{rows,0,linked}'='false';
  assert public.finance_workspace(c,'list')='[]'::jsonb;

  perform set_config('request.jwt.claim.sub',fin::text,true);
  page:=public.catalog_entry('register',scope_||'{"search":"WH-99"}'::jsonb);
  assert page->>'count'='1' and page#>>'{rows,0,editable}'='false' and page#>'{rows,0,files}'='[]'::jsonb;
  assert page#>>'{rows,0,purchases,0,price}'='200.15' and page::text not like '%restricted%' and page::text not like '%private ref%';
  assert public.catalog_entry('register',scope_||'{"search":"restricted"}'::jsonb)->>'count'='0';
  begin perform public.catalog_entry('register',scope_||'{"trash":true}'::jsonb); raise exception 'manager trash';
    exception when insufficient_privilege then null; end;
  begin perform public.catalog_entry('asset',item||jsonb_build_object('_company',c,'_store',current_setting('agronova.store_b')));
    raise exception 'manager physical edit'; exception when insufficient_privilege then null; end;
  begin perform public.asset_inbox(c,'link',data_); raise exception 'manager review';
    exception when insufficient_privilege then null; end;
  result:=public.asset_inbox(c,'complete',data_);
  assert result->>'assetNumber'='1';
  begin perform public.asset_inbox(c,'complete',data_); raise exception 'duplicate';
    exception when raise_exception then assert sqlerrm='stale',sqlerrm; end;
  context_:=jsonb_build_object('assetContext',result->'id');
  page:=public.finance_operations(c,'op_list',context_);
  assert jsonb_array_length(page)=4;
  select value into strict asset from jsonb_array_elements(page) where value->>'kind'='asset';
  assert asset->'id'=result->'id' and asset->'version'=result->'version' and asset->>'state'='ready';
  assert asset#>>'{body,origin}'='Warehouse' and asset#>>'{body,cost}'='60045' and asset#>>'{body,day}'='2026-01-02';
  assert asset#>>'{body,serial}'='BARCODE-99' and asset#>>'{body,units}'='3' and asset#>>'{body,description}'='Group';
  assert asset#>>'{body,invoice}'='INV-99' and asset#>>'{body,supplier}'='Supplier' and asset#>>'{body,number}'='1';
  assert asset->'catalogId'=r->'id' and asset->>'catalogNumber'='WH-99' and asset#>'{body,sourceSubmission}'=r->'id';
  assert asset->>'journal_id' is null;
  perform pg_temp.expect_error('op_post',result||'{"body":{}}','access_denied');
  page:=public.catalog_entry('register',scope_);
  assert page->>'count'='4' and page->>'quantity'='9' and page#>'{rows,0,financeId}'=asset->'id';
  assert page#>>'{rows,0,payload,number}'='WH-99' and page#>>'{rows,0,financeState}'='ready';

  perform set_config('request.jwt.claim.sub',wh::text,true);
  page:=public.catalog_entry('register','{"kind":"asset"}');
  assert page->>'count'='4' and page#>>'{rows,0,linked}'='true' and not (page#>'{rows,0}')?'financeId';
  r:=page#>'{rows,0}';
  data_:=jsonb_build_object('id',r->'id','version',r->'version','key',gen_random_uuid());
  begin perform public.catalog_entry('delete',data_-'key'||'{"kind":"asset"}'); raise exception 'linked deletion';
    exception when raise_exception then assert sqlerrm='catalog_accounting_link'; end;
  begin perform public.catalog_entry('asset',item||data_||'{"units":"4"}'); raise exception 'linked qty edit';
    exception when raise_exception then assert sqlerrm='op_locked'; end;
  begin perform public.catalog_entry('asset',item||jsonb_build_object('key',gen_random_uuid(),'sharedBarcode','ALT'));
    raise exception 'reused physical label'; exception when unique_violation then null; end;
  perform public.catalog_entry('asset',jsonb_set(item,'{purchases,0,price}','"250"')||data_||'{"location":"Site C"}');
  perform set_config('request.jwt.claim.sub',adm::text,true);
  current_:=public.finance_operations(c,'op_list',context_)->0;
  assert current_->'id'=asset->'id' and current_->'version'<>asset->'version';
  assert current_->'body'=jsonb_set(asset->'body','{location}','"Site C"');
  perform pg_temp.expect_error('op_prepare',asset,'stale');
  perform public.finance_operations(c,'op_prepare',jsonb_set(current_,'{body,description}','"FORGED"'));
  assert public.finance_operations(c,'op_list',context_)#>>'{0,body,description}'='Group';
  assert public.catalog_entry('register',scope_)#>>'{rows,0,purchases,0,price}'='250';
  assert public.finance_workspace(c,'list')='[]'::jsonb;
end $single$;
-- A historical purchase keeps its own group barcode, original quantity,
-- purchase currency and source ID. Store edits cannot rewrite the posting.
do $conversion$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  scope_ jsonb:=jsonb_build_object('_company',c,'kind','asset','unified',true,'search','HISTORY-99');
  input_ jsonb:='{"number":"HISTORY-99","description":"Historical asset","location":"Office","units":"2",
    "category":"Irrigation","sharedBarcode":"OLD-LABEL","assetTracking":"quantity",
    "purchases":[{"quantity":"2","currency":"USD","price":"150","supplier":"Import","invoice":"FX","purchaseDate":"2024-12-20"}]}';
  q jsonb; req jsonb; result jsonb; draft jsonb; ctx jsonb; conversion jsonb; p jsonb; posted jsonb;
begin
  perform public.catalog_entry('asset',input_||jsonb_build_object('key',gen_random_uuid(),'_company',c,
    '_store',current_setting('agronova.store_b')));
  q:=public.catalog_entry('register',scope_)#>'{rows,0}';
  req:=jsonb_build_object('id',q->'id','version',q->'version','body',
    '{"book":"AgroNova Book","day":"2024-12-24","depreciationStart":"2025-01-01"}'::jsonb);
  result:=public.asset_inbox(c,'complete',req);
  ctx:=jsonb_build_object('assetContext',result->'id');
  draft:=public.finance_operations(c,'op_list',ctx)->0;
  assert draft->>'state'='new' and draft#>>'{body,cost}'='' and draft#>>'{body,serial}'='OLD-LABEL';
  conversion:=jsonb_build_object('body','{"book":"AgroNova Book","cutover":"2026-01-01","drafts":false}'::jsonb,
    'rows',jsonb_build_array(draft->'body'||jsonb_build_object('cost','100000','draftId',draft->'id',
      'draftVersion',draft->'version')));
  p:=public.finance_operations(c,'op_migration_preview',conversion);
  perform public.finance_operations(c,'op_migrate',conversion||jsonb_build_object('token',p->'token'));
  posted:=public.finance_operations(c,'op_list',ctx)->0;
  assert posted->>'state'='posted' and posted->'id'=draft->'id';
  assert posted#>>'{body,serial}'='OLD-LABEL' and posted#>>'{body,months}'='12';
  q:=public.catalog_entry('register',scope_)#>'{rows,0}';
  assert q->'financeId'=posted->'id' and q->>'financeState'='posted' and q#>>'{purchases,0,currency}'='USD';
  perform public.catalog_entry('asset',input_||jsonb_build_object('key',gen_random_uuid(),'_company',c,
    '_store',q->'store','id',q->'id','version',q->'version','location','Warehouse B'));
  assert public.finance_operations(c,'op_list',ctx)#>'{0,body}'=posted->'body';
  assert public.catalog_entry('register',scope_)#>>'{rows,0,payload,location}'='Warehouse B';
  assert public.finance_workspace(c,'list')='[]'::jsonb;
end $conversion$;

-- Simulate old rows created before cross-register identifier checks existed.
-- An ambiguous match is neither a safe new extension nor a safe automatic link.
reset role;
update agronova_private.finance_items set body=body||'{"serial":"OLD-SERIAL"}'::jsonb
  where kind='asset' and body->>'number'='A2' and company_id=current_setting('agronova.test_company')::uuid;
insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,direct)
  select company_id,id,auth.uid(),gen_random_uuid(),'asset',jsonb_build_object(
    'description','Old row','number','PRE-'||label,'location','Warehouse','units','2',
    'assetTracking','quantity','sharedBarcode',label),true
  from agronova_private.inv_stores cross join unnest(array['a1','old-serial']) label
  where code='B' and company_id=current_setting('agronova.test_company')::uuid;
set local role authenticated;
do $collision$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  scope_ jsonb:=jsonb_build_object('_company',c,'kind','asset','unified',true,'search','PRE-');
  r jsonb;
begin
  assert public.catalog_entry('register',scope_)->>'count'='2';
  for r in select value from jsonb_array_elements(public.catalog_entry('register',scope_)->'rows') loop
    begin
      perform public.asset_inbox(c,'complete',jsonb_build_object('id',r->'id','version',r->'version',
        'body','{"book":"AgroNova Book"}'::jsonb));
      raise exception 'Created a duplicate accounting record';
    exception when raise_exception then assert sqlerrm='fa_serial_conflict',sqlerrm; end;
  end loop;
  assert not exists(select from jsonb_array_elements(public.catalog_entry('register',scope_)->'rows') t
    where t->>'linked'='true');
end $collision$;
rollback to unified_assets;
reset role;
