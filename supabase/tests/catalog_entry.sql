-- Included in the isolated asset book transaction. Use the non-member fixture.
insert into agronova_private.inv_stores(company_id,code,name,site,unit,entity,state)
values(current_setting('agronova.test_company')::uuid,'W1','Main store','Main','BU01','01','active');
insert into agronova_private.catalog_access(user_id,company_id,store,display_name)
select '00000000-0000-0000-0000-000000000006',company_id,id,'Tester'
from agronova_private.inv_stores where code='W1';

do $$ begin
  begin
    insert into agronova_private.catalog_access(user_id,company_id,store,display_name)
    select '00000000-0000-0000-0000-000000000001',company_id,id,'Already admin'
    from agronova_private.inv_stores where code='W1';
    raise exception 'conflicting access';
  exception when insufficient_privilege then null; end;
  begin
    update public.employees set email='outsider@example.test' where user_id=auth.uid();
    raise exception 'pending invitation allowed';
  exception when insufficient_privilege then null; end;
  assert not has_function_privilege('anon','public.catalog_entry(text,jsonb)','execute');
  assert not has_table_privilege('authenticated','agronova_private.catalog_submissions','select');
end $$;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';
do $test$
declare c uuid:=current_setting('agronova.test_company')::uuid;
  x jsonb:='{"code":"ABC-1","name":"Tube","category":"Parts","uom":"pc","kind":"stock","tracking":"none","barcode":"2012300100300"}';
  y jsonb:='{"number":"PC-12","description":"Office PC","location":"Office","units":"1"}';
  action text; page jsonb; edited jsonb;
