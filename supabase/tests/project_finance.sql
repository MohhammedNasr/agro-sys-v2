begin;
\ir project_fixture.sql
insert into public.employees(id,company_id,user_id,name,email,role) values
  (gen_random_uuid(),current_setting('demo.company')::uuid,'00000000-0000-0000-0000-000000000002','Manager','manager@example.test','manager');

create function pg_temp.pf(a text,b jsonb default '{}') returns jsonb language sql as $$
  select public.projects_finance(current_setting('demo.company')::uuid,'pf_'||a,
    jsonb_build_object('project_id',current_setting('demo.project'),'line_id',current_setting('demo.line'),
      'request_key',gen_random_uuid())||b)
$$;
create function pg_temp.must_fail(a text,b jsonb,msg text) returns void language plpgsql as $$
begin
  perform pg_temp.pf(a,b);
  raise exception 'Unexpected success for %',a;
exception when raise_exception then assert sqlerrm=msg,sqlerrm||' expected '||msg;
end $$;
create function pg_temp.policy(patch jsonb default '{}') returns jsonb language sql as $$
  select '{"effective":"2026-01-01","billing":"signed","formula":"percent","repeat":"once","percent":"100",
    "revenue":"deferred","evidence":"accept","currency":"EGP","policy":"TEST ONLY",
    "revenueAccount":["01","01","400000","010","0001","00","00"],
    "deferredAccount":["01","01","210101","010","0001","00","00"],
    "assetAccount":["01","01","100001","010","0001","00","00"]}'::jsonb ||
    jsonb_build_object('accountant_id',current_setting('demo.admin'),'reviewer_id',current_setting('demo.admin'))||patch
$$;
create function pg_temp.activate(patch jsonb default '{}') returns jsonb language sql as $$
  select pg_temp.pf('rule_approve',pg_temp.pf('rule_save',jsonb_build_object('rule',pg_temp.policy(patch))))
$$;
create function pg_temp.sign_line() returns void language sql as $$
  select pg_temp.pj_approve(jsonb_build_object('line_id',current_setting('demo.line'),'kind','signed',
    'day','2026-01-02','reference','Signature','evidence','Test signature'))
$$;
create function pg_temp.pending(k text) returns jsonb language sql as $$
  select x from jsonb_array_elements(pg_temp.pf('load')->'proposals') x
    where x->>'kind'=k and x->>'state' in ('reserved','review') order by x->>'created_at' limit 1
$$;
create function pg_temp.args(x jsonb,num text) returns jsonb language sql as $$
  select jsonb_build_object('id',x->'id','version',x->'version','number',num,
    'description','Sample '||num,'day',x->>'day','allocations',
    coalesce((select jsonb_agg(a-'number'-'available' order by n)
      from jsonb_array_elements(x->'allocations') with ordinality s(a,n)),'[]'))
$$;
create function pg_temp.convert(k text,num text,expected bigint,post_ boolean default true) returns jsonb language plpgsql as $$
declare x jsonb:=pg_temp.pending(k); args jsonb; result jsonb; doc jsonb;
begin
  assert x is not null,'missing '||k;
  assert (x->>'amount')::bigint=expected,x;
  assert pg_temp.pf('review',jsonb_build_object('id',x->'id'))=x;
  args:=pg_temp.args(x,num)||jsonb_build_object('request_key',gen_random_uuid());
  result:=pg_temp.pf('execute',args);
  assert pg_temp.pf('execute',args)=result;
  perform pg_temp.must_fail('execute',args||'{"number":"different"}'::jsonb,'pf_key');
  if k in ('invoice','settlement') then
    assert result->>'state'='draft' and result#>>'{documents,0,journal_id}' is null;
    result:=pg_temp.pf('complete',result);
  end if;
  assert result->>'state'='complete';
  if post_ then
    for doc in select * from jsonb_array_elements(result->'documents') loop
      perform pg_temp.pf('post',jsonb_build_object('journal_id',doc->'journal_id'));
    end loop;
  end if;
  return result;
end $$;
set local role authenticated;
savepoint clean;

