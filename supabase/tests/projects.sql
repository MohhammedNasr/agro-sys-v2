begin;
\ir project_fixture.sql


-- Additional evidence does not approve work. Keep test data isolated.
insert into public.employees(id,company_id,user_id,name,email,role) values
  (gen_random_uuid(),current_setting('demo.company')::uuid,'00000000-0000-0000-0000-000000000002','Manager','manager@example.test','manager');
insert into public.companies (id,name,code) values ('00000000-1111-0000-0000-000000000001','Other','POTHER');
insert into public.contracts (id,company_id,reference,title,client,kind,status,scope) values
  ('00000000-1111-0000-0000-000000000002','00000000-1111-0000-0000-000000000001','OTHER','Other','Other','installation','active','Other');
insert into agronova_private.install_documents(id,company_id,contract_id,kind,filename,mime,contents)
  values('00000000-1111-0000-0000-000000000003',current_setting('demo.company')::uuid,current_setting('demo.contract')::uuid,
    'coico','test.pdf','application/pdf','sample');
insert into agronova_private.install_document_pivots(company_id,contract_id,document_id,pivot_id)
  select company_id,contract_id,'00000000-1111-0000-0000-000000000003',id
  from agronova_private.install_pivots where contract_id=current_setting('demo.contract')::uuid and code<='D04';
update agronova_private.install_pivots set installed=false,installed_on=null where contract_id=current_setting('demo.contract')::uuid and code='D10';
set local role authenticated;

create function pg_temp.pj_fail(a text,b jsonb,expected text) returns void language plpgsql as $$
begin
  begin
    if a='approval' then perform pg_temp.pj_approve(b); else perform pg_temp.pj(a,b); end if;
  exception when raise_exception then
    if sqlerrm<>expected then raise; end if;
    return;
  end;
  raise exception 'Expected % for %',expected,a;
end $$;

do $devices$
declare
  c uuid:=current_setting('demo.company')::uuid;
  sig jsonb:=jsonb_build_object('line_id',current_setting('demo.line'),'kind','signed',
    'day','2026-01-02','reference','S1','evidence','Signed contract');
  a jsonb; b jsonb; ev jsonb; row_ jsonb; correction jsonb; w jsonb;