begin
  assert public.workspace_snapshot(c,true) is null;
  assert not exists(select from public.companies);
  assert not exists(select from public.employees);
  assert not exists(select from public.contracts);
  assert public.catalog_entry('context')='{"name":"Tester","warehouse":"Main store","active":true,"registers":true,"details":true}'::jsonb;
  foreach action in array array['list','edit','delete','inv_approve','inv_load','op_post','accept','inv_issue'] loop
    begin
      perform public.catalog_entry(action);
      raise exception 'unexpected permission %',action;
    exception when insufficient_privilege then null; end;
  end loop;
  begin perform public.asset_inbox(c,'list'); raise exception 'admin access';
    exception when insufficient_privilege then null; end;
  begin perform public.inventory_workspace(c,'inv_load'); raise exception 'stock access';
    exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin perform public.finance_operations(c,'op_list'); raise exception 'finance access';
    exception when raise_exception then assert sqlerrm='access_denied'; end;
  x:=x||jsonb_build_object('key',gen_random_uuid());
  y:=y||jsonb_build_object('key',gen_random_uuid());
  begin perform public.catalog_entry('item',x||'{"store":"99","state":"active"}'::jsonb);
    raise exception 'field injection'; exception when invalid_parameter_value then null; end;
  begin perform public.catalog_entry('asset',y||'{"cost":"100","queue":"ready"}'::jsonb);
    raise exception 'financial override'; exception when invalid_parameter_value then null; end;
  assert public.catalog_entry('item',x)=public.catalog_entry('item',x);
  assert public.catalog_entry('asset',y)=public.catalog_entry('asset',y);
  begin perform public.catalog_entry('asset',y||jsonb_build_object('key',gen_random_uuid()));
    raise exception 'duplicate asset'; exception when unique_violation then null; end;
  begin perform public.catalog_entry('item',x||jsonb_build_object('key',gen_random_uuid()));
    raise exception 'duplicate item'; exception when unique_violation then null; end;
  page:=public.catalog_entry('register','{"kind":"item","search":"Tube","status":"pending"}');
  assert jsonb_array_length(page->'rows')=1 and page->>'more'='false';
  edited:=x||jsonb_build_object('key',gen_random_uuid(),'id',page#>'{rows,0,id}','version',1,'color','Red','specification','XL');
  assert public.catalog_entry('item',edited)=public.catalog_entry('item',edited);
  begin perform public.catalog_entry('item',edited||jsonb_build_object('key',gen_random_uuid()));
    raise exception 'stale edit accepted'; exception when raise_exception then assert sqlerrm='stale'; end;
  perform public.catalog_entry('item',x||jsonb_build_object('key',gen_random_uuid(),'code','ABC-2','color','Blue','barcode','2911111111111'));
  page:=public.catalog_entry('register','{"kind":"item","limit":1}');
  assert page->>'more'='true' and page#>>'{rows,0,payload,color}'='Blue';
  page:=public.catalog_entry('register',jsonb_build_object('kind','item','limit',1,'before',page#>'{rows,0,id}'));
  assert page->>'more'='false' and page#>>'{rows,0,payload,color}'='Red' and page#>>'{rows,0,version}'='2';
  page:=public.catalog_entry('register','{"kind":"asset"}');
  edited:=y||jsonb_build_object('key',gen_random_uuid(),'id',page#>'{rows,0,id}','version',1,'serial','SN-001','serialOrigin','internal');
  perform public.catalog_entry('asset',edited);
  begin perform public.catalog_entry('asset',y||jsonb_build_object('key',gen_random_uuid(),'number','PC-20','serial','sn-001'));
    raise exception 'serial reused'; exception when unique_violation then assert sqlerrm='duplicate_serial'; end;
  begin perform public.catalog_entry('asset',y||jsonb_build_object('key',gen_random_uuid(),'number','PC-21','serial','SN-002','units','2'));
    raise exception 'multiple assets on one serial'; exception when invalid_parameter_value then null; end;
  begin perform public.catalog_entry('register','{"kind":"asset","actor":"someone else"}');
    raise exception 'actor scope'; exception when invalid_parameter_value then null; end;
end $test$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $$ declare c uuid:=current_setting('agronova.test_company')::uuid; rows_ jsonb; r jsonb;
begin
  assert public.catalog_entry('context') is null;
  rows_:=public.asset_inbox(c,'list');
  assert jsonb_array_length(rows_)=1;
  r:=jsonb_build_object('id',rows_#>'{0,id}','book','AgroNova Book');
  begin perform public.asset_inbox(c,'accept',r); raise exception 'stale review';
    exception when raise_exception then assert sqlerrm='stale'; end;
  r:=r||jsonb_build_object('version',rows_#>'{0,version}');
  perform public.asset_inbox(c,'accept',r);
  assert public.asset_inbox(c,'list')='[]'::jsonb;
  begin perform public.asset_inbox(c,'accept',r); raise exception 'double accept';
    exception when raise_exception then assert sqlerrm='stale'; end;
end $$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';
do $$ declare r jsonb;
begin
  r:=public.catalog_entry('register','{"kind":"asset","status":"active"}')#>'{rows,0}';
  assert r#>>'{payload,serial}'='SN-001';
  begin perform public.catalog_entry('asset',(r->'payload')||jsonb_build_object('key',gen_random_uuid(),'id',r->'id','version',2));
    raise exception 'changed accepted record'; exception when raise_exception then assert sqlerrm='stale'; end;
end $$;
reset role;
do $$ begin
  assert (select count(*)=1 from agronova_private.inv_catalog where state='pending' and code='ABC-1');
  assert (select count(*)=1 from agronova_private.finance_items where kind='asset' and state='new' and body->>'number'='PC-12');
  assert not exists(select from agronova_private.inv_docs);
end $$;

-- The isolated inventory manager retains a personal login, never a company role.
savepoint inv_scope;
do $$ begin
 assert not has_function_privilege('authenticated','agronova_private.inv_journal(uuid,text,jsonb)','execute');
end $$;
set local role authenticated;
select public.catalog_entry('asset',jsonb_build_object('key',gen_random_uuid(),'number','CAB1','description','Cabinet','location','A','units','1'));
reset role;
update agronova_private.catalog_access set inventory_manager=true where user_id=auth.uid();
set local role authenticated;
do $manager$
declare c uuid:=current_setting('agronova.test_company')::uuid; r jsonb; src jsonb; stock jsonb; w bigint; n bigint; token uuid:=gen_random_uuid();
begin
 assert public.workspace_snapshot(c,true) is null;
 assert not exists(select from public.employees);
 assert (public.catalog_entry('context')->>'manager')::boolean;
 begin perform public.finance_workspace(c,'load'); raise exception 'ledger exposed';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
 begin perform public.inventory_workspace(gen_random_uuid(),'inv_load'); raise exception 'wrong company';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
 r:=public.catalog_entry('register','{"kind":"asset","search":"CAB1"}')#>'{rows,0}';
 assert r->>'status'='active' and (r->>'editable')::boolean;
 src:=(r->'payload')||jsonb_build_object('key',token,'id',r->'id','version',r->'version','location','B');
 assert public.catalog_entry('asset',src)=public.catalog_entry('asset',src);
 begin perform public.catalog_entry('asset',src||jsonb_build_object('key',gen_random_uuid())); raise exception 'stale write allowed';
  exception when raise_exception then assert sqlerrm='stale'; end;
 src:=src-array['id','version'];
 perform public.catalog_entry('asset',src||jsonb_build_object('key',gen_random_uuid(),'number','CAB2'));
 assert public.catalog_entry('register','{"kind":"asset","search":"CAB2"}')#>>'{rows,0,status}'='active';
 r:=public.catalog_entry('register','{"kind":"item"}')#>'{rows,0}';
 assert r->>'status'='active' and (r->>'editable')::boolean;
 src:=(r->'payload')||jsonb_build_object('key',gen_random_uuid(),'id',r->'id','version',r->'version','name','Edited');
 perform public.catalog_entry('item',src);
 stock:=public.catalog_entry('inv_load');
 assert stock->>'admin'='true' and stock#>>'{items,1,name}'='Edited' and stock#>'{stockSetup,units}' is not null;
 w:=(stock#>>'{stores,0,id}')::bigint;
 perform public.catalog_entry('inv_bin',jsonb_build_object('key',gen_random_uuid(),'store',w,'code','B2'));
 r:=public.catalog_entry('inv_item',jsonb_build_object('key',gen_random_uuid(),'store',w,'code','XZ','name','Spanner',
    'category','Tools','uom','pc','kind','tool','tracking','none'));
 assert r->>'item' is not null;
 assert public.catalog_entry('register','{"kind":"item","search":"Spanner"}')#>>'{rows,0,status}'='active';
 n:=(public.catalog_entry('inv_store',jsonb_build_object('key',gen_random_uuid(),'code','W99','name','West','site','Office','unit','BU01'))->>'store')::bigint;
 assert n is not null and jsonb_array_length(public.catalog_entry('inv_load')->'stores')=2;
end $manager$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $$ declare c uuid:=current_setting('agronova.test_company')::uuid;
begin
 assert public.asset_inbox(c,'list')='[]'::jsonb;
 perform public.finance_periods(c,'period_open','{"module":"GL","month":"2026-01","first":true}');
 perform public.finance_periods(c,'period_open','{"module":"INV","month":"2026-01","first":true}');
end $$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';
do $movement$
declare s jsonb:=public.catalog_entry('inv_load'); v jsonb; r jsonb;
begin
 v:=jsonb_build_object('store',s#>'{stores,0,id}','item',
   (select value->'id' from jsonb_array_elements(s->'items') where value->>'code'='XZ'),'day','2026-01-05','qty',2);
 r:=public.catalog_entry('inv_new',v||jsonb_build_object('key',gen_random_uuid(),'kind','opening','ref','OPEN-1'));
 assert r->>'state'='posted';
 r:=public.catalog_entry('inv_new',v||jsonb_build_object('key',gen_random_uuid(),'kind','count','ref','CT-1'));
 assert r->>'state'='counting';
 r:=public.catalog_entry('inv_counted',jsonb_build_object('key',gen_random_uuid(),'id',r->'doc','version',1,'qty',2,'note','checked'));
 assert r->>'state'='posted';
 assert public.catalog_entry('inv_load')#>>'{docs,0,actorName}'='Tester';
 v:=jsonb_build_object('store',s#>'{stores,0,id}','item',s#>'{items,0,id}','day','2026-01-05');
 perform public.catalog_entry('inv_activate',v||jsonb_build_object('key',gen_random_uuid(),
   'catalog_version',s#>'{items,0,catalog_version}')||'{
   "account":["01","00","100009","000","0000","00","00"],
   "accrual":["01","00","210001","000","0000","00","00"],
   "variance":["01","00","700003","000","0000","00","00"],
   "expense":["01","00","700003","000","0000","00","00"]}'::jsonb);
 r:=public.catalog_entry('inv_new',v||jsonb_build_object('key',gen_random_uuid(),'kind','opening','ref','OPEN-2',
    'qty',4,'amount','4000','existingGL',true,'note','Existing balance'));
 assert r->>'state'='posted';
 r:=public.catalog_entry('inv_new',v||jsonb_build_object('key',gen_random_uuid(),'kind','issue','ref','OUT-1',
    'qty',1,'note','Office'));
 assert r->>'state'='posted' and r->>'journal' is not null;
 begin perform public.finance_workspace(current_setting('agronova.test_company')::uuid,'post',jsonb_build_object('id',r->'journal'));
   raise exception 'direct ledger post'; exception when raise_exception then assert sqlerrm='access_denied'; end;
end $movement$;
reset role;
set local role authenticated;
\ir catalog_details.sql
update agronova_private.catalog_access set inventory_manager=false where user_id=auth.uid();
set local role authenticated;
do $$ declare r jsonb;
begin
 r:=public.catalog_entry('register','{"kind":"asset","search":"CAB1"}')#>'{rows,0}';
 assert (r->>'editable')::boolean=false;
 assert public.catalog_entry('register','{"kind":"asset","search":"482.34"}')->>'count'='0';
 assert public.catalog_entry('register','{"kind":"asset","search":"WOOD-3"}')#>'{rows,0,purchases}'='[]';
 assert public.catalog_entry('choices','{"kind":"asset"}')::text not like '%Vendor91%';
 begin perform public.catalog_entry('asset',jsonb_build_object('key',gen_random_uuid(),'purchases','[]'::jsonb));
   raise exception 'cost permission';exception when insufficient_privilege then null;end;
 begin perform public.catalog_entry('document',jsonb_build_object('id',current_setting('agronova.test_id'),'category','invoice'));
   raise exception 'document permission';exception when insufficient_privilege then null;end;
 begin perform public.catalog_entry('asset',(r->'payload')||jsonb_build_object('key',gen_random_uuid(),'id',r->'id','version',r->'version'));
   raise exception 'revoked manager allowed to edit'; exception when raise_exception then assert sqlerrm='stale'; end;
 begin perform public.catalog_entry('inv_load'); raise exception 'retained warehouse role'; exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback to inv_scope;
