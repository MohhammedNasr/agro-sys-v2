-- Disposable setup. No opening period or journals are needed to create a book.
begin;
\ir asset_purchase_fixture.sql
select set_config('agronova.test_company',(select id::text from public.companies where code='MAIN'),true);
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $setup$
declare
  s jsonb:='{"ledger":{"name":"Test GL","currency":"EGP","start":1,"scale":2},
    "widths":[2,2,6,3,4,2,2],"units":{"BU01":["Main","01"]},"hierarchy":{},
    "values":{"0":{"01":["Main","LE1","Egypt","Street","Cairo","","001",""]},
    "1":{"00":["None",""]},"2":{"100009":["Cost","Asset"],"100010":["Reserve","Asset"],
    "100012":["Clearing","Asset"],"700003":["Depreciation","Expense"],"210001":["Accrual","Liability"]},
    "3":{"000":["Main",""]},"4":{"0000":["None",""]},"5":{"00":["None",""]},"6":{"00":["None",""]}}}';
  seg text; vals jsonb;
begin
  for seg,vals in select * from jsonb_each(s->'values') loop
    s:=jsonb_set(s,array['hierarchy',seg],(select jsonb_object_agg(k,jsonb_build_object(
      'name',v->>0,'account',case when seg='2' then v->>1 else '' end,'parent','','type','Detail'))
      from jsonb_each(vals) d(k,v)));
  end loop;
  perform public.finance_draft(current_setting('agronova.test_company')::uuid,'draft_save',
    jsonb_build_object('base',0,'revision',0,'draft',jsonb_build_object('sheets',s)));
  perform public.finance_draft(current_setting('agronova.test_company')::uuid,'draft_approve',
    jsonb_build_object('base',0,'revision',1,'draft',jsonb_build_object('sheets',s),'setup',s));
  perform public.finance_draft(current_setting('agronova.test_company')::uuid,'draft_activate','{"base":0,"revision":2}');
end $setup$;
set local role authenticated;

create function pg_temp.expect_error(action text,payload jsonb,expected text) returns void language plpgsql as $$
begin
  begin
    perform public.finance_operations(current_setting('agronova.test_company')::uuid,action,payload);
  exception when raise_exception then
    assert sqlerrm=expected,format('Expected %s, got %s for %s',expected,sqlerrm,action);
    return;
  end;
  raise exception 'unexpected success for % expecting %',action,expected;
end $$;

do $books$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  b jsonb:='{"code":"AgroNova Book","unit":"BU01","startDate":"2026-01-01"}';
  details jsonb:='{"description":"AgroNova Book","minCost":"5000","minUnits":"2",
    "costAccount":["01","00","100009","000","0000","00","00"],
    "reserve":["01","00","100010","000","0000","00","00"],
    "clearing":["01","00","100012","000","0000","00","00"],
    "expense":["01","00","700003","000","0000","00","00"]}';
  asset jsonb:='{"book":"AgroNova Book","number":"A1","description":"Pivot",
    "units":"2","category":"Irrigation","location":"Field","day":"2026-01-01","cost":"5000"}';
  pr jsonb:='{"body":{"unit":"BU01","code":"PR1","description":"Pump","type":"asset",
    "book":"AgroNova Book","units":"5","price":"2500"}}';
  receipt jsonb:='{"body":{"units":"2","code":"R1","day":"2026-01-01"}}';
  x jsonb; y jsonb; z jsonb; params jsonb;
