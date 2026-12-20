begin;
\ir project_fixture.sql

-- Only the synthetic fixture. Reuse its ten devices to draft a staged baseline.
update agronova_private.projects set state='draft', approved_by=null,approved_at=null
 where id=current_setting('demo.project')::uuid;
set local role authenticated;
create function pg_temp.bad_plan(a text,b jsonb,err text) returns void language plpgsql as $$
begin
  begin
    perform pg_temp.pj(a,b);
  exception when raise_exception then
    if sqlerrm=err then return; end if;
    raise;
  end;
  raise exception 'Expected % for %',err,a;
end $$;

do $test$
declare
  app jsonb; t jsonb; baseline jsonb; v jsonb; x jsonb;
  delivery uuid:=current_setting('demo.node')::uuid;
  stages uuid[]:='{}'; s uuid; i int;
  weights int[]:=array[20,35,20,15];
  plan jsonb:='[{"day":"2026-01-10","value":"4"},{"day":"2026-02-20","value":"6"}]';
  milestones jsonb:='[{"day":"2026-01-05","name":"Ready","value":"25"},{"day":"2026-02-15","name":"Done","value":"75"}]';
begin
  app:=pg_temp.pj('load','{"day":"2026-12-18"}');
  assert app->>'planning_version'='1';
  assert round((app#>>'{progress,planned_pct}')::numeric,2)=96.43;
  assert app#>>'{nodes,0,plan_method}'='time';
  baseline:=jsonb_build_object('kind','task','owner_id',current_setting('demo.admin'),
    'line_id',current_setting('demo.line'),'method','devices','target','10',
    'weight','10','start_date','2026-01-01','end_date','2026-12-31','name','Delivery',
    'plan_method','quantity','plan_entries',plan);
  foreach v in array array[
    '[]'::jsonb,jsonb_build_array(plan->1,plan->0),
    jsonb_set(plan,'{0,day}','"2025-12-31"'),jsonb_set(plan,'{1,day}','"2026-02-30"'),
    jsonb_set(plan,'{1,day}','"2026-01-10"'),jsonb_set(plan,'{0,value}','"0"'),
    jsonb_set(plan,'{1,value}','"5"'),jsonb_set(plan,'{0,value}','"5"'),
    jsonb_set(jsonb_set(plan,'{0,value}','"4.5"'),'{1,value}','"5.5"')]
  loop perform pg_temp.bad_plan('node_create',baseline||jsonb_build_object('plan_entries',v),'project_schedule'); end loop;
  foreach v in array array[jsonb_set(milestones,'{1,name}','" READY "'), jsonb_set(milestones,'{0,value}','"24.99"')]
  loop perform pg_temp.bad_plan('node_create',baseline||jsonb_build_object('plan_method','milestone','plan_entries',v),'project_schedule'); end loop;
  t:=pg_temp.pj('node_save',baseline||jsonb_build_object('id',delivery,'version',1));
  assert pg_temp.pj('load')#>'{nodes,0,plan_entries}'=plan;
  perform pg_temp.bad_plan('node_save', (baseline-'plan_method'-'plan_entries')||
    jsonb_build_object('id',delivery,'version',2),'project_plan_version');
  for i in 1..4 loop
    t:=pg_temp.pj('node_create',baseline||jsonb_build_object('name','Stage '||i,'device_role','stage',
      'plan_method','milestone','plan_entries',milestones,'weight',weights[i]));
    assert exists(select from jsonb_array_elements(pg_temp.pj('load')->'nodes') r
      where r->>'id'=t->>'id' and r->>'line_id' is null and r->>'stage_line_id'=current_setting('demo.line'));
    stages:=array_append(stages,(t->>'id')::uuid);
  end loop;
  perform pg_temp.pj('plan_approve');
  perform pg_temp.bad_plan('node_save',baseline||jsonb_build_object('id',delivery,'version',2),'project_locked');
  app:=pg_temp.pj('load','{"day":"2026-01-09"}');
  assert (app#>>'{progress,planned_pct}')::numeric=22.5;
  assert (app#>>'{lines,0,planned_pct}')::numeric=0;
  app:=pg_temp.pj('load','{"day":"2026-01-10"}');
  assert (app#>>'{progress,planned_pct}')::numeric=26.5;
  assert (app#>>'{lines,0,planned_pct}')::numeric=40 and (app#>>'{lines,0,target}')::numeric=10;
  assert (app#>>'{progress,executed_pct}')::numeric=0;
  assert (app#>>'{progress,accepted_pct}')::numeric=0;
  assert (pg_temp.pj('load','{"day":"2026-02-20"}')#>>'{progress,planned_pct}')::numeric=100;
  assert (pg_temp.pj('load','{"day":"2025-12-01"}')#>>'{progress,planned_pct}')::numeric=0;
  i:=0;
  foreach s in array stages loop
    i:=i+1;
    t:=pg_temp.pj_approve(pg_temp.pj_devices('execute','S'||i,1,4,'2026-01-03')||jsonb_build_object('node_id',s));
    assert exists(select from jsonb_array_elements(pg_temp.pj('load')->'events') r
      where r->>'id'=t->>'id' and r->>'line_id' is null and r->>'state'='approved');
    perform pg_temp.pj_approve(pg_temp.pj_devices('accept','Check'||i,1,4)||jsonb_build_object('node_id',s));
    x:=pg_temp.pj('event_submit',pg_temp.pj('event_save',pg_temp.pj_devices('execute','Duplicate'||i,1,1)||jsonb_build_object('node_id',s)));
    perform pg_temp.bad_plan('event_approve',x,'project_device');
  end loop;
  app:=pg_temp.pj('load','{"day":"2026-01-10"}');
  assert (app#>>'{lines,0,executed_pct}')::numeric=0 and (app#>>'{lines,0,accepted_pct}')::numeric=0;
  assert jsonb_array_length(app#>'{lines,0,event_ids}')=0;
  perform pg_temp.pj_approve(pg_temp.pj_devices('execute','Delivered',1,4));
  perform pg_temp.pj_approve(pg_temp.pj_devices('accept','Signed off',1,4));
  x:=pg_temp.pj('event_submit',pg_temp.pj('event_save',pg_temp.pj_devices('accept','Repeat',1,1)));
  perform pg_temp.bad_plan('event_approve',x,'project_device');
  app:=pg_temp.pj('load','{"day":"2026-01-10"}');
  assert (app#>>'{lines,0,accepted_pct}')::numeric=40;
  assert (app#>>'{progress,executed_pct}')::numeric=40;
  assert jsonb_array_length(app#>'{lines,0,event_ids}')=2;
  -- Task planning runs on its own before the optional PPM migrations.
  if to_regprocedure('public.projects_ppm(uuid,text,jsonb)') is null then
    assert (app->>'ppm_available')::boolean is false;
    return;
  end if;
  assert (app->>'ppm_available')::boolean is true;
  perform public.projects_ppm(current_setting('demo.company')::uuid,'ppm_apply',
    jsonb_build_object('request_key',gen_random_uuid(),'rows',jsonb_build_array(
      jsonb_build_object('kind','budget','day','2026-01-10','task',delivery,'basis','cost','category','Direct',
        'amount','7500000','control','advisory','revision',0,'ref','Quantity budget'))));
  app:=public.projects_ppm(current_setting('demo.company')::uuid,'ppm_load','{"day":"2026-01-10"}');
  assert (select (r->>'pv')::numeric from jsonb_array_elements(app->'portfolio') r
    where r->>'task_id'=delivery::text)=3000000;
  assert (select count(*) from jsonb_array_elements(app->'portfolio') r
    where (r#>>'{progress,planned_pct}')::numeric=25)=4;
end $test$;
rollback;
