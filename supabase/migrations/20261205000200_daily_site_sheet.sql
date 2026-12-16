begin;
create table public.wf_day_notes(
 id uuid primary key, company_id uuid not null,site_id uuid not null,worker_id uuid not null,day date not null,
 location text,meal boolean,left_at time,returned_at time,late_minutes integer check(late_minutes between 0 and 1440),
 deduction text,signature_ref text,actor uuid not null,created_at timestamptz not null default clock_timestamp(),
 check(length(location)<=160 and length(deduction)<=300 and length(signature_ref)<=200),
 foreign key(company_id,site_id) references public.wf_sites(company_id,id),foreign key(site_id,worker_id) references public.wf_workers(site_id,id)
);
create index wf_notes_day on public.wf_day_notes(site_id,day,worker_id,created_at desc);
alter table public.wf_day_notes enable row level security;
revoke all on public.wf_day_notes from public,anon,authenticated;
grant select on public.wf_day_notes to authenticated;
create policy managers on public.wf_day_notes for select to authenticated
using(company_id in(select agronova_private.company_ids(array['admin','manager'])));
create function public.wf_save_sheet(p_company uuid,p_site uuid,p_worker uuid,p_day date,p_request uuid,p_previous uuid,p_data jsonb)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform agronova_private.require_role(p_company,array['admin','manager']);
 if not agronova_private.accept_create('wf.sheet',p_request,jsonb_build_array(p_company,p_site,p_worker,p_day,p_previous,p_data)) then return; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_worker::text,831));
 if (select id from public.wf_day_notes where site_id=p_site and worker_id=p_worker and day=p_day order by created_at desc,id desc limit 1)
 is distinct from p_previous then raise exception 'stale_version'; end if;
 insert into public.wf_day_notes(id,company_id,site_id,worker_id,day,location,meal,left_at,returned_at,late_minutes,deduction,signature_ref,actor)
 values(p_request,p_company,p_site,p_worker,p_day,nullif(trim(p_data->>'location'),''),(p_data->>'meal')::bool,
 nullif(p_data->>'left','')::time,nullif(p_data->>'returned','')::time,nullif(p_data->>'late','')::int,
 nullif(trim(p_data->>'deduction'),''),nullif(trim(p_data->>'signature'),''),auth.uid());
end $$;
create function public.wf_sheet_page(p_company uuid,p_site uuid,p_day date,p_search text,p_skip integer,p_take integer)
returns setof jsonb language sql stable security invoker set search_path='' as $$
 with people as materialized (select * from public.wf_people where company_id=p_company and site_id=p_site and active
 and (coalesce(p_search,'')='' or position(lower(p_search) in lower(search_text))>0)
 order by serial limit least(greatest(p_take,1),51) offset greatest(0,p_skip))
 select jsonb_build_object('worker_id',p.id,'site_id',p.site_id,'day',p_day,'name',p.name,'code',p.code,
 'first_in',d.first_in,'last_out',d.last_out,'status',coalesce(d.status,'unrecorded'),'event_count',coalesce(d.event_count,0),
 'repeats',coalesce(d.repeats,0),'sheet',to_jsonb(n)) from people p
 left join public.wf_days d on d.company_id=p_company and d.site_id=p_site and d.day=p_day and d.worker_id=p.id
 left join lateral(select * from public.wf_day_notes where site_id=p_site and worker_id=p.id and day=p_day order by created_at desc,id desc limit 1)n on true order by p.serial;
$$;
revoke all on function public.wf_save_sheet(uuid,uuid,uuid,date,uuid,uuid,jsonb),public.wf_sheet_page(uuid,uuid,date,text,int,int) from public,anon,authenticated;
grant execute on function public.wf_save_sheet(uuid,uuid,uuid,date,uuid,uuid,jsonb),public.wf_sheet_page(uuid,uuid,date,text,int,int) to authenticated;
-- Validate all decisions, including direct API callers.
alter table public.wf_reviews add constraint wf_review_present_times check(status <> 'present' or
 (first_in is not null and last_out is not null and ((first_in at time zone 'Africa/Cairo')-interval '4 hours')::date=day));
notify pgrst,'reload schema';
commit;