begin
  assert not has_function_privilege('anon','public.finance_operations(uuid,text,jsonb)','execute');
  b:=b||jsonb_build_object('ledger',public.finance_workspace(c,'load')#>'{setup,ledger}');
  params:=jsonb_build_object('body',b);
  perform pg_temp.expect_error('op_book_draft',jsonb_set(params,'{body,startDate}','"2026-02-29"'),'op_start_date');
  perform pg_temp.expect_error('op_book_draft',jsonb_set(params,'{body,ledger,currency}','"EUR"'),'op_book_ledger');
  perform pg_temp.expect_error('op_book',jsonb_build_object('body',(b||details)-'startDate'),'op_start_date');
  perform pg_temp.expect_error('op_book_activate',jsonb_set(params,'{body,minUnits}','"-1"'),'op_book_rules');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
  perform pg_temp.expect_error('op_book_draft',params,'access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);

  x:=public.finance_operations(c,'op_book_draft',params);
  assert x->>'state'='draft' and x->>'version'='1';
  assert public.finance_operations(c,'op_list')#>>'{0,kind}'='book_draft';
  assert public.finance_operations(c,'op_list')#>>'{0,body,startDate}'='2026-01-01';
  assert public.finance_operations(c,'op_list')#>>'{0,body,life}' is null;
  perform pg_temp.expect_error('op_book_draft',jsonb_set(params,'{body,code}','"agronova BOOK"'),'op_book_duplicate');
  perform pg_temp.expect_error('op_pr',pr,'op_book');
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset),'op_book');
  b:=b||details;
  y:=public.finance_operations(c,'op_book_draft',x||jsonb_build_object('body',b-'clearing'));
  assert y->>'version'='2' and y->>'id'=x->>'id';
  params:=jsonb_build_object('body',b);
  perform pg_temp.expect_error('op_book_activate',x||params,'stale');
  perform pg_temp.expect_error('op_book_activate',y||jsonb_build_object('body',b-'clearing'),'ar_account');
  perform pg_temp.expect_error('op_book_activate',y||jsonb_set(params,'{body,clearing}',b->'reserve'),'op_distinct');
  perform pg_temp.expect_error('op_book_activate',y||jsonb_set(params,'{body,expense}',b->'reserve'),'ar_account');
  z:=public.finance_operations(c,'op_book_activate',y||params);
  assert z->>'state'='active' and z->>'version'='3' and z->>'id'=x->>'id';
  perform pg_temp.expect_error('op_book_draft',z||params,'stale');
  perform pg_temp.expect_error('op_book_activate',params,'op_book_duplicate');
  assert jsonb_array_length(public.finance_operations(c,'op_list'))=1;
  assert public.finance_operations(c,'op_list')#>>'{0,body,life}' is null;
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"life":"6"}'::jsonb),'fa_category');
  perform pg_temp.expect_error('op_category',jsonb_build_object('body',details||'{"book":"AgroNova Book","code":"Pivot"}'::jsonb),'op_asset');
  perform public.finance_operations(c,'op_category',jsonb_build_object('body',details||
    '{"book":"AgroNova Book","code":"Irrigation","life":"60"}'::jsonb));
  perform public.finance_operations(c,'op_category',jsonb_build_object('body',details||
    '{"book":"AgroNova Book","code":"Vehicles","life":"48"}'::jsonb));
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"life":"0"}'::jsonb),'fa_life');
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"life":"1000"}'::jsonb),'fa_life');

  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"day":"2025-12-31"}'::jsonb),'op_before_book');
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"units":"1"}'::jsonb),'op_threshold');
  perform pg_temp.expect_error('op_add',jsonb_build_object('body',asset||'{"cost":"4999"}'::jsonb),'op_threshold');
  perform pg_temp.expect_error('op_upload',jsonb_build_object('body',jsonb_build_object('book',b->>'code'),
    'rows',jsonb_build_array(asset,asset||'{"number":"A2","day":"2025-12-31"}'::jsonb)),'op_before_book');
  assert jsonb_array_length(public.finance_operations(c,'op_list'))=3;
  x:=public.finance_operations(c,'op_add',jsonb_build_object('body',asset));
  assert public.finance_operations(c,'op_list')#>>'{0,body,life}'='60';
  perform public.finance_operations(c,'op_upload',jsonb_build_object('body',jsonb_build_object('book',b->>'code'),
    'rows',jsonb_build_array(asset||'{"category":"vehicles","number":"A2","life":""}'::jsonb,
      asset||'{"category":"Vehicles","number":"A3","life":"72"}'::jsonb)));
  assert public.finance_operations(c,'op_list')#>>'{1,body,life}'='48';
  assert public.finance_operations(c,'op_list')#>>'{0,body,life}'='72';
  assert public.finance_operations(c,'op_list')#>>'{3,body,life}'='48';
  perform pg_temp.expect_error('op_post',x||'{"body":{}}'::jsonb,'period_closed');
  pr:=pg_temp.purchase_item(c,pr);
  perform pg_temp.expect_error('op_pr',jsonb_set(pr,'{body,units}','"1"'),'op_threshold');
  x:=public.finance_operations(c,'op_pr',pr);
  y:=public.finance_operations(c,'op_order',x||'{"body":{"code":"PO1","supplier":"Test",
    "offset":["01","00","210001","000","0000","00","00"]}}'::jsonb);
  perform pg_temp.expect_error('op_receive',y||jsonb_set(receipt,'{body,day}','"2025-12-31"'),'op_before_book');
  perform pg_temp.expect_error('op_receive',y||jsonb_set(receipt,'{body,units}','"4"'),'op_threshold');
  assert public.finance_operations(c,'op_list')#>>'{0,body,receivedUnits}'='0';
end $books$;
reset role;
\ir asset_migration.sql
\ir unified_assets.sql
\ir asset_pages.sql
\ir catalog_entry.sql
do $$ begin
  assert not exists(select from agronova_private.finance_periods);
  assert not exists(select from agronova_private.finance_journals);
end $$;
rollback;
