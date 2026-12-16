-- All residents and units in this scenario disappear at rollback.
begin;
create temp table caravan_fixture as select
 (select id from public.companies where code='MAIN') company, gen_random_uuid() site,
 gen_random_uuid() housing, gen_random_uuid() kitchen, gen_random_uuid() worker,
 gen_random_uuid() source;
grant select on caravan_fixture to authenticated;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $$
declare
 f caravan_fixture; req uuid:=gen_random_uuid(); duplicate_id uuid:=gen_random_uuid();
 details jsonb:='{"name":"North cabin","code":"A-1","location":"North camp","use_kind":"residential","length_m":9,"capacity":6,"bathrooms":2}';
 kitchen jsonb:='{"name":"Mess","code":"K-1","location":"West camp","use_kind":"kitchen","length_m":10,"capacity":0,"bathrooms":0}';
begin
 select * into strict f from caravan_fixture;
 perform public.wf_manage(f.company,'site',f.site,'{"name":"Caravan register test"}');
 perform public.wf_manage_home(f.company,f.site,f.housing,f.housing,'create',null,details);
 perform public.wf_manage_home(f.company,f.site,f.housing,f.housing,'create',null,details);
 perform public.wf_manage_home(f.company,f.site,f.kitchen,f.kitchen,'create',null,kitchen);
 begin
  perform public.wf_manage_home(f.company,f.site,duplicate_id,duplicate_id,'create',null,details||'{"name":"Another residence","code":"a-1"}');
  raise exception 'duplicate site code accepted';
 exception when unique_violation then null; end;
 details:=details||'{"location":"South camp"}';
 perform public.wf_manage_home(f.company,f.site,f.housing,req,'update',1,details);
 perform public.wf_manage_home(f.company,f.site,f.housing,req,'update',1,details);
 if (select version from public.wf_homes where id=f.housing)<>2 then raise exception 'duplicate update'; end if;
 begin
  perform public.wf_manage_home(f.company,f.site,f.housing,gen_random_uuid(),'update',1,details);
  raise exception 'stale edit accepted';
 exception when raise_exception then if sqlerrm<>'stale_version' then raise;end if;end;
 perform public.wf_manage(f.company,'worker',f.worker,jsonb_build_object('site',f.site,'category','T','name','Test occupant','job','Tester','work',22,'rest',8));
 begin
  perform public.wf_manage(f.company,'assign',gen_random_uuid(),jsonb_build_object('site',f.site,'unit',f.kitchen,'worker',f.worker));
  raise exception 'kitchen admitted new resident';
 exception when raise_exception then if sqlerrm not in ('unit_not_livable','unit_full') then raise;end if;end;
end $$;
reset role;
insert into public.wf_housing_source(id,company_id,site_id,unit_id,source_row,source_name,source_job,bed,mattress)
 select source,company,site,kitchen,1,'Historical kitchen entry','Tester',true,false from caravan_fixture;
set local role authenticated;
do $$
declare
 f caravan_fixture; stay uuid:=gen_random_uuid(); del uuid:=gen_random_uuid(); params jsonb; plan jsonb;
begin
 select * into strict f from caravan_fixture;
 begin
  perform public.wf_manage_home(f.company,f.site,f.kitchen,gen_random_uuid(),'delete',1,'{}');
  raise exception 'pending source archived';
 exception when raise_exception then if sqlerrm<>'housing_in_use' then raise;end if;end;
 params:=jsonb_build_object('site',f.site,'worker',f.worker,'unit',f.housing,'source',f.source);
 perform public.wf_match_relocated_home(f.company,stay,params);
 perform public.wf_match_relocated_home(f.company,stay,params);
 if not exists(select 1 from public.wf_housing_source where id=f.source and unit_id=f.kitchen and resolved_id=stay)
 then raise exception 'source provenance lost';end if;
 plan:=public.wf_home_plan(f.company,f.site,f.housing,0);
 if plan#>>'{residents,0,name}' is distinct from 'Test occupant' or plan#>>'{unit,occupied}' is distinct from '1'
 or plan#>>'{unit,location}' is distinct from 'South camp' or plan#>>'{unit,capacity}' is distinct from '6'
 or public.wf_home_plan(f.company,f.site,f.housing,1)->'residents' <> '[]'::jsonb then raise exception 'incorrect plan';end if;
 begin
  perform public.wf_manage_home(f.company,f.site,f.housing,gen_random_uuid(),'delete',2,'{}');
  raise exception 'occupied unit archived';
 exception when raise_exception then if sqlerrm<>'housing_in_use' then raise;end if;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
 if public.wf_home_plan(f.company,f.site,f.housing,0) is not null then raise exception 'cross-company plan visible';end if;
 begin
  perform public.wf_manage_home(f.company,f.site,f.kitchen,gen_random_uuid(),'delete',1,'{}');
  raise exception 'cross-company change'; exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
 perform public.wf_manage(f.company,'release',gen_random_uuid(),jsonb_build_object('site',f.site,'worker',f.worker,'previous',stay));
 perform public.wf_manage_home(f.company,f.site,f.housing,del,'delete',2,'{}');
 perform public.wf_manage_home(f.company,f.site,f.housing,del,'delete',2,'{}');
 if exists(select 1 from public.wf_homes where id=f.housing) or not exists(select 1 from public.wf_residents where id=stay and exited is not null)
 then raise exception 'archive/history mismatch';end if;
 begin
  perform public.wf_manage(f.company,'assign',gen_random_uuid(),jsonb_build_object('site',f.site,'unit',f.housing,'worker',f.worker));
  raise exception 'archived unit admitted resident';
 exception when raise_exception then if sqlerrm<>'unit_not_livable' then raise;end if;end;
end $$;
rollback;