-- Same-date replacement must be explicit. Recalculate open reservations
-- without changing prior snapshots or allowing an issued document to move.
do $$
declare old_ jsonb; newer jsonb; held jsonb; changed jsonb; args jsonb; result jsonb; report jsonb;
begin
  old_:=pg_temp.activate();
  perform pg_temp.sign_line();
  held:=pg_temp.pending('invoice');
  newer:=pg_temp.pf('rule_save',jsonb_build_object('rule',pg_temp.policy('{"percent":"75","policy":"Corrected"}')));
  perform pg_temp.must_fail('rule_approve',newer,'pf_overlap');
  args:=newer||jsonb_build_object('override_id',old_->'id','override_reason','Correct percentage',
    'pending',jsonb_build_object(held->>'id',held->'version'),'request_key',gen_random_uuid());
  perform pg_temp.must_fail('rule_approve',args||'{"pending":{}}','pf_stale');
  perform pg_temp.must_fail('rule_approve',args||'{"override_reason":"  "}','pf_override_reason');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
  perform pg_temp.must_fail('rule_approve',args,'access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
  assert pg_temp.pending('invoice')=held;
  result:=pg_temp.pf('rule_approve',args);
  assert pg_temp.pf('rule_approve',args)=result;
  report:=pg_temp.pf('load');
  assert report#>>'{rules,0,state}'='approved' and report#>>'{rules,1,state}'='superseded';
  assert report#>'{rules,1,superseded_by}'=newer->'id' and report#>>'{rules,1,override_reason}'='Correct percentage';
  assert report#>>'{rules,1,rule,percent}'='100' and report#>>'{rules,0,rule,percent}'='75';
  assert jsonb_array_length(report->'proposals')=2 and report->'links'='[]'::jsonb;
  changed:=pg_temp.pending('invoice');
  assert changed->>'amount'='7500000' and changed->'rule_id'=newer->'id';
  perform pg_temp.must_fail('execute',pg_temp.args(held,'STALE'),'pf_stale');
  result:=pg_temp.pf('execute',pg_temp.args(changed,'INV-01'));
  args:=pg_temp.pf('rule_save',jsonb_build_object('rule',pg_temp.policy()))
    ||jsonb_build_object('override_id',newer->'id','override_reason','No change','pending','{}'::jsonb);
  perform pg_temp.must_fail('rule_approve',args,'pf_overlap');
  perform pg_temp.pf('complete',result);
  perform pg_temp.must_fail('rule_approve',args,'pf_overlap');
  assert pg_temp.pf('load')#>>'{summary,0,billed}'='7500000';
end $$;
rollback to clean;

-- 05-07,10. From an unsigned contract to three distinct recognitions.
do $$
declare r jsonb; x jsonb; y jsonb; z jsonb; invoice jsonb; result jsonb; row_ jsonb; saved jsonb;
begin
  assert (pg_temp.pf('load')->'links')='[]'::jsonb;
  perform pg_temp.sign_line();
  assert pg_temp.pending('invoice') is null;
  r:=jsonb_build_object('rule',pg_temp.policy(),'day','2026-01-02');
  x:=pg_temp.pf('preview',r);
  assert x#>>'{billing,amount}'='10000000' and x#>>'{revenue,amount}'='0',x;
  assert x#>>'{billing,lines,0,dr}'=x#>>'{billing,lines,1,cr}';
  assert x#>>'{billing,lines,0,codes,4}'='0000' and x#>>'{billing,lines,1,codes,4}'='0001';
  assert (pg_temp.pf('load')->'proposals')='[]'::jsonb;
  saved:=pg_temp.activate();
  perform pg_temp.must_fail('rule_approve',pg_temp.pf('rule_save',r),'pf_overlap');
  x:=pg_temp.pf('evaluate','{"day":"2026-01-02"}');
  assert x#>>'{billing,amount}'='10000000';
  y:=pg_temp.pf('evaluate','{"day":"2026-01-02"}');
  assert y#>>'{billing,amount}'='0' and y#>>'{billing,reserved}'='10000000';
  z:=pg_temp.pending('invoice');
  perform pg_temp.pf('cancel',jsonb_build_object('id',z->'id','version',1,'reason','retry'));
  perform pg_temp.pf('evaluate','{"day":"2026-01-02"}');
  z:=pg_temp.pending('invoice');
  result:=pg_temp.pf('execute',pg_temp.args(z,'INV-1'));
  select t into strict x from jsonb_array_elements(
    public.finance_ar(current_setting('demo.company')::uuid,'ar_documents','{}')) t
    where t->'id'=result#>'{documents,0,id}';
  assert x#>>'{body,number}'='INV-1' and x->>'journal_id' is null;
  assert x->'project_origin' @> '{"project_code":"P1","project_name":"Irrigation","line_code":"L1","line_name":"Installation"}'
    and x#>>'{project_origin,contract}' is not null,x;
  row_:=pg_temp.pf('load')#>'{summary,0}';
  assert row_->>'billed'='0' and row_->>'posted_billing'='0' and row_->>'receivable'='0',row_;
  begin
    perform public.finance_ar(current_setting('demo.company')::uuid,'ar_complete',result#>'{documents,0}');
    raise exception 'unprotected project draft';
  exception when raise_exception then assert sqlerrm='pf_locked',sqlerrm; end;
  invoice:=pg_temp.pf('complete',result);
  assert public.finance_ar(current_setting('demo.company')::uuid,'ar_documents','{}')#>'{0,project_origin}'
    = x->'project_origin';
  row_:=pg_temp.pf('load')#>'{summary,0}';
  assert row_->>'billed'='10000000' and row_->>'posted_billing'='0' and row_->>'receivable'='10000000',row_;
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E1',1,6));
  assert pg_temp.pending('recognition') is null;
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A1',1,4));
  x:=pg_temp.pending('recognition');
  perform pg_temp.must_fail('execute',pg_temp.args(x,'Bad')||'{"allocations":[]}'::jsonb,'pf_allocation');
  result:=pg_temp.convert('recognition','REC-1',4000000,false);
  row_:=pg_temp.pf('load')#>'{summary,0}';
  assert row_->>'posted_revenue'='0' and row_->>'recognized'='4000000' and row_->>'deferred'='6000000',row_;
  perform pg_temp.must_fail('post',result#>'{documents,0}','ar_parent');
  perform pg_temp.pf('post',invoice#>'{documents,0}');
  perform pg_temp.pf('post',result#>'{documents,0}');
  if to_regprocedure('public.projects_ppm(uuid,text,jsonb)') is not null then
    x:=public.projects_ppm(current_setting('demo.company')::uuid,'ppm_load','{"day":"2026-01-31"}');
    assert jsonb_array_length(x->'devices_cost')=4,x->'devices_cost';
    assert x#>>'{devices_cost,0,recognized}'='1000000',x->'devices_cost';
    assert x#>>'{contracts_cost,0,recognized}'='4000000',x->'contracts_cost';
  end if;
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E2',7,10));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A2',5,7));
  perform pg_temp.convert('recognition','REC-2',3000000);
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A3',8,10));
  perform pg_temp.convert('recognition','REC-3',3000000);
  perform pg_temp.pf('evaluate','{"day":"2026-01-12"}');
  x:=pg_temp.pf('load','{"period":"2026-01"}');
  row_:=x#>'{summary,0}';
  assert jsonb_array_length(x->'links')=4 and pg_temp.pending('recognition') is null;
  assert row_->>'posted_revenue'='10000000' and row_->>'deferred'='0' and row_->>'posted_billing'='10000000',row_;
  assert row_->>'receivable'='10000000';
  assert pg_temp.pf('load','{"period":"2025-12"}')#>>'{summary,0,billed}'='0';
end $$;
reset role;
do $$ begin
  assert not has_function_privilege('authenticated','agronova_private.ar_invoice_project(uuid,bigint)','execute');
  assert (select count(*) from agronova_private.ar_documents)=4;
  assert (select count(*) from agronova_private.finance_journals where status='final')=4;
  assert (select sum((v->>'cr')::bigint-(v->>'dr')::bigint) from agronova_private.finance_journals j
    cross join lateral jsonb_array_elements(j.document->'lines') v where v#>>'{codes,2}'='400000')=10000000;
end $$;
rollback to clean;

-- 08. Simultaneous recognition on acceptance uses the invoice journal only.
do $$ declare x jsonb;
begin
  perform pg_temp.activate('{"billing":"accept","formula":"units","repeat":"unit","revenue":"immediate"}');
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E1',1,6));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A1',1,4));
  perform pg_temp.convert('invoice','I',4000000);
  x:=pg_temp.pf('load');
  assert jsonb_array_length(x->'links')=1 and x#>>'{summary,0,posted_revenue}'='4000000'
    and x#>>'{summary,0,deferred}'='0',x;
end $$;
rollback to clean;

-- 09. Manual recognition in AR after project review changes the available balance.
do $$ declare i jsonb; x jsonb; y jsonb; c uuid:=current_setting('demo.company')::uuid;
begin
  perform pg_temp.activate();
  perform pg_temp.sign_line();
  i:=pg_temp.convert('invoice','INV',10000000);
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,6));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,4));
  x:=pg_temp.pending('recognition');
  y:=public.finance_ar(c,'ar_recognize',i#>'{documents,0}'||'{"body":{"day":"2026-01-10","amount":"1000000","description":"Manual","number":"manual"}}'::jsonb);
  perform pg_temp.must_fail('execute',pg_temp.args(x,'STALE'),'pf_stale');
  perform pg_temp.pf('cancel',jsonb_build_object('id',x->'id','version',1,'reason','Recalculate'));
  perform pg_temp.pf('evaluate','{"day":"2026-01-10"}');
  perform pg_temp.convert('recognition','REC',3000000);
  x:=pg_temp.pf('load')#>'{summary,0}';
  assert x->>'recognized'='4000000' and x->>'deferred'='6000000' and x->>'posted_revenue'='3000000',x;
end $$;
rollback to clean;

-- 10/11. Closed period retains draft, no direct project access, wrong accounts.
do $$ declare x jsonb; r jsonb;
begin
  r:=pg_temp.policy();
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',jsonb_set(r,'{revenueAccount,2}','"100000"')),'ar_account');
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',jsonb_set(r,'{revenueAccount,4}','"0000"')),'pf_account');
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',jsonb_set(r,'{revenueAccount,0}','"02"')),'ar_account');
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',r||'{"tax":true}'::jsonb),'pf_unsupported');
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',r||'{"currency":"USD"}'::jsonb),'pf_unsupported');
  perform pg_temp.must_fail('load',jsonb_build_object('project_id',gen_random_uuid()),'pf_scope');
  perform pg_temp.activate();
  perform pg_temp.sign_line();
  x:=pg_temp.pending('invoice');
  perform pg_temp.must_fail('evaluate','{"day":"2025-12-31"}','pf_cutover');
  x:=pg_temp.pf('execute',pg_temp.args(x,'FEB')||'{"day":"2026-02-01"}'::jsonb);
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
  perform pg_temp.must_fail('complete',x,'access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
  perform pg_temp.must_fail('load','{}','access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
  x:=pg_temp.pf('complete',x);
  perform pg_temp.must_fail('post',x#>'{documents,0}','period_closed');
  assert pg_temp.pf('load')#>>'{summary,0,posted_billing}'='0';
  perform public.finance_periods(current_setting('demo.company')::uuid,'period_open','{"module":"AR","month":"2026-02"}');
  perform pg_temp.pf('post',x#>'{documents,0}');
end $$;
rollback to clean;
reset role;
create function pg_temp.activate_config(company uuid, input jsonb) returns void
language plpgsql as $$
declare
  token jsonb;
  revision int;
begin
  revision:=(public.finance_draft(company,'draft_load')->>'revision')::int;
  token:=jsonb_build_object('base',input->'version','draft',jsonb_build_object('sheets',input->'setup'));
  perform public.finance_draft(company,'draft_save',token||jsonb_build_object('revision',revision));
  perform public.finance_draft(company,'draft_approve',token||jsonb_build_object('revision',revision+1,'setup',input->'setup'));
  perform public.finance_draft(company,'draft_activate',(token-'draft')||jsonb_build_object('revision',revision+2));
end $$;
savepoint config_test;
select pg_temp.activate_config(company_id,jsonb_build_object('version',revision,'setup',
  jsonb_set(config,'{disabled}','{"2:400000":true}'))) from agronova_private.finance_setup;
set local role authenticated;
select pg_temp.must_fail('rule_save',jsonb_build_object('rule',pg_temp.policy()),'disabled_segment');
rollback to config_test;
select pg_temp.activate_config(company_id,jsonb_build_object('version',revision,'setup',
  jsonb_set(jsonb_set(config,'{hierarchy,2,410000}','{"type":"Parent","account":"Revenue","name":"All income","parent":""}'),
  '{hierarchy,2,400000,parent}','"410000"'))) from agronova_private.finance_setup;
set local role authenticated;
select pg_temp.must_fail('rule_save',jsonb_build_object('rule',jsonb_set(pg_temp.policy(),'{revenueAccount,2}','"410000"')),'pf_account');
rollback to clean;

-- 12. Changing a policy does not edit an old document. Negative deltas
-- are review tickets even when the reversal is subsequently reviewed.
do $$ declare original jsonb; ev jsonb; x jsonb; y jsonb;
begin
  perform pg_temp.activate();
  perform pg_temp.sign_line();
  perform pg_temp.convert('invoice','OLD',10000000);
  original:=pg_temp.pf('load')#>'{links,0}';
  perform pg_temp.activate('{"effective":"2026-01-04","policy":"second approval"}');
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,6));
  ev:=pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,4));
  perform pg_temp.convert('recognition','R',4000000);
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','ADJ',4,4,'2026-01-11')||
    jsonb_build_object('correction_of',ev->'id','reason','Inspection rejected'));
  x:=pg_temp.pending('correction');
  assert x->>'amount'='1000000' and x->>'path'='revenue',x;
  perform pg_temp.must_fail('execute',pg_temp.args(x,'BAD'),'pf_locked');
  perform pg_temp.pf('correct',jsonb_build_object('id',x->'id','version',1,'reason','Request accounting adjustment'));
  perform pg_temp.pf('evaluate','{"day":"2026-01-12"}');
  y:=pg_temp.pf('load');
  assert jsonb_array_length(y->'links')=2 and y#>'{links,1}'=original and y#>>'{summary,0,posted_revenue}'='4000000';
  assert pg_temp.pending('correction') is null;
