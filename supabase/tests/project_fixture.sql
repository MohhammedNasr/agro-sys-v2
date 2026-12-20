-- Synthetic local fixture. Run inside a fresh transaction as test database owner.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('demo.company',(select id::text from public.companies where code='MAIN'),true);
select set_config('demo.admin',(select id::text from public.employees where company_id=current_setting('demo.company')::uuid and user_id=auth.uid()),true);
create function pg_temp.pj(action text, body jsonb default '{}') returns jsonb language sql as $$
  select public.projects_workspace(current_setting('demo.company')::uuid, action,
    jsonb_build_object('request_key',gen_random_uuid(),'project_id',current_setting('demo.project',true))||body)
$$;
create function pg_temp.pj_approve(body jsonb) returns jsonb language sql as $$
  select pg_temp.pj('event_approve',pg_temp.pj('event_submit',pg_temp.pj('event_save',body)))
$$;
create function pg_temp.pj_devices(kind_ text, ref_ text, first_ int, last_ int, day_ text default '2026-01-10') returns jsonb
language sql as $$
  select jsonb_build_object('kind',kind_,'day',day_,'reference',ref_,'evidence','Sample certificate '||ref_,
    'node_id',current_setting('demo.node'),'unit_ids',(
      select jsonb_agg((current_setting('demo.units')::jsonb)->(i-1)) from generate_series(first_,last_) i))
$$;
do $fixture$
declare
  c uuid:=current_setting('demo.company')::uuid; emp uuid:=current_setting('demo.admin')::uuid;
  k uuid:=gen_random_uuid(); client jsonb; line jsonb; task jsonb; p jsonb; seg text; vals jsonb;
  s jsonb:='{"ledger":{"name":"Test GL","currency":"EGP","start":1,"scale":2},
    "widths":[2,2,6,3,4,2,2],"units":{"BU1":["Main","01"]},"hierarchy":{},
    "values":{"0":{"01":["Main","LE1","Egypt","Street","Cairo","","001",""]},
    "1":{"01":["Sales",""]},"2":{"100000":["Receivables","Asset"],"100001":["Contract asset","Asset"],
    "100002":["CIP","Asset"],"100003":["Equipment","Asset"],"100004":["Reserve","Asset"],
    "210101":["Deferred","Liability"],"210102":["Receipt accrual","Liability"],"400000":["Revenue","Revenue"],"500000":["Expense","Expense"]},
    "3":{"010":["Main",""]},"4":{"0000":["Shared",""],"0001":["Project",""]},"5":{"00":["None",""]},"6":{"00":["None",""]}}}';
begin
  for seg,vals in select * from jsonb_each(s->'values') loop
    s:=jsonb_set(s,array['hierarchy',seg],(select jsonb_object_agg(key,jsonb_build_object(
      'name',value->>0,'account',case when seg='2' then value->>1 else '' end,'parent','','type','Detail')) from jsonb_each(vals)));
  end loop;
  perform public.finance_draft(c,'draft_save','{"base":0,"revision":0,"draft":{}}');
  perform public.finance_draft(c,'draft_approve','{"base":0,"revision":1,"draft":{}}'::jsonb||jsonb_build_object('setup',s));
  perform public.finance_draft(c,'draft_activate','{"base":0,"revision":2}');
  perform public.finance_periods(c,'period_open','{"module":"AR","month":"2026-01","first":true}');
  perform public.finance_periods(c,'period_open','{"module":"GL","month":"2026-01","first":true}');
  client:=public.finance_ar(c,'ar_customer_save','{"body":{"name":"Test Customer","code":"C1","unit":"BU1","active":true,
    "terms":30,"limit":"0","sites":[{"name":"HQ","address":"Cairo"}],"phone":"","tax":"","account":["01","01","100000","010","0000","00","00"]}}');
  perform public.create_contract(k,c,'K1','Ten devices','Test Customer','installation','active','Installation','2026-01-01','2026-12-31');
  insert into agronova_private.install_pivots(company_id,contract_id,code,installed,installed_on)
    select c,k,'D'||lpad(i::text,2,'0'),true,'2026-01-05' from generate_series(1,10) i;
  perform set_config('demo.units',(select jsonb_agg(id order by code)::text from agronova_private.install_pivots where contract_id=k),true);
  perform set_config('demo.contract',k::text,true);
  perform set_config('demo.customer',client->>'id',true);
  p:=pg_temp.pj('project_create',jsonb_build_object('code','P1','name','Irrigation','unit','BU1','segment','0001',
    'manager_id',emp,'accountant_id',emp,'start_date','2026-01-01','end_date','2026-12-31','cutover','2026-01-01'));
  perform set_config('demo.project',p->>'id',true);
  perform pg_temp.pj('link_contract',jsonb_build_object('contract_id',k,'customer_id',client->'id','site','HQ','total','10000000'));
  line:=pg_temp.pj('line_create',jsonb_build_object('contract_id',k,'code','L1','name','Installation',
    'uom','device','quantity','10','price','1000000','obligation','OB1'));
  perform set_config('demo.line',line->>'id',true);
  task:=pg_temp.pj('node_create',jsonb_build_object('name','Install','line_id',line->'id','owner_id',emp,'kind','task',
    'weight','100','method','devices','target','10','start_date','2026-01-01','end_date','2026-12-31'));
  perform set_config('demo.node',task->>'id',true);
  perform pg_temp.pj('plan_approve');
end $fixture$;
