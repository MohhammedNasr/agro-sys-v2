begin;
\ir asset_purchase_fixture.sql
\ir project_fixture.sql
set local search_path=pg_catalog,agronova_private,public,pg_temp;
create function pg_temp.pp(b jsonb,a text default 'apply',token text default gen_random_uuid()::text)
returns jsonb language sql as $$
 select public.projects_ppm(current_setting('demo.company')::uuid,'ppm_'||a,
 jsonb_build_object('request_key',token,'rows',case when jsonb_typeof(b)='array' then b else jsonb_build_array(
 jsonb_build_object('day','2026-01-10','task',current_setting('demo.node'))||b) end))#>'{rows,0}'
$$;
create function pg_temp.bad(b jsonb,msg text) returns void language plpgsql as $$
begin
 perform pg_temp.pp(b); raise exception 'unexpected success';
exception when others then assert sqlerrm=msg or sqlstate=msg,sqlerrm||' expected '||msg; end $$;
create function pg_temp.view_() returns jsonb language sql as $$
 select public.projects_ppm(current_setting('demo.company')::uuid,'ppm_load','{"day":"2026-01-31"}')
$$;
create function pg_temp.inv(num text,net text,acct text default '500000') returns jsonb language plpgsql as $$
declare c uuid:=current_setting('demo.company')::uuid; i jsonb;
begin
 i:=public.finance_ap(c,'ap_invoice_save',jsonb_build_object('supplier_id',current_setting('demo.supplier'),'supplier_version',1,
 'body',jsonb_build_object('number',num,'invoiceDay','2026-01-10','day','2026-01-10','due','2026-02-09','description','Pump',
 'unit','BU1','site','Main','total',net,'taxAccount','','lines',jsonb_build_array(jsonb_build_object(
 'codes',jsonb_build_array('01','01',acct,'010','0001','00','00'),'net',net,'rate',0,'note','Installation')))));
 i:=public.finance_ap(c,'ap_approve',public.finance_ap(c,'ap_submit',i));
 return jsonb_build_object('kind','ap','ref',num,'invoice',i->'id','invoice_version',i->'version','distribution',1);
end $$;
do $$
declare c uuid:=current_setting('demo.company')::uuid; emp uuid:=current_setting('demo.admin')::uuid; p jsonb; t jsonb; s jsonb;
begin
 perform public.finance_periods(c,'period_open','{"module":"AP","month":"2026-01","first":true}');
 s:=public.finance_ap(c,'ap_supplier_save','{"body":{"code":"V1","name":"Test","sites":[{"name":"Main","address":"HQ"}],
 "active":true,"taxId":"","phone":"","email":"","bank":"","terms":30,"method":"transfer","liability":"210101"}}');
 perform set_config('demo.supplier',s->>'id',true);
 p:=pg_temp.pj('project_create',jsonb_build_object('code','P2','name','Pumps','unit','BU1','segment','0001',
  'manager_id',emp,'accountant_id',emp,'start_date','2026-01-01','end_date','2026-12-31','cutover','2026-01-01'));
 t:=pg_temp.pj('node_create',jsonb_build_object('project_id',p->'id','name','Service','owner_id',emp,'kind','task',
 'weight','100','method','hours','target','20','start_date','2026-01-01','end_date','2026-12-31'));
 perform pg_temp.pj('plan_approve',jsonb_build_object('project_id',p->'id'));
 perform set_config('demo.p2',p->>'id',true); perform set_config('demo.t2',t->>'id',true);
end $$;
create function pg_temp.trade_policy(patch jsonb default '{}') returns jsonb language sql as $$
 select jsonb_build_object('line',current_setting('demo.line'))||
 '{"kind":"policy","feature":"trade","ref":"Policy 1","reason":"Test policy","pricing":"exclusive","tax":10,"retain":5,
 "currency":"EGP","direction":"ledger_per_unit","release_days":1,
 "revenue":["01","01","400000","010","0001","00","00"],"cash":["01","01","100001","010","0001","00","00"],
 "tax_account":["01","01","210101","010","0001","00","00"],"gain":["01","01","400000","010","0001","00","00"],
 "loss":["01","01","500000","010","0001","00","00"]}'::jsonb||patch