end $$;
rollback to clean;

-- 04,13,14. Two commercial lines in one contract. Time passing alone
-- generates no service revenue. Rounding is cumulative, in minor units.
do $$ declare
  c uuid:=current_setting('demo.company')::uuid; emp uuid:=current_setting('demo.admin')::uuid;
  k uuid:=gen_random_uuid(); p jsonb; h jsonb; q jsonb; task jsonb; e jsonb; args jsonb; x jsonb; idx int;
begin
  p:=pg_temp.pj('project_create',jsonb_build_object('code','S','name','Service','unit','BU1','segment','0001',
    'manager_id',emp,'accountant_id',emp,'start_date','2026-01-01','end_date','2026-12-31','cutover','2026-01-01'));
  perform set_config('demo.project',p->>'id',true);
  perform public.create_contract(k,c,'K2','Services','Test Customer','installation','active','Scope',null,null);
  perform pg_temp.pj('link_contract',jsonb_build_object('contract_id',k,'customer_id',current_setting('demo.customer'),
    'site','HQ','total','2010000'));
  h:=pg_temp.pj('line_create',jsonb_build_object('contract_id',k,'code','H','name','Hours','uom','hour',
    'quantity','40','price','50000','obligation','OH'));
  q:=pg_temp.pj('line_create',jsonb_build_object('contract_id',k,'code','P','name','Service','uom','period',
    'quantity','1','price','10000','obligation','OP'));
  args:=jsonb_build_object('owner_id',emp,'start_date','2026-01-01','end_date','2026-12-31','weight','50','kind','task');
  task:=pg_temp.pj('node_create',args||jsonb_build_object('name','Time','line_id',h->'id','method','hours','target','40'));
  perform pg_temp.pj('node_create',args||jsonb_build_object('name','Period','line_id',q->'id','method','timeline','target','3'));
  perform pg_temp.pj('plan_approve');
  perform set_config('demo.line',h->>'id',true);
  perform pg_temp.activate('{"billing":"execute","formula":"units","repeat":"unit","revenue":"immediate","evidence":"execute"}');
  e:=jsonb_build_object('node_id',task->'id','quantity','12','kind','execute','day','2026-01-06','reference','HR','evidence','Timesheet');
  perform pg_temp.pj('event_submit',pg_temp.pj('event_save',e||'{"reference":"NotApproved"}'::jsonb));
  assert pg_temp.pf('preview','{"day":"2026-01-07"}')#>>'{billing,amount}'='0';
  perform pg_temp.pj_approve(e);
  assert (pg_temp.pj('load')#>>'{lines,0,executed_pct}')::numeric=30;
  perform pg_temp.convert('invoice','HRS',600000);
  perform set_config('demo.line',q->>'id',true);
  perform pg_temp.activate('{"billing":"period","repeat":"period","periods":"3","evidence":"period"}');
  for idx in 1..3 loop
    args:=jsonb_build_object('day',make_date(2026,idx,15));
    x:=pg_temp.pf('evaluate',args);
    assert x#>>'{revenue,amount}'='0';
    assert pg_temp.pf('evaluate',args)#>>'{billing,amount}'='0';
    perform pg_temp.convert('invoice','Month'||idx,case idx when 2 then 3334 else 3333 end,false);
  end loop;
  x:=pg_temp.pf('load');
  assert x#>>'{summary,1,billed}'='10000' and x#>>'{summary,1,recognized}'='0' and
    x#>>'{summary,0,posted_revenue}'='600000',x;
  assert pg_temp.pf('load','{"period":"2026-02"}')#>>'{summary,1,billed}'='6667';
end $$;
rollback to clean;

-- 15. No real activation. The special policy is enabled only inside
-- this rollback scope, including the individual AR journal post guard.
do $$ declare patch jsonb:='{"revenue":"asset","evidence":"execute","billing":"accept","formula":"units","repeat":"unit"}';
  x jsonb; y jsonb; z jsonb; row_ jsonb;
begin
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',pg_temp.policy(patch)),'pf_asset');
  perform set_config('agronova.project_assets','sandbox',true);
  perform pg_temp.activate(patch);
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,3));
  x:=pg_temp.convert('asset','ASSET',3000000,false);
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,2));
  y:=pg_temp.convert('settlement','SET-1',2000000,false);
  perform pg_temp.must_fail('post',y#>'{documents,0}','pf_prerequisite');
  perform pg_temp.pf('post',x#>'{documents,0}');
  perform pg_temp.pf('post',y#>'{documents,0}');
  assert pg_temp.pf('load')#>>'{summary,0,asset}'='1000000';
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','B',3,3));
  z:=pg_temp.pending('settlement');
  perform pg_temp.must_fail('execute',pg_temp.args(z,'SET-1'),'duplicate_reference');
  assert pg_temp.pending('settlement')=z;
  perform pg_temp.convert('settlement','SET-2',1000000);
  x:=pg_temp.pf('load'); row_:=x#>'{summary,0}';
  assert jsonb_array_length(x->'links')=3 and row_->>'posted_billing'='3000000' and row_->>'posted_revenue'='3000000'
    and row_->>'asset'='0' and row_->>'receivable'='3000000',row_;
end $$;
reset role;
do $$ declare a numeric; r numeric; v numeric;
begin
  select sum(net) filter(where code='100001'),sum(net) filter(where code='100000'),sum(-net) filter(where code='400000')
    into a,r,v from (select v1#>>'{codes,2}' code,(v1->>'dr')::bigint-(v1->>'cr')::bigint net
      from agronova_private.finance_journals j cross join lateral jsonb_array_elements(j.document->'lines') v1
      where j.status='final') q;
  assert a=0 and r=3000000 and v=3000000;
end $$;
rollback to clean;

-- FIFO allocation is explicit. If the second document number conflicts,
-- rollback the first document, its journal and all applications together.
do $$ declare x jsonb; y jsonb;
begin
  perform pg_temp.activate('{"effective":"2026-01-12","billing":"period","formula":"fixed",
    "repeat":"period","fixed":"3000000","periods":"3"}');
  perform pg_temp.pf('evaluate','{"day":"2026-01-12"}');
  perform pg_temp.convert('invoice','ONE',3000000);
  assert pg_temp.pf('evaluate','{"day":"2026-02-11"}')#>>'{billing,amount}'='0';
  perform pg_temp.pf('evaluate','{"day":"2026-02-12"}');
  perform pg_temp.convert('invoice','DUP-2',3000000,false);
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,4,'2026-02-13'));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,4,'2026-02-14'));
  x:=pg_temp.pending('recognition');
  assert x#>>'{allocations,0,amount}'='3000000' and x#>>'{allocations,1,amount}'='1000000',x;
  perform pg_temp.must_fail('execute',pg_temp.args(x,'DUP'),'duplicate_reference');
  assert jsonb_array_length(pg_temp.pf('load')->'links')=2;
  assert pg_temp.pf('load')#>>'{summary,0,deferred}'='6000000';
  y:=pg_temp.convert('recognition','SPLIT',4000000,false);
  assert jsonb_array_length(y->'documents')=2 and pg_temp.pf('load')#>>'{summary,0,deferred}'='2000000';