begin
  assert not has_function_privilege('anon','public.projects_workspace(uuid,text,jsonb)','execute');
  w:=pg_temp.pj('load');
  assert jsonb_array_length(w->'contracts')=1 and jsonb_array_length(w->'units')=10;
  assert w#>>'{customers,0,id}'=current_setting('demo.customer');
  assert w#>>'{lines,0,executed_qty}'='0' and w#>>'{lines,0,accepted_qty}'='0';
  assert w#>>'{lines,0,amount}'='10000000' and w#>>'{lines,0,signed}'='false';
  assert w#>>'{projects,0,segment}'='0001';
  perform pg_temp.pj_fail('event_save',sig||'{"day":"2025-12-31"}'::jsonb,'project_cutover');
  perform pg_temp.pj_fail('event_save',sig||'{"day":"infinity"}'::jsonb,'project_date');
  perform pg_temp.pj_approve(sig);
  perform pg_temp.pj_fail('approval',sig||'{"reference":"S2"}'::jsonb,'project_duplicate');
  assert pg_temp.pj('load','{"day":"2026-01-01"}')#>>'{lines,0,signed}'='false';
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('execute','early',1,2,'2026-01-04'),'project_device');
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('execute','missing',10,10),'project_device');
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('accept','before',1,2),'project_device');
  perform pg_temp.pj_fail('event_save',pg_temp.pj_devices('execute','bad-doc',1,6)||
    '{"document_id":"00000000-1111-0000-0000-000000000003"}'::jsonb,'project_device');

  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
  a:=pg_temp.pj_devices('execute','E1',1,6)||'{"request_key":"same-request"}'::jsonb;
  b:=pg_temp.pj('event_save',a);
  assert b=pg_temp.pj('event_save',a);
  perform pg_temp.pj_fail('event_save',a||'{"reference":"different"}'::jsonb,'project_key');
  ev:=pg_temp.pj('event_submit',b);
  assert pg_temp.pj('load')#>>'{lines,0,executed_qty}'='0';
  perform pg_temp.pj_fail('event_approve',ev,'access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
  ev:=ev||'{"request_key":"approve-six"}'::jsonb;
  a:=pg_temp.pj('event_approve',ev);
  assert pg_temp.pj('event_approve',ev)=a;
  perform pg_temp.pj_fail('event_approve',ev-'request_key','stale');
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('execute','another',6,7),'project_device');
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('accept','unexecuted',7,7),'project_device');
  b:=pg_temp.pj_approve(pg_temp.pj_devices('accept','A1',1,4)||
    '{"document_id":"00000000-1111-0000-0000-000000000003"}'::jsonb);
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('accept','A2',4,4),'project_device');
  perform pg_temp.pj_fail('approval',pg_temp.pj_devices('accept','A1',5,5),'project_duplicate');
  row_:=pg_temp.pj('load')#>'{lines,0}';
  assert (row_->>'executed_pct')::numeric=60 and (row_->>'accepted_pct')::numeric=40;
  assert jsonb_array_length(row_->'event_ids')=3;
  assert pg_temp.pj('load','{"day":"2026-01-09"}')#>>'{lines,0,accepted_qty}'='0';

  correction:=pg_temp.pj_devices('accept','REV1',4,4,'2026-01-11')||
    jsonb_build_object('correction_of',b->'id','reason','Duplicate evidence');
  perform pg_temp.pj_fail('event_save',correction-'reason','project_correction');
  perform pg_temp.pj_approve(correction);
  perform pg_temp.pj_fail('approval',correction||'{"reference":"REV2"}'::jsonb,'project_correction');
  assert pg_temp.pj('load')#>>'{lines,0,accepted_qty}'='3';
  assert pg_temp.pj('load','{"day":"2026-01-10"}')#>>'{lines,0,accepted_qty}'='4';
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E2',7,7,'2026-01-12'));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A3',4,7,'2026-01-12'));
  assert pg_temp.pj('load')#>>'{lines,0,accepted_qty}'='7';
  ev:=pg_temp.pj('event_submit',pg_temp.pj('event_save',pg_temp.pj_devices('execute','E3',8,9,'2026-01-13')));
  perform pg_temp.pj_fail('event_reject',ev,'project_event');
  perform pg_temp.pj('event_reject',ev||'{"reason":"Needs another inspection"}'::jsonb);
  assert pg_temp.pj('load')#>>'{lines,0,executed_qty}'='7';
  perform pg_temp.pj('project_pause');
  perform pg_temp.pj_fail('event_save',sig,'project_locked');
  perform pg_temp.pj('project_resume');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
  perform pg_temp.pj_fail('load','{}','access_denied');
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
end $devices$;

do $structure$
declare
  c uuid:=current_setting('demo.company')::uuid; actor uuid:=current_setting('demo.admin')::uuid;
  settings jsonb:='{"code":"P2","name":"Second","unit":"BU1","segment":"0001",
    "start_date":"2026-01-01","cutover":"2026-01-01","end_date":"2026-01-31"}';
  link jsonb:=jsonb_build_object('customer_id',current_setting('demo.customer'),'site','HQ','total','10000');
  l jsonb:='{"code":"A","name":"Line","quantity":"40","price":"100","obligation":"Install","uom":"hours"}';
  base jsonb:=jsonb_build_object('owner_id',actor,'start_date','2026-01-01','end_date','2026-01-31','weight','100','name','Phase');
  p jsonb; phase jsonb; pkg jsonb; before_ jsonb; after_ jsonb; fee jsonb; hours jsonb; internal_ jsonb; w jsonb; e jsonb;
  first_ uuid:=gen_random_uuid(); second_ uuid:=gen_random_uuid(); untouched uuid:=gen_random_uuid();