$$;
savepoint clean;
-- One approved AP charge, a device and a shared posted expense.
-- Preview must never create a cost. Linking must not rebook GL.
do $$
declare c uuid:=current_setting('demo.company')::uuid; t text:=current_setting('demo.node');
  u text:=current_setting('demo.units')::jsonb->>0; a jsonb; g jsonb; x jsonb; r jsonb;
begin
 a:=pg_temp.inv('AP-DEVICE','650000')||jsonb_build_object('device',u,'splits',
    jsonb_build_array(jsonb_build_object('task',t,'amount','650000')));
 assert pg_temp.view_()#>>'{invoices,0,segment}'='0001';
 assert pg_temp.view_()#>>'{invoices,0,account_type}'='Expense';
 perform pg_temp.bad(a||jsonb_build_object('device',gen_random_uuid()),'ppm_device');
 x:=pg_temp.pp(a,'preview'); assert not x?'error',x;
 assert jsonb_array_length(pg_temp.view_()->'costs')=0;
 perform pg_temp.pp(a);
 assert pg_temp.view_()#>>'{devices_cost,0,actual}'='650000';
 assert pg_temp.view_()#>>'{devices_cost,0,profit}' is null;
 assert jsonb_array_length(pg_temp.view_()->'gl_sources')=0;
 g:=public.finance_workspace(c,'save','{"final":true,"document":{"source":"GL","kind":"manual","ref":"Rental","description":"Rental expense",
    "unit":"BU1","day":"2026-01-10","party":"sample","lines":[
      {"codes":["01","01","500000","010","0001","00","00"],"dr":"20000","cr":"0","note":""},
      {"codes":["01","01","210101","010","0001","00","00"],"dr":"0","cr":"20000","note":""}]}}');
 assert jsonb_array_length(pg_temp.view_()->'gl_sources')=1;
 r:=jsonb_build_object('kind','gl','ref','LINK','journal_id',g->'id','distribution',1);
 perform pg_temp.bad(r||'{"distribution":2}','ppm_source');
 x:=pg_temp.pp(r,'preview'); assert x#>>'{result,amount}'='20000',x;
 perform pg_temp.pp(r);
 perform pg_temp.bad(r||'{"ref":"RETRY"}','23505');
 x:=pg_temp.view_();
 assert jsonb_array_length(x->'gl_sources')=0;
 assert x#>>'{contracts_cost,0,actual}'='670000' and x#>>'{contracts_cost,0,shared}'='20000',x->'contracts_cost';
 assert (select count(*) from finance_journals)=2;
 assert not exists(select from ppm_reconcile where difference<>0);
end $$;
rollback to clean;
do $$
declare b jsonb:=pg_temp.inv('A','1000000'); x jsonb; r jsonb; c uuid:=current_setting('demo.company')::uuid;
begin
 assert not has_function_privilege('anon','public.projects_ppm(uuid,text,jsonb)','execute');
 begin perform public.projects_ppm(gen_random_uuid(),'ppm_load'); raise exception 'foreign';
 exception when raise_exception then assert sqlerrm='access_denied'; end;
 b:=b||jsonb_build_object('splits',jsonb_build_array(jsonb_build_object('task',current_setting('demo.node'),'amount','600000'),
  jsonb_build_object('task',current_setting('demo.t2'),'amount','400000')));
 perform pg_temp.bad(jsonb_set(b,'{splits,0,amount}','"1000000"'),'ppm_split');
 x:=pg_temp.pp(b,'preview'); assert not x?'error',x;
 assert (select count(*) from ppm_movements)=0 and (select status from finance_journals)='draft';
 x:=pg_temp.pp(b,'apply','once'); assert x=pg_temp.pp(b,'apply','once');
 assert (select count(*) from finance_journals where status='final')=1;
 assert (select sum(amount) from ppm_movements)=1000000 and jsonb_array_length(pg_temp.view_()->'costs')=2;
 perform pg_temp.bad(b||'{"ref":"again"}','23505');
 r:=jsonb_build_object('kind','reverse','ref','credit','original',x->'id','reason','Remove charge',
  'offset','["01","01","500000","010","0000","00","00"]'::jsonb);
 perform pg_temp.pp(r);
 assert (select sum(amount) from ppm_movements)=0 and (select count(*) from ppm_movements)=4;
 assert not exists(select from ppm_reconcile where difference<>0);
 perform pg_temp.bad(r||'{"ref":"again"}','ppm_locked');