end $$;
rollback to clean;

-- 16. Only explicit, whole, reviewed opening documents. No reissue.
do $$ declare c uuid:=current_setting('demo.company')::uuid; x jsonb; i jsonb; patch jsonb; y jsonb;
begin
  i:=public.finance_ar(c,'ar_save',jsonb_build_object('customer_id',current_setting('demo.customer'),
    'customer_version',1,'body','{"kind":"invoice","number":"Prior","day":"2025-12-01","due":"2025-12-31",
    "description":"Unallocated opening item","site":"HQ","amount":"10000000","condition":"Prior contract",
    "account":["01","01","400000","010","0001","00","00"],"deferred":["01","01","210101","010","0001","00","00"]}'::jsonb));
  i:=public.finance_ar(c,'ar_complete',i);
  x:=pg_temp.pf('load');
  assert x#>>'{opening,0,required}'='true' and jsonb_array_length(x->'links')=0;
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',pg_temp.policy()),'pf_opening');
  patch:=jsonb_build_object('openingReview','Opening list #1','openingDocs',jsonb_build_array(i->'id'));
  perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',pg_temp.policy(patch||'{"openingDocs":[-1]}'::jsonb)),'pf_opening');
  perform pg_temp.activate(patch);
  assert public.finance_ar(c,'ar_documents','{}')#>'{0,project_origin}'='null'::jsonb;
  perform pg_temp.sign_line();
  x:=pg_temp.pf('load');
  assert jsonb_array_length(x->'links')=1 and x#>'{links,0,doc_id}'=i->'id'
    and x#>>'{summary,0,billed}'='10000000' and pg_temp.pending('invoice') is null;
  y:=pg_temp.pf('preview','{"day":"2026-01-10"}');
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,6));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,4));
  perform pg_temp.must_fail('evaluate',jsonb_build_object('day','2026-01-10','preview',y),'pf_stale');
  perform pg_temp.convert('recognition','Prior-REC',4000000,false);
  assert pg_temp.pf('load')#>>'{summary,0,deferred}'='6000000';
