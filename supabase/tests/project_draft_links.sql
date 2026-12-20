begin;
\ir project_fixture.sql

do $$
begin
  assert not has_function_privilege('authenticated','agronova_private.projects_workspace(uuid,text,jsonb)','execute');
  assert not has_function_privilege('anon','public.projects_workspace(uuid,text,jsonb)','execute');
  assert not has_table_privilege('authenticated','agronova_private.project_draft_links','INSERT');
end $$;
set local role authenticated;
create function pg_temp.pending_error(a text,b jsonb,reason text) returns void language plpgsql as $$
begin
  begin
    perform pg_temp.pj(a,b);
  exception when raise_exception then
    if sqlerrm<>reason then raise; end if;
    return;
  end;
  raise exception 'Expected % for %',reason,a;
end $$;

do $pending$
declare
  c uuid:=current_setting('demo.company')::uuid;
  emp uuid:=current_setting('demo.admin')::uuid;
  k uuid:=gen_random_uuid();
  project_data jsonb:=jsonb_build_object('name','Draft installation','unit','BU1','segment','0001',
    'manager_id',emp,'accountant_id',emp,'start_date','2026-01-01','end_date','2026-12-31','cutover','2026-01-01');
  p uuid; other uuid; req jsonb; bill jsonb; saved jsonb; w jsonb;
begin
  perform public.create_contract(k,c,'K-DRAFT','Installation','Unspecified','installation','active','Pivots',null,null);
  p:=(pg_temp.pj('project_create',project_data||'{"code":"D1"}')->>'id')::uuid;
  other:=(pg_temp.pj('project_create',project_data||'{"code":"D2"}')->>'id')::uuid;
  perform pg_temp.pending_error('link_draft',jsonb_build_object('contract_id',k),'project_locked');
  perform set_config('demo.project',p::text,true);
  perform pg_temp.pending_error('link_draft',jsonb_build_object('contract_id',gen_random_uuid()),'project_contract');
  perform pg_temp.pending_error('link_draft',jsonb_build_object('contract_id',current_setting('demo.contract')),'project_contract');
  req:=jsonb_build_object('contract_id',k,'request_key','test-draft');
  perform pg_temp.pending_error('link_draft',req||'{"total":"1"}','project_invalid');
  saved:=pg_temp.pj('link_draft',req);
  assert saved=pg_temp.pj('link_draft',req);
  w:=pg_temp.pj('load');
  assert w->'contracts' @> jsonb_build_array(jsonb_build_object('id',k,'project_id',p,'draft_link',true));
  assert w->'links'='[]' and w->'lines'='[]';
  perform pg_temp.pending_error('link_draft',jsonb_build_object('project_id',other,'contract_id',k),'project_contract');
  perform pg_temp.pending_error('line_create',jsonb_build_object('contract_id',k,'code','L1','name','Install',
    'uom','device','quantity','10','price','1000000','obligation','OB1'),'project_contract');
  perform pg_temp.pj('node_create',jsonb_build_object('name','Site','owner_id',emp,'kind','task','weight','100',
    'method','manual','target','100','start_date','2026-01-01','end_date','2026-12-31'));
  perform pg_temp.pending_error('plan_approve','{}','project_billing_pending');
  bill:=jsonb_build_object('contract_id',k,'customer_id',current_setting('demo.customer'),'site','HQ','total','1000');
  perform pg_temp.pending_error('link_contract',bill||jsonb_build_object('project_id',other),'project_contract');
  perform pg_temp.pending_error('link_contract',bill||'{"site":"Unknown"}','project_customer');
  perform pg_temp.pending_error('link_contract',bill||'{"total":"0"}','project_total');
  assert pg_temp.pj('load')->'contracts' @> jsonb_build_array(jsonb_build_object('id',k,'project_id',p,'draft_link',true));
  perform pg_temp.pj('link_contract',bill);
  w:=pg_temp.pj('load');
  assert jsonb_array_length(w->'links')=1 and w#>>'{links,0,total}'='1000';
  assert not (w->'contracts' @> '[{"draft_link":true}]');
  assert saved=pg_temp.pj('link_draft',req);
  assert not (pg_temp.pj('load')->'contracts' @> '[{"draft_link":true}]');
end $pending$;
rollback;
