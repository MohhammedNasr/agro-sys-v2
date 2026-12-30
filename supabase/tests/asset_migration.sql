-- Included by asset_books.sql in its rollback-only test company.
savepoint conversion;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $conversion$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  pivot jsonb:='{"number":"PV-001","description":"Center pivot","location":"Field 1","category":"Irrigation",
    "units":"2","cost":"12000000","day":"2023-12-26","depreciationStart":"2024-01-15","residual":"0"}';
  opts jsonb:='{"book":"AgroNova Book","cutover":"2026-01-01","drafts":true}';
  data_ jsonb:=jsonb_build_object('body',opts,'rows',jsonb_build_array(pivot));
  preview jsonb; result_ jsonb; asset jsonb; h jsonb; j jsonb; event jsonb; current_ jsonb; src text;
begin
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
  perform pg_temp.expect_error('op_migration_preview',data_,'access_denied');
  perform pg_temp.expect_error('op_migrate',data_,'access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);

  perform pg_temp.expect_error('op_migration_preview',jsonb_set(data_,'{body,cutover}','"2026-01-15"'),'fa_cutover');
  perform pg_temp.expect_error('op_migration_preview',jsonb_set(data_,'{rows,0,depreciationStart}','"2023-12-01"'),'fa_start');
  perform pg_temp.expect_error('op_migration_preview',jsonb_set(data_,'{rows}',jsonb_build_array(
    pivot,pivot||'{"number":"pv-001"}'::jsonb)),'fa_duplicate');
  perform pg_temp.expect_error('op_migration_preview',jsonb_set(data_,'{rows,0,category}','"Missing"'),'fa_category');
  preview:=public.finance_operations(c,'op_migration_preview',data_);
  assert preview#>>'{review,0,asset,life}'='60';
  assert preview->>'drafts'='0' and preview->>'months'='24';
  foreach src in array array['GL','FA'] loop
    perform public.finance_periods(c,'period_open',jsonb_build_object('module',src,'month','2024-01','first',true));
    perform public.finance_periods(c,'period_open',jsonb_build_object('module',src,'month','2025-12'));
    perform public.finance_periods(c,'period_open',jsonb_build_object('module',src,'month','2026-01'));
  end loop;
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2024-02"}');
  perform pg_temp.expect_error('op_migrate',data_||jsonb_build_object('token',preview->'token'),'fa_review_changed');
  assert public.finance_workspace(c,'list')='[]'::jsonb;
  preview:=public.finance_operations(c,'op_migration_preview',data_);
  h:=preview#>'{review,0,schedule}';
  assert h#>>'{1,day}'='2024-02-29' and h#>>'{1,status}'='closed';
  assert h#>>'{12,ytd}'='200000' and h#>>'{12,accumulated}'='2600000';
  assert h#>>'{23,nbv}'='7200000' and h#>>'{23,ytd}'='2400000';
  assert preview->>'drafts'='2';
  result_:=public.finance_operations(c,'op_migrate',data_||jsonb_build_object('token',preview->'token'));
  assert result_->>'drafts'='2' and result_->>'count'='1';
  perform pg_temp.expect_error('op_migrate',data_||jsonb_build_object('token',preview->'token'),'fa_duplicate');
  select value into strict asset from jsonb_array_elements(public.finance_operations(c,'op_list'))
    where value->>'kind'='asset' and value#>>'{body,number}'='PV-001';
  assert asset->>'journal_id' is null and asset#>>'{body,day}'='2023-12-26' and asset#>>'{body,months}'='24';
  h:=public.finance_operations(c,'op_migration_history',asset);
  assert jsonb_array_length(h)=24 and h#>>'{0,status}'='draft' and h#>>'{23,status}'='draft';
  assert jsonb_array_length(public.finance_workspace(c,'list'))=2;
  for j in select value from jsonb_array_elements(public.finance_workspace(c,'list')) loop
    assert j->>'status'='draft' and j#>>'{document,kind}'='depreciation';
    assert j#>>'{document,day}' in ('2024-01-31','2025-12-31');
    assert j#>>'{document,lines,0,codes,2}'='700003' and j#>>'{document,lines,0,dr}'='200000';
    assert j#>>'{document,lines,1,codes,2}'='100010' and j#>>'{document,lines,1,cr}'='200000';
    perform public.finance_workspace(c,'post',j);
  end loop;
  assert public.finance_operations(c,'op_migration_history',asset)#>>'{0,status}'='final';
  event:=jsonb_build_object('id',asset->'id','version',asset->'version','body',
    jsonb_build_object('day','2026-01-31','action','depreciation'));
  perform pg_temp.expect_error('op_event',jsonb_set(event,'{body,day}','"2025-12-31"'),'op_sequence');
  perform public.finance_operations(c,'op_event',event);
  select value into strict current_ from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=asset->'id';
  assert current_#>>'{body,months}'='25' and current_#>>'{body,accumulated}'='5000000';
  assert public.finance_operations(c,'op_migration_history',asset)#>>'{23,accumulated}'='4800000';

  -- A fully depreciated asset stops at salvage. No journal when drafts are off.
  data_:=jsonb_build_object('body',opts||'{"drafts":false}'::jsonb,'rows',
    jsonb_build_array(pivot||'{"number":"OLD","cost":"10002","life":"3","residual":"1"}'::jsonb));
  preview:=public.finance_operations(c,'op_migration_preview',data_);
  assert preview->>'drafts'='0' and preview->>'months'='3';
  assert preview#>>'{review,0,schedule,2,nbv}'='1' and preview#>>'{review,0,schedule,0,amount}'='3334';
  perform public.finance_operations(c,'op_migrate',data_||jsonb_build_object('token',preview->'token'));
  assert jsonb_array_length(public.finance_workspace(c,'list'))=3;
end $conversion$;
rollback to conversion;

-- A later GL opening includes all earlier charges even when FA is still open.
savepoint covered;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $covered$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  d jsonb:='{"body":{"book":"AgroNova Book","cutover":"2026-01-01","drafts":true},
    "rows":[{"number":"PV-002","description":"Pump","category":"Irrigation","location":"Farm","cost":"1200000",
      "units":"2","day":"2025-11-01","depreciationStart":"2025-11-01"}]}';
  p jsonb; opening_ jsonb:='{"source":"GL","kind":"manual","day":"2025-12-31","ref":"LEGACY","party":"",
    "description":"Legacy depreciation","unit":"BU01","lines":[
      {"codes":["01","00","700003","000","0000","00","00"],"dr":"20000","cr":"0","note":""},
      {"codes":["01","00","100010","000","0000","00","00"],"dr":"0","cr":"20000","note":""}]}';
  j jsonb;