end $$;
rollback to clean;
do $$
declare pr jsonb:='{"kind":"reserve","ref":"PR1","description":"Fieldwork","expense":["01","01","500000","010","0001","00","00"],"units":"20","price":"100000"}';
 x jsonb; po jsonb; r jsonb; f jsonb; inv jsonb; cancel_ jsonb;
begin
 perform pg_temp.pp('{"kind":"budget","ref":"B1","amount":"7500000","revision":0,"control":"block"}');
 perform pg_temp.bad(pr||'{"units":"80"}','ppm_funds');
 x:=pg_temp.pp(pr);
 po:=pg_temp.pp(jsonb_build_object('kind','order','ref','PO1','original',x->'id','item_version',1,
  'supplier','Test','offset','["01","01","210102","010","0001","00","00"]'::jsonb));
 f:=pg_temp.view_()#>'{funds,0}';
 assert f->>'available'='5500000' and f->>'committed'='2000000' and f->>'reserved'='0',f;
 r:=pg_temp.pp(jsonb_build_object('kind','receive','ref','R1','original',po->'id','item_version',1,'units','8'));
 f:=pg_temp.view_()#>'{funds,0}';
 assert f->>'committed'='1200000' and f->>'actual'='800000',f;
 inv:=pg_temp.inv('MATCH','800000','210102')||jsonb_build_object('receipt',r->'id');
 perform pg_temp.pp(inv);
 assert pg_temp.view_()#>>'{funds,0,available}'='5500000';
 cancel_:=jsonb_build_object('kind','cancel','ref','Stop','original',po->'id','item_version',2,'reason','Stop work');
 perform pg_temp.bad(cancel_||'{"item_version":1}','stale');
 perform pg_temp.pp(cancel_);
 assert pg_temp.view_()#>>'{funds,0,available}'='6700000';
end $$;
rollback to clean;
do $$
declare kind_ text; x jsonb; f jsonb; b jsonb:='{"kind":"type","category":"Direct","uom":"hour","chargeable":true,"billable":true,
"end":"2026-12-31","offset_type":"Liability","expense":["01","01","500000","010","0001","00","00"],"offset":["01","01","210101","010","0001","00","00"]}';
begin
 perform pg_temp.pp('{"kind":"budget","ref":"Budget","revision":0,"amount":"7500000","control":"block"}');
 foreach kind_ in array array['labor','material','subcontract','transport'] loop
   perform pg_temp.pp(b||jsonb_build_object('type',kind_,'ref',kind_));
 end loop;
 perform pg_temp.pp(b||'{"kind":"burden","ref":"H","type":"labor","component":"Indirect","percent":25}');
 perform pg_temp.pp('{"kind":"rate","ref":"L1","resource":"Tech","type":"labor","rate":"100000","overtime":"1.5"}');
 x:=pg_temp.pp('{"kind":"labor","ref":"TS-1","resource":"Tech","quantity":"10","overtime":"4"}','submit');
 assert (select count(*) from ppm_movements)=0;
 perform pg_temp.pp(x,'approve');
 begin perform pg_temp.pp(x,'approve'); raise exception 'unexpected success';
 exception when raise_exception then assert sqlerrm='stale'; end;
 perform pg_temp.pp('{"kind":"transport","ref":"TR-1","rate":"500000","quantity":"1"}');
 x:=pg_temp.pp('{"kind":"material","ref":"M-1","inventory":"Issue 1","valuation":"FIFO","rate":"100000","quantity":"10"}');
 perform pg_temp.pp(jsonb_build_object('kind','material_return','original',x->'id','ref','MR-1','quantity','2'));
 perform pg_temp.pp('{"kind":"subcontract","ref":"SC-1","rate":"400000","quantity":"1"}');
 perform pg_temp.pp('{"kind":"forecast","ref":"Jan ETC","amount":"3800000","revision":0}');
 f:=pg_temp.view_()#>'{funds,0}';
 assert f->>'available'='4300000' and f->>'actual'='3200000' and f->>'overhead'='300000' and f->>'eac'='7000000',f;
