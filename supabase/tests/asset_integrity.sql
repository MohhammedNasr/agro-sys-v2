-- Run on the disposable database after bootstrap. Exercise the public RPCs.
begin;
\ir asset_purchase_fixture.sql
select set_config('agronova.test_company',(select id::text from public.companies where code='MAIN'),true);
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

create function pg_temp.asset_chart(c uuid, chart jsonb) returns void language plpgsql as $$
declare
  d jsonb:=public.finance_draft(c,'draft_load');
  rev int:=(d->>'revision')::int;
  payload jsonb:=jsonb_build_object('base',d->'version','draft',jsonb_build_object('sheets',chart));
begin
  perform public.finance_draft(c,'draft_save',payload||jsonb_build_object('revision',rev));
  perform public.finance_draft(c,'draft_approve',payload||jsonb_build_object('revision',rev+1,'setup',chart));
  perform public.finance_draft(c,'draft_activate',(payload-'draft')||jsonb_build_object('revision',rev+2));
end $$;

create function pg_temp.asset_reject(c uuid, action text, payload jsonb, expected text)
returns void language plpgsql as $$
begin
  begin
    perform public.finance_operations(c,action,payload);
  exception when raise_exception then
    if sqlerrm<>expected then raise; end if;
    return;
  end;
  raise exception 'Unexpected success for % (expected %)',action,expected;
end $$;