begin
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2025-12","first":true}');
  perform public.finance_periods(c,'period_open','{"module":"GL","month":"2025-12","first":true}');
  perform public.finance_workspace(c,'save',jsonb_build_object('document',opening_||'{"kind":"opening","ref":"OPEN","day":"2025-12-01"}'::jsonb));
  p:=public.finance_operations(c,'op_migration_preview',d);
  assert p#>>'{review,0,schedule,0,status}'='covered' and p->>'drafts'='1';
  perform public.finance_workspace(c,'save',jsonb_build_object('document',opening_));
  p:=public.finance_operations(c,'op_migration_preview',d);
  assert p#>>'{review,0,schedule,1,status}'='covered' and p->>'drafts'='0';
  j:=public.finance_workspace(c,'list')->0;
  perform public.finance_workspace(c,'post',j);
  assert public.finance_operations(c,'op_migration_preview',d)->>'drafts'='0';
end $covered$;
rollback to covered;

-- Loading a balance after approving the import must also block GL final posting.
savepoint late_balance;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $late$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  d jsonb:='{"body":{"book":"AgroNova Book","cutover":"2026-01-01","drafts":true},
    "rows":[{"number":"LATE","description":"Motor","category":"Irrigation","location":"Farm","cost":"1200000",
      "units":"2","day":"2025-12-01","depreciationStart":"2025-12-01"}]}';
  j jsonb;