end $$;
rollback to clean;
do $$
declare b jsonb:='{"kind":"capacity","ref":"R1","type":"person","resource":"Tech","skill":"Pump","site":"A","calendar":"daily","hours":40,"end":"2026-01-16"}';
 x jsonb; y jsonb; a jsonb; s jsonb;
begin
 x:=pg_temp.pp(b); y:=pg_temp.pp(b||'{"ref":"R2","resource":"Other"}');
 a:=jsonb_build_object('kind','assign','ref','Plan 1','capacity',x->'id','hours',32,'end','2026-01-16');
 perform pg_temp.pp(a);
 a:=a||jsonb_build_object('ref','Plan 2','hours',16,'task',current_setting('demo.t2'));
 s:=pg_temp.pp(a); assert (s#>>'{result,excess}')::int=8,s;
 perform pg_temp.pp(a||jsonb_build_object('ref','Plan 3','original',s->'id','capacity',y->'id','reason','Reassign'));
 assert (select sum(excess) from ppm_capacity)=0 and (select sum(booked) from ppm_capacity)=48;
end $$;
rollback to clean;
do $$ begin perform pg_temp.bad(pg_temp.trade_policy(),'ppm_disabled'); end $$;
insert into ppm_features select current_setting('demo.company')::uuid,k,'Synthetic only' from unnest(array['trade','asset','methods','cip']) k;
savepoint enabled;
do $$
declare l uuid:=current_setting('demo.line')::uuid; b jsonb; x jsonb; v jsonb;
begin
 assert (select sum(amount) from ppm_funding where line_id=l)=10000000;
 b:=jsonb_build_object('kind','fund','ref','Split','line',l,'end','2026-12-31','splits',
 jsonb_build_array(jsonb_build_object('task',current_setting('demo.node'),'percent',60),
 jsonb_build_object('task',current_setting('demo.t2'),'percent',40)));
 perform pg_temp.bad(jsonb_set(b,'{splits,0,percent}','65'),'ppm_split');
 perform pg_temp.pp(b);
 assert (select array_agg(amount order by amount) from ppm_funding)=array[4000000,6000000]::bigint[];
 perform pg_temp.pp(pg_temp.trade_policy());
 b:=jsonb_build_object('kind','invoice','ref','TAX','line',l,'amount','1000000');
 perform pg_temp.bad(b||'{"amount":"10000001"}','ppm_funding');
 x:=pg_temp.pp(b);
 v:=x->'result';
 assert v->>'tax'='100000' and v->>'gross'='1100000' and v->>'retained'='50000' and v->>'due'='1050000',x;
 assert public.finance_ar(current_setting('demo.company')::uuid,'ar_documents','{}')#>>'{0,project_origin,line_code}'='L1';
 b:=jsonb_build_object('kind','release','ref','Partial','amount','20000','original',x->'id');
 perform pg_temp.bad(b,'ppm_retention');
 b:=b||'{"day":"2026-01-11"}';
 perform pg_temp.pp(b); perform pg_temp.pp(b||'{"ref":"Release","amount":"30000"}');
 perform pg_temp.bad(b||'{"ref":"Retry"}','ppm_retention');
 assert (select count(*) from ar_documents)=1;
end $$;
rollback to enabled;
do $$
declare c uuid:=current_setting('demo.company')::uuid; x jsonb; a jsonb; b jsonb; q jsonb:='{"base":"EGP","currency":"USD","month":"2026-01","version":0,"rate":"50","note":"test"}';
begin
 perform pg_temp.pp(pg_temp.trade_policy('{"currency":"USD","tax":0,"retain":0}'));
 b:=jsonb_build_object('kind','invoice','ref','USD-1','line',current_setting('demo.line'),'fx_version',1,'amount','100000');
 perform pg_temp.bad(b,'ppm_rate');
 perform public.finance_exchange_rates(c,'fx_save',q);
 x:=pg_temp.pp(b); assert x#>>'{result,gross}'='5000000',x;
 perform public.finance_exchange_rates(c,'fx_save',q||'{"version":1,"rate":"51"}');
 a:=pg_temp.pp(jsonb_build_object('kind','collect','ref','Pay','original',x->'id','amount','100000','fx_version',2));
 assert a#>>'{result,difference}'='100000' and (select sum(remaining) from ar_items)=0,a;
 assert (select result->>'gross' from ppm_events where kind='invoice')='5000000';
 a:=pg_temp.pp(jsonb_build_object('kind','reverse_receipt','ref','Undo','original',a->'id','reason','Bank returned'));
 assert a#>>'{result,difference}'='-100000' and (select sum(remaining) from ar_items)=5000000,a;
 perform pg_temp.pp(jsonb_build_object('kind','credit','ref','CR','original',x->'id','reason','Cancel invoice'));
 assert pg_temp.view_()#>>'{funding,0,recognized}'='0';
end $$;
rollback to clean;
insert into ppm_features select current_setting('demo.company')::uuid,k,'Synthetic only' from unnest(array['trade','asset','methods','cip']) k;
do $$
declare c uuid:=current_setting('demo.company')::uuid; a jsonb; b jsonb; x jsonb;
 book jsonb:='{"code":"TEST","unit":"BU1","startDate":"2026-01-01","description":"Test only","life":"60","minCost":"1","minUnits":"1",
 "costAccount":["01","01","100003","010","0001","00","00"],"reserve":["01","01","100004","010","0001","00","00"],
 "clearing":["01","01","100002","010","0001","00","00"],"expense":["01","01","500000","010","0001","00","00"]}';
