-- Run on the disposable database after bootstrap. Exercise the public RPCs.
begin;
select set_config('agronova.test_company',(select id::text from public.companies where code='MAIN'),true);
insert into agronova_private.recode_access values(current_setting('agronova.test_company')::uuid,
 '00000000-0000-0000-0000-000000000001',now()+interval '24 hours');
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

do $asset$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  chart jsonb:='{
    "ledger":{"name":"Test GL","currency":"EGP","start":1,"scale":2},
    "widths":[2,2,6,3,4,2,2],"units":{"BU1":["Main","01"]},"hierarchy":{},
    "values":{"0":{"01":["Demo","LE1","Egypt","Street","Cairo","","001",""]},"1":{"01":["Sales",""]},
      "2":{"100001":["Cost","Asset"],"100002":["Clearing","Asset"],"100003":["Reserve","Asset"],
           "100004":["Category clearing","Asset"],"210101":["Accrual","Liability"],"210102":["AP","Liability"],"500099":["Unused","Expense"],"500000":["Expense","Expense"]},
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
  a2 jsonb; rep jsonb; rep2 jsonb; req jsonb; tag jsonb; bill jsonb; supplier jsonb; saved jsonb; direct jsonb; data_ jsonb; jcnt int; df jsonb; original jsonb; cr jsonb;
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


  perform public.finance_periods(c,'period_open','{"module":"AP","month":"2028-01","first":true}');
  b:='{"book":"CORP","category":"Pump","number":"V1","description":"Truck","units":"1","cost":"3200000","life":"60","location":"HQ","day":"2028-01-01","residual":"0","queue":"ready"}';
  asset:=public.finance_operations(c,'op_add',jsonb_build_object('body',b));
  select value into asset from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->>'kind'='asset';
  asset:=public.finance_operations(c,'op_post',asset||'{"body":{}}')||'{"body":{}}'::jsonb;
  perform public.finance_operations(c,'op_final',asset);
  perform public.finance_operations(c,'op_add',jsonb_build_object('body',b||'{"number":"V2"}'::jsonb));
  a2:=public.finance_operations(c,'op_list')->0;
  a2:=public.finance_operations(c,'op_post',a2||'{"body":{}}')||'{"body":{}}'::jsonb;
  perform public.finance_operations(c,'op_final',a2);
  select value->'body' into original from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=asset->'id';
  df:=public.finance_draft(c,'draft_load');
  assert (public.finance_recode(c,'recode_status','{}')->>'enabled')::boolean;
  df:=jsonb_build_object('base',df->'version','revision',df->'revision','draft','{}'::jsonb,'new','500088');
  begin
    perform public.finance_recode(c,'recode_approve',df||'{"old":"100001"}'::jsonb);
    raise exception 'posted account changed';
  exception when raise_exception then assert sqlerrm='segment_in_use',sqlerrm; end;
  saved:=public.finance_recode(c,'recode_approve',df||'{"old":"500099"}'::jsonb);
  -- A first use may occur between the two clicks. Roll the draft journal back
  -- with the expected exception, then retry the original approval.
  begin
    perform public.finance_workspace(c,'save','{"document":{
     "source":"GL","kind":"manual","ref":"Race","description":"New use","unit":"BU1","day":"2028-01-31","party":"",
     "lines":[{"codes":["01","01","500099","010","0000","00","00"],"dr":"100","cr":"0","note":""},
     {"codes":["01","01","210101","010","0000","00","00"],"dr":"0","cr":"100","note":""}]}}');
    perform public.finance_draft(c,'draft_activate',jsonb_build_object('base',df->'base','revision',saved->'revision'));
    raise exception 'new draft dependency ignored at activation';
  exception when raise_exception then assert sqlerrm='segment_in_use',sqlerrm; end;
  perform public.finance_draft(c,'draft_activate',jsonb_build_object('base',df->'base','revision',saved->'revision'));
  assert not (public.finance_recode(c,'recode_status','{}')->>'enabled')::boolean;
  assert public.finance_workspace(c,'load')#>>'{setup,values,2,500088,0}'='Unused';
  assert public.finance_workspace(c,'load')#>'{setup,values,2,500099}' is null;
  begin
    perform public.finance_recode(c,'recode_approve',df||'{"old":"500088","new":"500077"}'::jsonb);
    raise exception 'reused correction';
  exception when raise_exception then assert sqlerrm='recode_used',sqlerrm; end;
  jcnt:=jsonb_array_length(public.finance_workspace(c,'list'));
  b:='{"reported":"2028-01-02","odometer":"4000","maintenance":"unscheduled","fault":"engine","employee":"Driver","description":"Engine","status":"open"}';
  rep:=public.finance_repairs(c,'repair_create',b||jsonb_build_object('asset',asset->'id'));
  rep2:=public.finance_repairs(c,'repair_create',b||jsonb_build_object('asset',a2->'id'));
  data_:=public.finance_repairs(c,'repair_load');
  assert jsonb_array_length(data_->'requests')=0 and jsonb_array_length(public.finance_workspace(c,'list'))=jcnt;
  supplier:=public.finance_ap(c,'ap_supplier_save','{"body":{"code":"V001","name":"Factory","sites":[{"name":"Main","address":"HQ"}],
    "active":true,"taxId":"","phone":"","email":"","bank":"","terms":30,"method":"transfer","liability":"210102"}}');
  req:=jsonb_build_object('repairId',rep->'id','ref','WO1','costType','labor','body',
    (requisition->'body')||jsonb_build_object('type','service','expense',bk->'expense','price','400000','units','1'));
  pr:=public.finance_repairs(c,'repair_pr',req);
  po:=public.finance_operations(c,'op_order',pr||purchase);
  rc:=public.finance_operations(c,'op_receive',po||jsonb_set(receive,'{body,units}','"1"'))||'{"body":{}}'::jsonb;
  select value#>'{body,repair}' into tag from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=rc->'id';
  assert tag->'repairId'=rep->'id' and tag->'assetId'=asset->'id',tag;
  tag:=tag||jsonb_build_object('receiptId',rc->'id');
  bill:=jsonb_build_object('supplier_id',supplier->'id','supplier_version',1,'body',
   '{"number":"INV1","invoiceDay":"2028-01-31","day":"2028-01-31","due":"2028-01-31","description":"Repair","unit":"BU1","site":"Main","total":"400000","taxAccount":"","lines":[{"codes":["01","01","210101","010","0000","00","00"],"net":"400000","rate":0,"note":"Engine"}]}'::jsonb);
  bill:=jsonb_set(bill,'{body,lines,0,repair}',tag);
  begin
    perform public.finance_ap(c,'ap_invoice_save',bill);
    raise exception 'draft receipt matched';
  exception when raise_exception then assert sqlerrm='repair_match',sqlerrm; end;
  perform public.finance_operations(c,'op_final',rc);
  bill:=jsonb_set(bill,'{body,po}','"PO1"');
  begin
    perform public.finance_ap(c,'ap_invoice_save',bill #- '{body,lines,0,repair}');
    raise exception 'unmatched PO text accepted';
  exception when raise_exception then assert sqlerrm='repair_match',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(bill,'{body,lines,0,codes}',bk->'expense'));
    raise exception 'expensed twice';
  exception when raise_exception then assert sqlerrm='repair_match',sqlerrm; end;
  saved:=public.finance_ap(c,'ap_invoice_save',bill);
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(bill,'{body,number}','"DUP"'));
    raise exception 'receipt overbilled';
  exception when raise_exception then assert sqlerrm='repair_reserved',sqlerrm; end;
  saved:=public.finance_ap(c,'ap_approve',public.finance_ap(c,'ap_submit',saved));
  journal:=public.finance_workspace(c,'list')->0;
  assert journal#>>'{document,lines,0,codes,2}'='210101' and journal#>>'{document,lines,1,codes,2}'='210102';
  perform public.finance_workspace(c,'post',journal);
  data_:=public.finance_repairs(c,'repair_load');
  assert (select sum((v->>'net')::int) from jsonb_array_elements(data_->'movements') v where v->>'status'='final' and v->>'source'<>'settlement')=400000;
  perform public.finance_repairs(c,'repair_status',jsonb_build_object('repairId',rep->'id','status','closed','ready','2028-01-30','version',1));
  direct:=jsonb_build_object('repairId',rep->'id','ref','wo1','supplier',supplier->'id','filename','doc.pdf','file','JVBERi0=','costType','parts','description','Tyres','amount','300000','number','INV2');
  begin
    perform public.finance_repairs(c,'repair_send',direct);
    raise exception 'duplicate route';
  exception when raise_exception then assert sqlerrm='repair_duplicate',sqlerrm; end;
  direct:=direct||jsonb_build_object('repairId',rep2->'id','ref','WO2');
  req:=public.finance_repairs(c,'repair_send',direct);
  assert public.finance_repairs(c,'repair_attachment',req)->>'file'='JVBERi0=';
  tag:=jsonb_build_object('requestId',req->'id','assetId',a2->'id','repairId',rep2->'id','costType','parts','vehicle','V2');
  bill:=jsonb_set(bill #- '{body,po}','{body,number}','"INV2"');
  bill:=jsonb_set(bill,'{body,lines,0,repair}',tag);
  bill:=jsonb_set(bill,'{body,lines,0,codes}',bk->'expense');
  bill:=jsonb_set(jsonb_set(bill,'{body,total}','"300000"'),'{body,lines,0,net}','"300000"');
  saved:=public.finance_ap(c,'ap_invoice_save',bill);
  for i in 1..2 loop
    assert public.finance_repairs(c,'repair_load','{"inbox":true}')#>'{requests,0,linked}'=saved->'id';
  end loop;
  assert jsonb_array_length(public.finance_ap(c,'ap_invoices'))=2;
  perform public.finance_ap(c,'ap_approve',public.finance_ap(c,'ap_submit',saved));
  perform public.finance_workspace(c,'post',public.finance_workspace(c,'list')->0);
  direct:=direct||'{"ref":"WO3","costType":"labor","number":"INV3","amount":"100000"}'::jsonb;
  req:=public.finance_repairs(c,'repair_send',direct);
  tag:=tag||jsonb_build_object('requestId',req->'id','costType','labor');
  bill:=jsonb_set(jsonb_set(bill,'{body,number}','"INV3"'),'{body,lines,0,repair}',tag);
  bill:=jsonb_set(jsonb_set(bill,'{body,total}','"100000"'),'{body,lines,0,net}','"100000"');
  saved:=public.finance_ap(c,'ap_invoice_save',bill);
  perform public.finance_ap(c,'ap_approve',public.finance_ap(c,'ap_submit',saved));
  perform public.finance_workspace(c,'post',public.finance_workspace(c,'list')->0);
  data_:=public.finance_repairs(c,'repair_load');
  assert (select sum((v->>'net')::int) from jsonb_array_elements(data_->'movements') v where v->>'status'='final' and v->>'source'='invoice')=400000;
  assert (select count(distinct q->>'repair_id') from jsonb_array_elements(data_->'requests') q where q->>'route'='direct')=1;
  req:=public.finance_repairs(c,'repair_send',direct||jsonb_build_object('repairId',rep->'id','ref','Late','number','INV4','amount','120000'));
  tag:=tag||jsonb_build_object('requestId',req->'id','assetId',asset->'id','repairId',rep->'id','vehicle','V1');
  bill:=jsonb_set(jsonb_set(bill,'{body,number}','"INV4"'),'{body,lines,0,repair}',tag);
  req:=public.finance_repairs(c,'repair_send',direct||'{"ref":"split","number":"INV4","amount":"80000"}'::jsonb);
  b:=bill#>'{body,lines,0}';
  b:=jsonb_set(b,'{repair}',tag||jsonb_build_object('requestId',req->'id','assetId',a2->'id','repairId',rep2->'id','vehicle','V2'));
  bill:=jsonb_set(jsonb_set(bill,'{body,total}','"200000"'),'{body,lines,1}',b);
  bill:=jsonb_set(jsonb_set(bill,'{body,lines,0,net}','"120000"'),'{body,lines,1,net}','"80000"');
  saved:=public.finance_ap(c,'ap_invoice_save',bill);
  assert public.finance_repairs(c,'repair_load')#>>'{repairs,1,status}'='closed';
  assert (select count(*) from jsonb_array_elements(public.finance_repairs(c,'repair_load')->'movements') v where v->'invoice_id'=saved->'id')=2;
  perform public.finance_ap(c,'ap_approve',public.finance_ap(c,'ap_submit',saved));
  perform public.finance_workspace(c,'post',public.finance_workspace(c,'list')->0);
  data_:=public.finance_repairs(c,'repair_load');
  assert (select count(*) from jsonb_array_elements(data_->'movements') v
    join jsonb_array_elements(data_->'requests') q on q->'id'=v->'request_id'
    where v->'invoice_id'=saved->'id' and v->>'status'='final' and
      ((q->'repair_id'=rep->'id' and v->>'net'='120000') or (q->'repair_id'=rep2->'id' and v->>'net'='80000')))=2;
  perform public.finance_workspace(c,'save','{"final":true,"document":{
     "source":"AP","kind":"credit","ref":"Credit1","description":"Return","unit":"BU1","day":"2028-01-31","party":"Factory",
     "lines":[{"codes":["01","01","210102","010","0000","00","00"],"dr":"5000","cr":"0","note":""},
     {"codes":["01","01","500000","010","0000","00","00"],"dr":"0","cr":"5000","note":""}]}}');
  journal:=public.finance_workspace(c,'list')->0;
  cr:=jsonb_build_object('repairId',rep->'id','origin','I'||(saved->>'id')||'/1','journal',journal->'id','line',2);
  perform public.finance_repairs(c,'repair_credit',cr);
  begin
    perform public.finance_repairs(c,'repair_credit',cr);
    raise exception 'duplicate credit';
  exception when raise_exception then assert sqlerrm='repair_duplicate',sqlerrm; end;
  assert (select sum((v->>'net')::int) from jsonb_array_elements(public.finance_repairs(c,'repair_load')->'movements') v where v->>'source'='credit')=-5000;
  assert (select value->'body' from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->'id'=asset->'id')=original;
end $asset$;
rollback;