begin
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2025-12","first":true}');
  perform public.finance_periods(c,'period_open','{"module":"GL","month":"2025-12","first":true}');
  perform public.finance_operations(c,'op_migrate',d||jsonb_build_object('token',
    public.finance_operations(c,'op_migration_preview',d)->>'token'));
  j:=public.finance_workspace(c,'list')->0;
  perform public.finance_workspace(c,'save','{"document":{"source":"GL","kind":"manual","day":"2025-12-31",
    "ref":"LATE-RESERVE","party":"","description":"Saved after review","unit":"BU01","lines":[
      {"codes":["01","00","700003","000","0000","00","00"],"dr":"20000","cr":"0","note":""},
      {"codes":["01","00","100010","000","0000","00","00"],"dr":"0","cr":"20000","note":""}]}}');
  begin
    perform public.finance_workspace(c,'post',j);
    raise exception 'Double posting was allowed';
  exception when raise_exception then
    assert sqlerrm='fa_history_conflict',sqlerrm;
  end;
end $late$;
rollback to late_balance;

-- A warehouse draft can be completed incrementally, then converted once.
savepoint warehouse_conversion;
insert into agronova_private.inv_stores(company_id,code,name,site,unit,entity,state)
values(current_setting('agronova.test_company')::uuid,'WH','Warehouse','Main','BU01','01','active');
with draft as (
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
    values(current_setting('agronova.test_company')::uuid,'asset','Warehouse draft','hold',
      '{"origin":"Warehouse","number":"WH-01","book":"AgroNova Book","unit":"BU01","description":"Chairs",
        "location":"Office","units":"3","category":"Unmapped","serial":"","life":"","residual":"","day":"","cost":""}',
      auth.uid(),auth.uid()) returning *
)
insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,direct,asset,reviewed_at)
select d.company_id,s.id,auth.uid(),gen_random_uuid(),'asset',d.body,true,d.id,now()
  from draft d join agronova_private.inv_stores s on d.company_id=s.company_id and s.code='WH';
set local role authenticated;
do $test$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  r jsonb:=public.finance_operations(c,'op_list')->0;
  params jsonb:=r||jsonb_build_object('body',r->'body'||'{"description":"Office chairs","queue":"hold"}'::jsonb);
  m jsonb:=jsonb_build_object('body','{"book":"AgroNova Book","cutover":"2026-01-01","drafts":false}'::jsonb,
    'rows',jsonb_build_array(r->'body'||'{"category":"Irrigation","cost":"12000000","residual":"0",
      "day":"2023-12-31","depreciationStart":"2024-01-01"}'::jsonb||
      jsonb_build_object('draftId',r->'id','draftVersion',r->'version')));
  token jsonb;
begin
  assert r#>>'{body,number}'='WH-01';
  perform pg_temp.expect_error('op_migration_preview',m,'fa_duplicate');
  perform pg_temp.expect_error('op_prepare',jsonb_set(params,'{body,units}','"1"'),'fa_warehouse_changed');
  perform public.finance_operations(c,'op_prepare',params);
  r:=public.finance_operations(c,'op_list')->0;
  assert r->>'state'='hold' and r#>>'{body,category}'='Unmapped' and r#>>'{body,residual}'='';
  perform public.finance_operations(c,'op_prepare',r||jsonb_build_object('body',
    r->'body'||'{"queue":"new","day":"2023-12-31","depreciationStart":"2024-01-01"}'::jsonb));
  perform pg_temp.expect_error('op_migration_preview',m,'fa_warehouse_changed');
  r:=public.finance_operations(c,'op_list')->0;
  m:=jsonb_set(m,'{rows,0,draftVersion}',r->'version');
  perform pg_temp.expect_error('op_migration_preview',jsonb_set(m,'{rows,0,units}','"2"'),'fa_warehouse_changed');
  token:=public.finance_operations(c,'op_migration_preview',m)->'token';
  perform public.finance_operations(c,'op_migrate',m||jsonb_build_object('token',token));
  assert public.finance_operations(c,'op_list')#>'{0,id}'=r->'id';
  assert jsonb_array_length(public.finance_operations(c,'op_migration_history',r))=24;
  assert public.finance_workspace(c,'list')='[]'::jsonb;
  perform pg_temp.expect_error('op_migration_preview',m,'fa_duplicate');