begin
 perform public.finance_periods(c,'period_open','{"module":"FA","month":"2026-01","first":true}');
 book:=book||jsonb_build_object('ledger',public.finance_workspace(c,'load')#>'{setup,ledger}');
 perform public.finance_operations(c,'op_book_activate',jsonb_build_object('body',book));
 perform public.finance_operations(c,'op_category',jsonb_build_object('body',book||'{"book":"TEST","code":"System"}'::jsonb));
 a:=pg_temp.pp(pg_temp.inv('CIP-INV','5000000','100002')||jsonb_build_object('capital',true,'splits',
  jsonb_build_array(jsonb_build_object('task',current_setting('demo.node'),'amount','5000000'))));
 b:=jsonb_build_object('original',a->'id')||'{"kind":"capitalize","ref":"CA-1","remaining":"5000000","book":"TEST",
  "assets":[{"number":"FA1","description":"Pump","cost":"1800000","category":"System","units":"1","location":"Field"},
  {"number":"FA2","description":"Pivot","cost":"1200000","category":"System","life":"120","units":"1","location":"Field"}]}'::jsonb;
 x:=pg_temp.pp(b); assert x#>>'{result,remaining}'='2000000',x;
 assert (select value#>>'{body,life}' from jsonb_array_elements(public.finance_operations(c,'op_list'))
   where value->>'kind'='asset' and value#>>'{body,number}'='FA2')='120';
 perform pg_temp.bad(b||'{"ref":"CA-2"}','stale');
 assert (select sum(cip) from ppm_funds)=2000000;
 assert not exists(select from ppm_reconcile where difference<>0);
 begin
   x:=public.finance_operations(c,'op_pr',pg_temp.purchase_item(c,'{"body":{"unit":"BU1","code":"PR-FA","description":"Pump","type":"asset",
     "book":"TEST","units":"1","price":"5000000"}}'));
   x:=public.finance_operations(c,'op_order',x||'{"body":{"code":"PO-FA","supplier":"Test","offset":["01","01","210102","010","0001","00","00"]}}');
   perform public.finance_operations(c,'op_receive',x||'{"body":{"units":"1","code":"REC-FA","day":"2026-01-11","invoice":"CIP-INV"}}');
   raise exception 'Unexpected duplicate receipt';
 exception when raise_exception then assert sqlerrm='ppm_duplicate',sqlerrm; end;
 assert (select count(*) from finance_items i join finance_journals j on i.journal_id=j.id where i.kind='asset' and j.status='final')=2;
end $$;
rollback to clean;
insert into ppm_features select current_setting('demo.company')::uuid,k,'Synthetic only' from unnest(array['trade','methods']) k;
select public.finance_periods(current_setting('demo.company')::uuid,'period_open','{"module":"GL","month":"2026-02"}');
do $$
declare kind_ text; x jsonb; f jsonb; b jsonb:='{"kind":"type","category":"Direct","uom":"hour","chargeable":true,"billable":true,
"end":"2026-12-31","offset_type":"Liability","expense":["01","01","500000","010","0001","00","00"],"offset":["01","01","210101","010","0001","00","00"]}';
begin
 perform pg_temp.pp('{"kind":"budget","ref":"Budget","revision":0,"amount":"3750000","control":"block"}');
 perform pg_temp.pp('{"kind":"budget","day":"2026-02-01","ref":"Feb","revision":0,"amount":"3750000","control":"block"}');
 foreach kind_ in array array['labor','material','subcontract','transport'] loop
   perform pg_temp.pp(b||jsonb_build_object('type',kind_,'ref',kind_));
 end loop;
 perform pg_temp.pp(b||'{"kind":"burden","ref":"H","type":"labor","component":"Indirect","percent":25}');
 perform pg_temp.pp('{"kind":"rate","ref":"L1","resource":"Tech","type":"labor","rate":"100000","overtime":"1.5"}');
 x:=pg_temp.pp('{"kind":"labor","ref":"TS-1","resource":"Tech","quantity":"10","overtime":"4"}','submit');
 assert (select count(*) from ppm_movements)=0;
 perform pg_temp.pp(x,'approve');
 begin perform pg_temp.pp(x,'approve'); raise exception 'unexpected success';
 exception when raise_exception then assert sqlerrm='stale'; end;
 perform pg_temp.pp('{"kind":"transport","ref":"TR-1","rate":"500000","quantity":"1"}');
 x:=pg_temp.pp('{"kind":"material","ref":"M-1","inventory":"Issue 1","valuation":"FIFO","rate":"100000","quantity":"10"}');
 perform pg_temp.pp(jsonb_build_object('kind','material_return','original',x->'id','ref','MR-1','quantity','2'));
 perform pg_temp.pp('{"kind":"subcontract","ref":"SC-1","rate":"400000","quantity":"1"}');
 perform pg_temp.pp('{"kind":"forecast","ref":"Jan ETC","amount":"3800000","revision":0}');

 perform pg_temp.pj_approve(pg_temp.pj_devices('execute','INST',1,6));
 perform pg_temp.pj_approve(pg_temp.pj_devices('accept','QA',1,4));
 perform pg_temp.pp(pg_temp.trade_policy('{"tax":0,"retain":0}'));
 perform pg_temp.pp(jsonb_build_object('kind','invoice','line',current_setting('demo.line'),'ref','REV','amount','4000000'));
 select item into strict f from jsonb_array_elements(pg_temp.view_()->'portfolio') item where item->>'task_id'=current_setting('demo.node');
 assert f @> '{"profit":800000,"margin":20,"eac":7000000,"forecast_variance":500000,"available":4300000,
  "actual":3200000,"ev":3000000,"pv":3750000,"cv":-200000,"sv":-750000}',f;