begin
  settings:=settings||jsonb_build_object('manager_id',actor,'accountant_id',actor);
  perform pg_temp.pj_fail('project_create',settings||'{"segment":"9999"}'::jsonb,'project_segment');
  p:=pg_temp.pj('project_create',settings);
  perform set_config('demo.project',p->>'id',true);
  perform public.create_contract(first_,c,'K2','First','Client','installation','active','Scope',null,null);
  perform public.create_contract(second_,c,'K3','Second','Client','installation','active','Scope',null,null);
  perform public.create_contract(untouched,c,'K4','Old','Legacy','installation','active','Scope',null,null);
  perform pg_temp.pj_fail('link_contract',link||'{"contract_id":"00000000-1111-0000-0000-000000000002"}'::jsonb,'project_contract');
  perform pg_temp.pj_fail('link_contract',link||jsonb_build_object('contract_id',first_,'site','Wrong'),'project_customer');
  perform pg_temp.pj('link_contract',link||jsonb_build_object('contract_id',first_));
  perform pg_temp.pj_fail('link_contract',link||jsonb_build_object('contract_id',first_),'project_duplicate');
  perform pg_temp.pj('link_contract',link||jsonb_build_object('contract_id',second_));
  l:=l||jsonb_build_object('contract_id',first_);
  fee:=pg_temp.pj('line_create',l);
  perform pg_temp.pj_fail('line_create',l,'project_duplicate');
  perform pg_temp.pj_fail('line_create',l||'{"code":"B","quantity":"61"}'::jsonb,'project_total');
  before_:=pg_temp.pj('line_create',l||'{"code":"B","quantity":"58","obligation":"Initial"}'::jsonb);
  after_:=pg_temp.pj('line_save',l||before_||'{"code":"B","quantity":"60"}'::jsonb);
  assert after_->>'version'='2';
  perform pg_temp.pj_fail('line_save',l||before_,'stale');

  phase:=pg_temp.pj('node_create',base||'{"kind":"phase"}'::jsonb);
  pkg:=pg_temp.pj('node_create',base||jsonb_build_object('kind','package','parent_id',phase->'id','name','Package'));
  perform pg_temp.pj_fail('node_save',base||phase||jsonb_build_object('kind','phase','parent_id',pkg->'id'),'project_cycle');
  base:=base||jsonb_build_object('kind','task','parent_id',pkg->'id');
  hours:=pg_temp.pj('node_create',base||jsonb_build_object('line_id',fee->'id','method','hours','target','40','weight','60','name','Service'));
  perform pg_temp.pj_fail('plan_approve','{}','project_weights');
  internal_:=pg_temp.pj('node_create',base||'{"method":"manual","weight":"40","name":"Internal"}'::jsonb);
  perform pg_temp.pj_fail('plan_approve','{}','project_total');
  perform pg_temp.pj('line_create',l||jsonb_build_object('contract_id',second_,'quantity','100'));
  perform pg_temp.pj_fail('plan_approve',p,'stale');
  perform pg_temp.pj('plan_approve');
  perform pg_temp.pj_fail('node_save',base||phase,'project_locked');
  w:=pg_temp.pj('load');
  assert jsonb_array_length(w->'links')=2 and jsonb_array_length(w->'lines')=3;
  assert jsonb_array_length(w->'obligations')=2 and w#>>'{obligations,0,amount}'='10000';
  assert exists(select from jsonb_array_elements(w->'contracts') r where r->>'id'=untouched::text and r->>'project_id' is null);
  e:=jsonb_build_object('node_id',hours->'id','kind','execute','day','2026-01-02','reference','Timesheet','quantity','12','evidence','Timesheet');
  perform pg_temp.pj_approve(e);
  w:=pg_temp.pj('load');
  assert exists(select from jsonb_array_elements(w->'lines') r where r->'id'=fee->'id' and (r->>'executed_pct')::numeric=30);
  perform pg_temp.pj_approve(e||'{"reference":"Later","quantity":"8"}'::jsonb);
  perform pg_temp.pj_approve(e||jsonb_build_object('node_id',internal_->'id','quantity','80'));
  perform pg_temp.pj_fail('approval',e||jsonb_build_object('node_id',internal_->'id','quantity','70','reference','Less'),'project_correction');
  perform pg_temp.pj_approve(e||jsonb_build_object('node_id',internal_->'id','quantity','100','reference','More'));
  w:=pg_temp.pj('load');
  assert (w#>>'{progress,executed_pct}')::numeric=70 and (w#>>'{progress,accepted_pct}')::numeric=0;
  assert exists(select from jsonb_array_elements(w->'events') r where r->'node_id'=internal_->'id' and r->>'line_id' is null);
end $structure$;

do $methods$
declare
  actor uuid:=current_setting('demo.admin')::uuid;
  p jsonb; n jsonb; marks jsonb; timeline jsonb; w jsonb; e jsonb; source_ jsonb;
  base jsonb:=jsonb_build_object('kind','task','owner_id',actor,'start_date','2026-01-01','end_date','2026-01-31',
     'weight','25','target','10','name','Task');
  facts jsonb:='{"kind":"execute","day":"2026-01-03","reference":"Recorded","evidence":"Approved evidence"}';
begin
  p:=pg_temp.pj('project_create',jsonb_build_object('code','P3','name','Methods','unit','BU1','segment','0001',
    'manager_id',actor,'accountant_id',actor,'start_date','2026-01-01','end_date','2026-01-31','cutover','2026-01-01'));
  perform set_config('demo.project',p->>'id',true);
  perform pg_temp.pj_fail('node_create',base||'{"method":"milestone","milestones":[{"code":"A","weight":20}]}'::jsonb,'project_weights');
  marks:=pg_temp.pj('node_create',base||'{"method":"milestone","milestones":[
    {"code":"A","weight":20},{"code":"B","weight":50},{"code":"C","weight":30}]}'::jsonb);
  timeline:=pg_temp.pj('node_create',base||'{"method":"timeline"}'::jsonb);
  n:=pg_temp.pj('node_create',base||'{"method":"days","calendar":"weekdays"}'::jsonb);
  perform pg_temp.pj('node_create',base||'{"method":"quantity"}'::jsonb);
  perform pg_temp.pj('plan_approve');
  e:=facts||jsonb_build_object('node_id',marks->'id','milestone','A');
  perform pg_temp.pj_approve(e);
  perform pg_temp.pj_fail('approval',e||'{"reference":"Again"}'::jsonb,'project_duplicate');
  perform pg_temp.pj_fail('approval',e||'{"kind":"accept","milestone":"B"}'::jsonb,'project_quantity');
  perform pg_temp.pj_approve(e||'{"kind":"accept"}'::jsonb);
  w:=pg_temp.pj('load','{"day":"2026-01-16"}');
  assert exists(select from jsonb_array_elements(w->'nodes') r where r->'id'=timeline->'id'
    and (r->>'planned_pct')::numeric=50 and (r->>'executed_pct')::numeric=0);
  assert exists(select from jsonb_array_elements(w->'nodes') r where r->'id'=marks->'id' and (r->>'accepted_pct')::numeric=20);
  e:=facts||jsonb_build_object('node_id',timeline->'id','period','2026-01','quantity','1');
  source_:=pg_temp.pj_approve(e);
  perform pg_temp.pj_approve(e||jsonb_build_object('reference','Amend','quantity','0.25','reason','Amended service',
    'correction_of',source_->'id'));
  perform pg_temp.pj_fail('approval',e||'{"reference":"Again"}'::jsonb,'project_duplicate');
  e:=facts||jsonb_build_object('node_id',n->'id','quantity','1.25');
  perform pg_temp.pj_approve(e);
  perform pg_temp.pj_fail('approval',e||'{"kind":"accept","quantity":"1.26"}'::jsonb,'project_quantity');
  perform pg_temp.pj_approve(e||'{"kind":"accept","quantity":"1.2"}'::jsonb);
  assert (pg_temp.pj('load')#>>'{progress,accepted_pct}')::numeric=8;
end $methods$;
reset role;
do $$ begin
  assert not has_table_privilege('authenticated','agronova_private.progress_events','insert');
  assert not has_function_privilege('authenticated','agronova_private.project_line_progress(uuid,uuid,date)','execute');
  assert not exists(select from agronova_private.ar_documents);
  assert not exists(select from agronova_private.finance_journals);
  assert exists(select from agronova_private.project_audit where action='event_reject'
    and previous->>'state'='review' and current_data->>'state'='rejected' and input->>'reason'='Needs another inspection');
  assert exists(select from agronova_private.project_audit where action='line_save'
    and previous->>'quantity'='58' and current_data->>'quantity'='60');
end $$;
rollback;