-- Reconcile the entire fixture after each stage, excluding draft acquisitions
-- and retired assets. The fixture has a single cost and reserve combination.
create function pg_temp.assert_asset_controls(c uuid) returns void language plpgsql as $$
declare asset_cost numeric; reserve numeric; gl_cost numeric; gl_reserve numeric;
begin
  select coalesce(sum((r#>>'{body,cost}')::numeric),0),
         coalesce(sum((r#>>'{body,accumulated}')::numeric),0)
    into asset_cost,reserve
    from jsonb_array_elements(public.finance_operations(c,'op_list')) r
    where r->>'kind'='asset' and r->>'state'='posted' and r->>'journal_status'='final';
  select coalesce(sum((l->>'dr')::numeric-(l->>'cr')::numeric)
           filter (where l#>>'{codes,2}'='100001'),0),
         coalesce(sum((l->>'cr')::numeric-(l->>'dr')::numeric)
           filter (where l#>>'{codes,2}'='100003'),0)
    into gl_cost,gl_reserve
    from jsonb_array_elements(public.finance_workspace(c,'list')) j,
         lateral jsonb_array_elements(j#>'{document,lines}') l
    where j->>'status'='final';
  assert asset_cost=gl_cost,format('Asset cost %s differs from GL %s',asset_cost,gl_cost);
  assert reserve=gl_reserve,format('Reserve %s differs from GL %s',reserve,gl_reserve);
end $$;

do $asset$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  chart jsonb:='{
    "ledger":{"name":"Test GL","currency":"EGP","start":1,"scale":2},
    "widths":[2,2,6,3,4,2,2],"units":{"BU1":["Main","01"]},"hierarchy":{},
    "values":{"0":{"01":["Demo","LE1","Egypt","Street","Cairo","","001",""]},"1":{"01":["Sales",""]},
      "2":{"100001":["Cost","Asset"],"100002":["Clearing","Asset"],"100003":["Reserve","Asset"],
           "100004":["Category clearing","Asset"],"210101":["Accrual","Liability"],"500000":["Expense","Expense"]},
      "3":{"010":["Operations",""]},"4":{"0000":["None",""]},"5":{"00":["None",""]},"6":{"00":["None",""]}}}';
  bk jsonb:='{"code":"CORP","description":"Corporate","unit":"BU1","startDate":"2028-01-01","life":"3",
    "costAccount":["01","01","100001","010","0000","00","00"],"clearing":["01","01","100002","010","0000","00","00"],
    "reserve":["01","01","100003","010","0000","00","00"],"expense":["01","01","500000","010","0000","00","00"]}';
  requisition jsonb:='{"body":{"unit":"BU1","code":"PR1","description":"Pump","type":"asset","book":"CORP","units":"3","price":"101"}}';
  purchase jsonb:='{"body":{"code":"PO1","supplier":"Factory","offset":["01","01","210101","010","0000","00","00"]}}';
  receive jsonb:='{"body":{"code":"RC1","day":"2028-01-31","units":"2","invoice":"INV1"}}';
  change_ jsonb:='{"action":"adjust","day":"2028-02-01","cost":"204"}';
  move_ jsonb:='{"action":"move","day":"2028-02-01","location":"Farm B"}';
  retire jsonb:='{"action":"disposal","day":"2028-02-01"}';
  pr jsonb; po jsonb; rc jsonb; addition jsonb; asset jsonb; journal jsonb;
  b jsonb; segment text; details jsonb; mutation jsonb; event_day text;
begin
  for segment,details in select * from jsonb_each(chart->'values') loop
    chart:=jsonb_set(chart,array['hierarchy',segment],(
      select jsonb_object_agg(k,jsonb_build_object('type','Detail','parent','',
        'name',v->>0,'account',case when segment='2' then v->>1 else '' end))
      from jsonb_each(details) d(k,v)
    ));
  end loop;
  perform pg_temp.asset_chart(c,chart);
  perform public.finance_periods(c,'period_open','{"module":"GL","month":"2028-01","first":true}');
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2028-01","first":true}');
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2028-02"}');
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2028-03"}');
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2028-06"}');
  perform public.finance_operations(c,'op_book_activate',jsonb_build_object('body',bk||jsonb_build_object('ledger',chart->'ledger')));
  perform public.finance_operations(c,'op_category',jsonb_build_object('body',
    jsonb_set(bk,'{clearing,2}','"100004"')||'{"code":"Pump","book":"CORP"}'::jsonb));

  -- A partial asset receipt posts to the book clearing account. Preparation
  -- cannot substitute the category clearing account or change source amounts.
  begin
    perform public.procurement_requisition(c,jsonb_set(requisition,'{body,supplier}',to_jsonb(repeat('X',161))));
    raise exception 'Supplier validation failed';
  exception when raise_exception then
    if sqlerrm <> 'invalid_pr_supplier' then raise; end if;
  end;
  perform pg_temp.asset_reject(c,'op_pr',requisition,'op_asset_item');
  requisition:=pg_temp.purchase_item(c,requisition);
  perform pg_temp.asset_reject(c,'op_pr',jsonb_set(requisition,'{body,sku}','"OTHER"'),'op_asset_item');
  assert public.finance_operations(c,'op_asset_items','{"book":"CORP","search":"pUmP"}')#>>'{items,0,code}'='PUMP-1';
  pr:=public.procurement_requisition(c,jsonb_set(requisition,'{body,supplier}','"  مورد مقترح  "'));
  select value into strict b from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=pr->'id';
  assert b#>>'{body,supplier}'='مورد مقترح' and b#>>'{body,description}'='Pump';
  po:=public.finance_operations(c,'op_order',pr||purchase);
  rc:=public.finance_operations(c,'op_receive',po||receive)||'{"body":{}}'::jsonb;
  select value into strict po from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=po->'id';
  assert po->>'state'='open' and po#>>'{body,receivedUnits}'='2';
  assert po#>>'{body,supplier}'='Factory';
  assert po#>'{body,assetItem}'=requisition#>'{body,assetItem}' and po#>>'{body,sku}'='PUMP-1';
  perform pg_temp.asset_reject(c,'op_receive',po||receive,'op_quantity');
  perform pg_temp.asset_reject(c,'op_transfer',rc,'op_receipt');
  perform public.finance_operations(c,'op_final',rc);
  journal:=public.finance_workspace(c,'list')->0;
  assert journal->>'status'='final' and journal#>'{document,operation_id}'=rc->'id';
  perform pg_temp.asset_reject(c,'op_list',jsonb_build_object('assetJournal',journal->'id'),'stale');
  assert journal#>'{document,lines,0,codes}'=bk->'clearing' and journal#>>'{document,lines,0,dr}'='202';
  assert journal#>'{document,lines,1,codes}'=purchase#>'{body,offset}' and journal#>>'{document,lines,1,cr}'='202';
  addition:=public.finance_operations(c,'op_transfer',rc);
  assert addition->>'assetNumber'='1';
  assert public.finance_operations(c,'op_list')#>>'{0,body,sku}'='PUMP-1';
  perform pg_temp.asset_reject(c,'op_transfer',rc,'stale');
  b:=(public.finance_operations(c,'op_list')#>'{0,body}')||
    '{"number":"PUMP1","category":"Pump","location":"Farm A","residual":"2","invoice":"changed"}'::jsonb;
  for mutation in select value from jsonb_array_elements('[{"cost":"201"},{"units":"1"}]') loop
    perform pg_temp.asset_reject(c,'op_prepare',addition||jsonb_build_object('body',b||mutation),'op_locked');
  end loop;
  perform pg_temp.asset_reject(c,'op_prepare',addition||jsonb_build_object('body',b||'{"residual":"200"}'::jsonb),'op_asset');
  addition:=public.finance_operations(c,'op_prepare',addition||jsonb_build_object('body',b))||'{"body":{}}'::jsonb;
  assert public.finance_operations(c,'op_list')#>>'{0,body,number}'='1';
  assert public.finance_operations(c,'op_list')#>>'{0,body,sku}'='PUMP-1';
  assert public.finance_operations(c,'op_list')#>>'{0,body,invoice}'='INV1';

  -- Recheck depreciation accounts at draft creation and on both final posting paths.
  perform pg_temp.asset_chart(c,chart||'{"disabled":{"2:100003":true}}'::jsonb);
  perform pg_temp.asset_reject(c,'op_post',addition,'disabled_segment');
  perform pg_temp.asset_chart(c,chart);
  asset:=public.finance_operations(c,'op_post',addition)||'{"body":{}}'::jsonb;
  journal:=public.finance_workspace(c,'list')->0;
  assert journal->>'status'='draft' and journal#>'{document,operation_id}'=asset->'id';
  assert public.finance_operations(c,'op_list',jsonb_build_object('assetJournal',journal->'id'))=
    jsonb_build_object('id',journal->'id','status','draft','version',journal->'version','document',journal->'document');
  perform pg_temp.assert_asset_controls(c);
  assert journal#>'{document,lines,0,codes}'=bk->'costAccount' and journal#>>'{document,lines,0,dr}'='202';
  assert journal#>'{document,lines,1,codes}'=bk->'clearing' and journal#>>'{document,lines,1,cr}'='202';
  perform pg_temp.asset_reject(c,'op_event',asset||jsonb_build_object('body',change_),'op_locked');
  perform pg_temp.asset_chart(c,chart||'{"disabled":{"2:100003":true}}'::jsonb);
  perform pg_temp.asset_reject(c,'op_final',asset,'disabled_segment');
  perform pg_temp.asset_chart(c,chart||'{"disabled":{"2:500000":true}}'::jsonb);
  begin
    perform public.finance_workspace(c,'post',journal);
    raise exception 'GL finalized an asset with a disabled expense account';
  exception when raise_exception then assert sqlerrm='disabled_segment',sqlerrm; end;
  perform pg_temp.asset_chart(c,chart);
  perform public.finance_operations(c,'op_final',asset);

  -- The first due date is January 31. A later event cannot strand January.
  perform pg_temp.assert_asset_controls(c);
  move_:=move_||jsonb_build_object('expense',bk->'expense');
  retire:=retire||jsonb_build_object('loss',bk->'expense');
  for mutation in values (move_),(change_),(retire) loop
    perform pg_temp.asset_reject(c,'op_event',asset||jsonb_build_object('body',mutation),'op_sequence');
  end loop;
  perform public.finance_operations(c,'op_event',asset||jsonb_build_object('body',jsonb_set(move_,'{day}','"2028-01-31"')));
  foreach event_day in array array['2028-01-31','2028-02-29','2028-03-31'] loop
    select value into strict asset from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=asset->'id';
    if event_day='2028-02-29' then
      -- Accumulated 67 plus residual 2 leaves one unit for two months at cost 70.
      assert asset#>>'{body,accumulated}'='67';
      perform pg_temp.asset_reject(c,'op_event',asset||jsonb_build_object('body',jsonb_set(change_,'{cost}','"70"')),'op_asset');
      perform public.finance_operations(c,'op_event',asset||jsonb_build_object('body',change_));
      select value into strict asset from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=asset->'id';
    end if;
    perform public.finance_operations(c,'op_event',asset||jsonb_build_object('body',jsonb_build_object('action','depreciation','day',event_day)));
    journal:=public.finance_workspace(c,'list')->0;
    assert journal->>'status'='final' and journal#>>'{document,kind}'='depreciation';
    assert public.finance_operations(c,'op_list',jsonb_build_object('assetJournal',journal->'id'))=
      jsonb_build_object('id',journal->'id','status','final','version',journal->'version','document',journal->'document');
    perform pg_temp.assert_asset_controls(c);
    assert journal#>'{document,lines,0,codes}'=bk->'expense' and journal#>'{document,lines,1,codes}'=bk->'reserve';
  end loop;
  select value into strict asset from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=asset->'id';
  assert asset#>>'{body,months}'='3' and asset#>>'{body,accumulated}'='202' and asset#>>'{body,cost}'='204';
  perform public.finance_operations(c,'op_event',asset||jsonb_build_object('body',jsonb_set(retire,'{day}','"2028-06-01"')));
  assert public.finance_workspace(c,'list')#>>'{0,document,lines,2,dr}'='2';
  perform pg_temp.assert_asset_controls(c);

  -- Receive the balance. This asset can retire in its first month.
  rc:=public.finance_operations(c,'op_receive',po||'{"body":{"code":"RC2","day":"2028-01-31","units":"1"}}'::jsonb)||'{"body":{}}'::jsonb;
  perform public.finance_operations(c,'op_final',rc);
  addition:=public.finance_operations(c,'op_transfer',rc);
  assert addition->>'assetNumber'='2';
  b:=(public.finance_operations(c,'op_list')#>'{0,body}')||'{"number":"PUMP2","category":"Pump","location":"Farm A"}'::jsonb;
  addition:=public.finance_operations(c,'op_prepare',addition||jsonb_build_object('body',b))||'{"body":{}}'::jsonb;
  asset:=public.finance_operations(c,'op_post',addition)||'{"body":{}}'::jsonb;
  perform public.finance_operations(c,'op_final',asset);
  perform set_config('agronova.retirement',(asset||jsonb_build_object('body',jsonb_set(retire,'{day}','"2028-01-31"')))::text,true);
end $asset$;

-- The current RPC finalizes financial events immediately. Simulate a pending
-- financial event as the fixture owner and verify the public RPC cannot skip it.
savepoint pending_event;
reset role;
do $pending$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  parent bigint:=(current_setting('agronova.retirement')::jsonb->>'id')::bigint;
  event_id bigint; journal_id_ bigint;
begin
  insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
    select c,'event','pending','accounting',body||'{"action":"adjust"}'::jsonb,id,auth.uid(),auth.uid()
      from agronova_private.finance_items where id=parent returning id into event_id;
  insert into agronova_private.finance_journals(company_id,document,status,created_by,updated_by)
    select c,document||jsonb_build_object('ref','pending','operation_id',event_id),'draft',auth.uid(),auth.uid()
      from agronova_private.finance_journals where id=(current_setting('agronova.retirement')::jsonb->>'journal_id')::bigint
      returning id into journal_id_;
  update agronova_private.finance_items set state='posted',journal_id=journal_id_ where id=event_id;
end $pending$;
set local role authenticated;
select pg_temp.asset_reject(current_setting('agronova.test_company')::uuid,'op_event',
  current_setting('agronova.retirement')::jsonb,'op_locked');
rollback to pending_event;
select public.finance_operations(current_setting('agronova.test_company')::uuid,'op_event',
  current_setting('agronova.retirement')::jsonb);
select pg_temp.assert_asset_controls(current_setting('agronova.test_company')::uuid);

-- A category edit changes defaults for later additions, even after the old
-- defaults have been used for purchases and depreciation.
do $edit$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  original jsonb:=public.finance_operations(c,'op_list');
  journals jsonb:=public.finance_workspace(c,'list');
  category jsonb; updated jsonb; request jsonb; saved jsonb; addition jsonb;
begin
  select value into strict category from jsonb_array_elements(original) where value->>'kind'='category';
  request:=jsonb_build_object('id',category->'id','version',category->'version','body',
    jsonb_set(category->'body','{costAccount,2}','"100002"')||
    '{"description":"مضخات الري","life":"48","code":"Pump","unknown":"ignore"}'::jsonb);
  perform pg_temp.asset_reject(c,'op_category',request-'id','stale');
  perform pg_temp.asset_reject(c,'op_category',request-'version','stale');
  perform pg_temp.asset_reject(c,'op_category',jsonb_set(request,'{body,code}','"Other"'),'stale');
  perform pg_temp.asset_reject(c,'op_category',jsonb_set(request,'{body,book}','"Other"'),'op_book');
  perform pg_temp.asset_reject(c,'op_category',jsonb_set(request,'{body,description}','" "'),'fa_category_description');
  perform pg_temp.asset_reject(c,'op_category',jsonb_set(request,'{body,life}','"0"'),'op_asset');
  perform pg_temp.asset_reject(c,'op_category',jsonb_set(request,'{body,reserve,2}','"100002"'),'op_distinct');
  saved:=public.finance_operations(c,'op_category',request);
  assert saved->'id'=category->'id' and (saved->>'version')::int=(category->>'version')::int+1;
  perform pg_temp.asset_reject(c,'op_category',request,'stale');
  select value into strict updated from jsonb_array_elements(public.finance_operations(c,'op_list'))
    where value->>'kind'='category';
  assert updated->'code'=category->'code' and updated->'parent_id'=category->'parent_id';
  assert updated->'body'=(request->'body')-'code'-'unknown';
  assert (select jsonb_agg(value order by value->'id') from jsonb_array_elements(public.finance_operations(c,'op_list'))
            where value->>'kind'<>'category') =
         (select jsonb_agg(value order by value->'id') from jsonb_array_elements(original)
            where value->>'kind'<>'category');
  assert public.finance_workspace(c,'list')=journals;
  addition:=public.finance_operations(c,'op_add','{"body":{"number":"PUMP3","category":"Pump",
    "book":"CORP","day":"2028-01-31","units":"1","cost":"1500","location":"Farm A","description":"New pump"}}');
  select value into strict updated from jsonb_array_elements(public.finance_operations(c,'op_list'))
    where value->'id'=addition->'id';
  assert updated#>>'{body,life}'='48' and updated#>>'{body,costAccount,2}'='100002';
  perform set_config('agronova.test_edit',jsonb_set(request,'{version}',saved->'version')::text,true);
end $edit$;
reset role;
update public.employees set role='manager' where company_id=current_setting('agronova.test_company')::uuid
  and user_id='00000000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.asset_reject(current_setting('agronova.test_company')::uuid,'op_category',
  current_setting('agronova.test_edit')::jsonb,'access_denied');
rollback;