end $$;
rollback to clean;
insert into public.employees(id,company_id,user_id,name,email,role) values
(gen_random_uuid(),current_setting('demo.company')::uuid,'00000000-0000-0000-0000-000000000002','PPM Manager','ppm@example.test','manager');
do $$
declare c uuid:=current_setting('demo.company')::uuid; b jsonb; x jsonb; z jsonb; v jsonb;
begin
 assert not has_table_privilege('authenticated','agronova_private.ppm_events','select');
 assert not has_function_privilege('authenticated','agronova_private.ppm_execute(agronova_private.ppm_events)','execute');
 b:='{"kind":"budget","ref":"Base","revision":0,"amount":"1000000","control":"block"}';
 perform pg_temp.pp(b);
 perform pg_temp.bad(b||'{"ref":"B2"}','stale');
 perform pg_temp.pp(jsonb_build_object('kind','budget_transfer','ref','move','target',current_setting('demo.t2'),
   'amount','400000','revision',1,'target_revision',0,'reason','Move work'));
 assert (select sum(budget) from ppm_funds)=1000000;
 assert (select baseline from ppm_funds where task_id=current_setting('demo.node')::uuid)=1000000;
 perform pg_temp.bad('{"kind":"transport","ref":"locked","day":"2026-02-01"}','period_closed');
 v:=jsonb_build_object('kind','ap','ref','missing','day','2026-01-01');
 x:=jsonb_build_array(b||jsonb_build_object('day','2026-01-01','ref','Work','category','Labor','task',current_setting('demo.node')),v);
 z:=public.projects_ppm(c,'ppm_preview',jsonb_build_object('request_key','test','rows',x));
 assert z#>>'{rows,1,error}'='stale',z;
 perform pg_temp.bad(x,'stale');
 assert not exists(select from ppm_events where ref='Work');
 perform pg_temp.pp('{"kind":"rate","ref":"secret","resource":"Employee","type":"labor","rate":"14000","overtime":"2"}');
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
 perform pg_temp.bad(b,'access_denied');
 assert not exists(select from jsonb_array_elements(pg_temp.view_()->'events') f where f->>'ref'='secret');