end $$;
rollback to clean;
-- Independent authorisation, without the sandbox flag. Database release
-- plus a policy signed by another administrator are both required.
reset role;
insert into agronova_private.ppm_features values(current_setting('demo.company')::uuid,'asset','Local test only');
update public.employees set role='admin' where company_id=current_setting('demo.company')::uuid
 and user_id='00000000-0000-0000-0000-000000000002';
set local role authenticated;
do $$
declare patch jsonb:='{"revenue":"asset","evidence":"execute","billing":"accept","formula":"units","repeat":"unit"}';
 c uuid:=current_setting('demo.company')::uuid; args jsonb; x jsonb;
begin
 assert current_setting('agronova.project_assets',true) is distinct from 'sandbox';
 perform pg_temp.must_fail('rule_save',jsonb_build_object('rule',pg_temp.policy(patch)),'pf_asset');
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
 args:=jsonb_build_object('request_key','independent','rows',jsonb_build_array(jsonb_build_object('kind','policy',
  'ref','REV-AUTH','day','2026-01-01','reason','Synthetic customer approval','feature','asset',
  'line',current_setting('demo.line'),'reviewer',current_setting('demo.admin'))));
 perform public.projects_ppm(c,'ppm_apply',args);
 x:=pg_temp.pf('rule_save',jsonb_build_object('rule',pg_temp.policy(patch)));
 perform pg_temp.must_fail('rule_approve',x,'access_denied');
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
 perform pg_temp.pf('rule_approve',x);
 perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,3));
 perform pg_temp.convert('asset','ACCRUE',3000000);
 perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,2));
 perform pg_temp.convert('settlement','SETTLE1',2000000);
 perform pg_temp.pj_approve(pg_temp.pj_devices('accept','B',3,3));
 perform pg_temp.convert('settlement','SETTLE2',1000000);
 x:=public.projects_ppm(c,'ppm_load','{"day":"2026-01-31"}')#>'{funding,0}';
 assert x @> '{"recognized":3000000,"unbilled":0,"billed":3000000,"deferred":0}',x;
