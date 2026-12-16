begin;
-- Device-scoped consent authorization. No picture or biometric template is stored here.
create table agronova_private.wf_device_faces(
 device_id uuid not null references public.wf_devices, worker_id uuid not null references public.wf_workers,
 revision int not null, authorized_at timestamptz not null default now(),
 primary key(device_id,worker_id,revision)
);
revoke all on agronova_private.wf_device_faces from public,anon,authenticated;
create or replace function public.wf_enrollment(p_device uuid,p_key text,p_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare dev public.wf_devices:=agronova_private.wf_station(p_device,p_key); w public.wf_workers;
begin
 delete from agronova_private.wf_enroll e using public.wf_workers x
 where e.hash=sha256(convert_to(p_token,'UTF8')) and x.site_id=dev.site_id and x.id=e.worker_id and x.active
 and e.revision=x.face_revision and e.expires>now() returning x.* into w;
 if not found then raise exception 'invalid_enrollment'; end if;
 insert into agronova_private.wf_device_faces(device_id,worker_id,revision) values(dev.id,w.id,w.face_revision) on conflict do nothing;
 return jsonb_build_object('id',w.id,'name',w.name,'code',w.code,'face_revision',w.face_revision);
end $$;
create or replace function public.wf_roster(p_device uuid,p_key text,p_after integer default 0) returns jsonb
language plpgsql security definer set search_path='' as $$
declare dev public.wf_devices:=agronova_private.wf_station(p_device,p_key);
begin
 return (select coalesce(jsonb_agg(to_jsonb(t) order by serial),'[]') from
 (select w.id,w.name,w.code,w.serial,w.face_revision from public.wf_workers w
 join agronova_private.wf_device_faces f on f.worker_id=w.id and f.revision=w.face_revision
 where f.device_id=dev.id and w.site_id=dev.site_id and w.active and w.serial>p_after order by w.serial limit 100)t);
end $$;
create function agronova_private.wf_check_enrolled() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.origin='face' and not exists(select 1 from agronova_private.wf_device_faces
 where device_id=new.device_id and worker_id=new.worker_id and revision=new.face_revision) then
 raise exception 'worker_not_enrolled_on_device'; end if;
 return new;
end $$;
alter table public.wf_events add column face_revision integer;
revoke all on function agronova_private.wf_check_enrolled() from public,anon,authenticated;
create trigger wf_check_enrolled before insert on public.wf_events for each row execute function agronova_private.wf_check_enrolled();
create or replace function public.wf_punch(p_device uuid,p_key text,p_id uuid,p_worker uuid,p_direction text,p_at timestamptz,p_revision integer) returns void
language plpgsql security definer set search_path='' as $$
declare dev public.wf_devices:=agronova_private.wf_station(p_device,p_key); w public.wf_workers; old public.wf_events;
begin
 perform pg_advisory_xact_lock(hashtextextended(p_worker::text,831));
 select * into old from public.wf_events where id=p_id;
 if found then
   if (old.device_id,old.worker_id,old.direction,old.happened,coalesce(old.face_revision,p_revision)) is distinct from (p_device,p_worker,p_direction,p_at,p_revision) then raise exception 'event_id_conflict'; end if;
   return;
 end if;
 select * into strict w from public.wf_workers where id=p_worker and site_id=dev.site_id;
 insert into public.wf_events(id,company_id,site_id,worker_id,device_id,direction,happened,origin,flagged,face_revision)
 values(p_id,dev.company_id,dev.site_id,p_worker,p_device,p_direction,p_at,'face',
 not w.active or w.face_revision<>p_revision or p_at>now()+interval '5 minutes' or p_at<now()-interval '7 days',p_revision);
end $$;
-- The client keeps the random grant across a retry; only its digest enters the request ledger.
create function public.wf_issue(p_company uuid,p_site uuid,p_request uuid,p_worker uuid,p_name text,p_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare h bytea:=sha256(convert_to(p_token,'UTF8'));rev int;
begin
 perform agronova_private.require_role(p_company,array['admin','manager'],true);
 if length(p_token)<32 or length(p_token)>200 or h is null then raise exception 'invalid_grant'; end if;
 perform 1 from public.wf_sites where company_id=p_company and id=p_site;
 if not found then raise exception 'site_unavailable'; end if;
 if agronova_private.accept_create('wf.issue',p_request,jsonb_build_array(p_company,p_site,p_worker,p_name,h)) then
  if p_worker is null then
   insert into public.wf_devices(id,company_id,site_id,name) values(p_request,p_company,p_site,trim(p_name));
   insert into agronova_private.wf_keys(id,pairing_hash,expires) values(p_request,h,now()+interval '15 minutes');
  else
   select face_revision into strict rev from public.wf_workers where id=p_worker and site_id=p_site and active;
   insert into agronova_private.wf_enroll values(h,p_worker,now()+interval '15 minutes',auth.uid(),rev);
  end if;
 end if;
 return jsonb_build_object('id',p_request);
end $$;
revoke all on function public.wf_issue(uuid,uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.wf_issue(uuid,uuid,uuid,uuid,text,text) to authenticated;
notify pgrst,'reload schema';
commit;