end $$;
rollback to clean;
insert into ppm_features select current_setting('demo.company')::uuid,'methods','Synthetic only';
do $$
declare c uuid:=current_setting('demo.company')::uuid; l contract_lines; b jsonb; x jsonb;
begin
 select * into strict l from contract_lines where id=current_setting('demo.line')::uuid;
 b:=jsonb_build_object('kind','policy','feature','methods','line',l.id,'ref','M1','reason','Synthetic','billing','spent','revenue','complete');
 perform pg_temp.pp(b);
 begin perform ppm_target(c,l,'2026-01-12','billing',0,l.amount); raise exception 'unexpected success';
 exception when raise_exception then assert sqlerrm='ppm_denominator'; end;
 perform pg_temp.pp('{"kind":"budget","ref":"Base","amount":"2500000","revision":0}');
 x:=pg_temp.pp(pg_temp.inv('MAT','1000000')||jsonb_build_object('billable',true,'splits',
  jsonb_build_array(jsonb_build_object('task',current_setting('demo.node'),'amount','1000000'))));
 perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,6));
 assert ppm_target(c,l,'2026-01-12','billing',0,l.amount)=4000000;
 assert ppm_target(c,l,'2026-01-12','revenue',0,l.amount)=6000000;
 perform pg_temp.pp(b||'{"ref":"M2","billing":"plus","markup":15,"revenue":"reimbursable","day":"2026-01-11"}');
 assert ppm_target(c,l,'2026-01-12','billing',0,l.amount)=1150000;
 assert ppm_target(c,l,'2026-01-12','revenue',0,l.amount)=1000000;
 assert ppm_target(c,l,'2026-01-12','billing',0,500000)=500000;
 perform pg_temp.pp(jsonb_build_object('kind','transfer','ref','Move','task',current_setting('demo.t2'),'original',x->'id','reason','Wrong task'));
 assert (select sum(amount) from ppm_movements)=1000000;
 assert (select sum(amount) from ppm_movements where task_id=current_setting('demo.t2')::uuid)=1000000;
 assert (select count(*) from finance_journals)=1;
 assert not exists(select from ppm_reconcile where difference<>0),(select jsonb_agg(to_jsonb(r)) from ppm_reconcile r);