end $$;
rollback to clean;
reset role;
insert into agronova_private.ppm_features values(current_setting('demo.company')::uuid,'methods','Rate-based exercise');
set local role authenticated;
do $$
declare c uuid:=current_setting('demo.company')::uuid; t uuid:=current_setting('demo.node')::uuid; x jsonb;
begin
 perform public.projects_ppm(c,'ppm_apply',jsonb_build_object('request_key','rates','rows',jsonb_build_array(
   jsonb_build_object('day','2026-01-01','kind','policy','ref','Policy','feature','methods','billing','rate','revenue','reimbursable',
    'billing_rate','15000','line',current_setting('demo.line'),'reason','Contract hours'),
   jsonb_build_object('task',t)||'{"day":"2026-01-01","kind":"type","type":"labor","ref":"Time","category":"Direct",
    "end":"2026-12-31","chargeable":true,"billable":true,"uom":"hours","offset_type":"Liability",
    "expense":["01","01","500000","010","0001","00","00"],"offset":["01","01","210102","010","0001","00","00"]}'::jsonb,
   jsonb_build_object('task',t)||'{"day":"2026-01-01","kind":"rate","ref":"Rate","type":"labor","resource":"Tech","rate":"10000","overtime":"2"}'::jsonb,
   jsonb_build_object('task',t)||'{"day":"2026-01-05","kind":"labor","ref":"TS","resource":"Tech","quantity":"8"}'::jsonb)));
 perform pg_temp.sign_line();
 perform pg_temp.activate();
 x:=pg_temp.pf('evaluate','{"day":"2026-01-05"}');
 assert x#>>'{billing,amount}'='120000',x;
 x:=pg_temp.pf('evaluate','{"day":"2026-01-05"}');
 assert x#>>'{billing,reserved}'='120000' and x#>>'{billing,amount}'='0',x;
 perform pg_temp.convert('invoice','TIME',120000);
 perform pg_temp.pf('evaluate','{"day":"2026-01-06"}');
 perform pg_temp.convert('recognition','COST',80000);
 x:=pg_temp.pf('load')#>'{summary,0}';
 assert x->>'posted_revenue'='80000' and x->>'deferred'='40000' and x->>'posted_billing'='120000',x;
end $$;
rollback;