end $test$;
rollback to warehouse_conversion;

-- The warehouse label survives as the FA serial, including for quantity groups.
savepoint sequential_assets;
insert into agronova_private.inv_stores(company_id,code,name,site,unit,entity,state)
values(current_setting('agronova.test_company')::uuid,'WH','Warehouse','Main','BU01','01','active');
with draft as (
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
    values(current_setting('agronova.test_company')::uuid,'asset','Sequential draft','new',
      '{"origin":"Warehouse","number":"1","book":"AgroNova Book","unit":"BU01","description":"Chairs",
        "location":"Office","units":"3","category":"Irrigation","serial":"FA-CHAIR","life":"","residual":"","day":"","cost":""}',
      auth.uid(),auth.uid()) returning *
), source as (
  insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,direct,asset,reviewed_at)
    select d.company_id,s.id,auth.uid(),gen_random_uuid(),'asset','{"number":"FA-CHAIR","units":"3"}',true,d.id,now()
    from draft d join agronova_private.inv_stores s on d.company_id=s.company_id and s.code='WH' returning id
) select id from source;
update agronova_private.finance_items f set body=f.body||jsonb_build_object('sourceSubmission',q.id)
from agronova_private.catalog_submissions q where q.asset=f.id and f.code='Sequential draft' and q.company_id=f.company_id;
set local role authenticated;
do $numbered$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  r jsonb:=public.finance_operations(c,'op_list')->0;
  asset jsonb:=r->'body'||'{"cost":"120000","residual":"0","day":"2026-01-01"}'::jsonb;
  m jsonb:=jsonb_build_object('body','{"book":"AgroNova Book","cutover":"2026-01-01","drafts":false}'::jsonb,
    'rows',jsonb_build_array(asset||'{"day":"2023-12-31","depreciationStart":"2024-01-01"}'::jsonb||
      jsonb_build_object('draftId',r->'id','draftVersion',r->'version')));
  result jsonb;
begin
  perform pg_temp.expect_error('op_prepare',r||jsonb_build_object('body',asset||'{"serial":"other"}'::jsonb),'fa_warehouse_changed');
  perform pg_temp.expect_error('op_migration_preview',jsonb_set(m,'{rows,0,serial}','""'),'fa_warehouse_changed');
  perform pg_temp.expect_error('op_migration_preview',jsonb_set(m #- '{rows,0,draftId}','{rows,0,number}','"FA-CHAIR"'),'fa_serial_conflict');
  perform public.finance_operations(c,'op_migrate',m||jsonb_build_object('token',
    public.finance_operations(c,'op_migration_preview',m)->>'token'));
  result:=public.finance_operations(c,'op_list')->0;
  assert result->'id'=r->'id' and result#>>'{body,serial}'='FA-CHAIR' and result#>>'{body,number}'='1';
  asset:=asset-'number'-'serial';
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"serial":"fa-chair"}'::jsonb),'fa_serial_conflict');
  assert public.finance_operations(c,'op_add',jsonb_build_object('body',asset))->>'assetNumber'='2';
  perform public.finance_operations(c,'op_upload',jsonb_build_object('body','{"book":"AgroNova Book"}'::jsonb,
    'rows',jsonb_build_array(asset||'{"serial":"AX"}'::jsonb,asset||'{"serial":"BX"}'::jsonb)));
  result:=public.finance_operations(c,'op_list');
  assert result#>>'{0,body,number}'='4' and result#>>'{1,body,number}'='3';
  assert public.finance_workspace(c,'list')='[]'::jsonb;
end $numbered$;
rollback to sequential_assets;