end $$;
rollback to clean;
do $$
declare x jsonb; r jsonb; po jsonb; f jsonb; inv jsonb;
begin
 perform pg_temp.pp('{"kind":"budget","ref":"B","amount":"9000","revision":0}');
 x:=pg_temp.pp('{"kind":"reserve","ref":"PR","description":"Repair","expense":["01","01","500000","010","0001","00","00"],"units":"10","price":"1000"}');
 assert x#>>'{result,warning}'='ppm_funds';
 po:=pg_temp.pp(jsonb_build_object('kind','order','ref','PO','original',x->'id','item_version',1,
  'supplier','Test','offset','["01","01","210102","010","0001","00","00"]'::jsonb));
 r:=pg_temp.pp(jsonb_build_object('kind','receive','ref','RA','original',po->'id','item_version',1,'units','3'));
 perform pg_temp.pp(jsonb_build_object('kind','return','ref','RT','original',r->'id','item_version',1,'reason','Defect'));
 inv:=pg_temp.inv('AFTER-RETURN','3000','210102')||jsonb_build_object('receipt',r->'id');
 perform pg_temp.bad(inv,'ppm_match');
 r:=pg_temp.pp(jsonb_build_object('kind','receive','ref','RB','original',po->'id','item_version',2,'units','7'));
 inv:=pg_temp.inv('VAR','7300','210102')||jsonb_build_object('receipt',r->'id');
 x:=pg_temp.pp(inv);
 assert x#>>'{result,amount}'='300',x;
 f:=pg_temp.view_()#>'{funds,0}';
 assert f->>'actual'='7300' and f->>'available'='1700' and f->>'committed'='0',f;
 assert not exists(select from ppm_reconcile where difference<>0);
end $$;
rollback to clean;
do $$
declare x jsonb; p jsonb; s jsonb;
begin
 perform pg_temp.pp('{"day":"2026-01-01","kind":"type","type":"labor","ref":"Time","category":"Direct",
 "end":"2026-12-31","chargeable":true,"billable":true,"uom":"hours","offset_type":"Liability",
 "expense":["01","01","500000","010","0001","00","00"],"offset":["01","01","210102","010","0001","00","00"]}');
 perform pg_temp.pp('{"day":"2026-01-01","kind":"rate","ref":"Rate","type":"labor","resource":"Tech","rate":"101","overtime":"1.5"}');
 x:=pg_temp.pp('{"kind":"labor","ref":"TS","resource":"Tech","quantity":"1.5"}');
 assert x#>>'{result,amount}'='152',x;
 p:=jsonb_build_object('kind','payroll','ref','PAY','original',x->'id','amount','160','reason','Payroll difference');
 s:=pg_temp.pp(p);
 assert s#>>'{result,amount}'='8' and (select sum(amount) from ppm_movements)=160,s;
 perform pg_temp.bad(p||'{"ref":"pay-again"}','ppm_locked');
end $$;
rollback to clean;
rollback;
