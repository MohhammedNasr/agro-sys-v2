begin;
create table public.wf_sites (
  id uuid primary key, company_id uuid not null references public.companies,
  name text not null check (length(trim(name)) between 1 and 120),
  unique(company_id,name), unique(company_id,id)
);
create table public.wf_workers (
  id uuid primary key, company_id uuid not null, site_id uuid not null,
  serial integer not null check(serial between 1 and 999999),
  code text generated always as ('ST-' || lpad(serial::text,greatest(4,length(serial::text)),'0')) stored,
  category text not null check(category in ('A','GS','T','W','D')),
  name text not null check(length(trim(name)) between 1 and 160),
  job text not null check(length(trim(job)) between 1 and 160),
  work_days integer not null check(work_days between 1 and 365),
  rest_days integer not null check(rest_days between 0 and 365),
  active boolean not null default true, version integer not null default 1,
  face_revision integer not null default 1,
  unique(company_id,serial), unique(site_id,id),
  foreign key(company_id,site_id) references public.wf_sites(company_id,id)
);
create index wf_workers_page on public.wf_workers(company_id,site_id,serial);
create table public.wf_units (
  id uuid primary key, company_id uuid not null, site_id uuid not null, name text not null check(length(trim(name)) between 1 and 120),
  capacity integer check(capacity between 1 and 1000), unique(site_id,name), unique(site_id,id),
  foreign key(company_id,site_id) references public.wf_sites(company_id,id)
);
create table public.wf_stays (
  id uuid primary key, company_id uuid not null, site_id uuid not null, worker_id uuid not null, unit_id uuid not null,
  entered timestamptz not null default now(), exited timestamptz, bed boolean not null, mattress boolean not null,
  source text not null default 'manager', check(exited is null or exited>=entered),
  foreign key(company_id,site_id) references public.wf_sites(company_id,id),
  foreign key(site_id,worker_id) references public.wf_workers(site_id,id),
  foreign key(site_id,unit_id) references public.wf_units(site_id,id)
);
create unique index wf_current_worker on public.wf_stays(worker_id) where exited is null;
create index wf_current_unit on public.wf_stays(unit_id) where exited is null;
create index wf_stays_page on public.wf_stays(company_id,site_id,entered desc);
create table public.wf_housing_source (
  id uuid primary key, company_id uuid not null, site_id uuid not null, unit_id uuid not null,
  source_row integer not null, source_name text not null, source_job text not null, bed boolean not null, mattress boolean not null,
  resolved_id uuid references public.wf_stays, unique(site_id,source_row),
  foreign key(company_id,site_id) references public.wf_sites(company_id,id), foreign key(site_id,unit_id) references public.wf_units(site_id,id)
);
create table public.wf_devices (
  id uuid primary key, company_id uuid not null, site_id uuid not null, name text not null check(length(trim(name)) between 1 and 120),
  active boolean not null default true, paired_at timestamptz, unique(site_id,id),
  foreign key(company_id,site_id) references public.wf_sites(company_id,id)
);
create table agronova_private.wf_keys (
  id uuid primary key references public.wf_devices, pairing_hash bytea, expires timestamptz not null,
  key_hash bytea
);
create table agronova_private.wf_enroll (
  hash bytea primary key, worker_id uuid not null references public.wf_workers,
  expires timestamptz not null, issued_by uuid not null, revision int not null
);
create table public.wf_events (
  id uuid primary key, company_id uuid not null, site_id uuid not null, worker_id uuid not null, device_id uuid,
  direction text not null check(direction in ('in','out')), happened timestamptz not null,
  received timestamptz not null default now(), origin text not null check(origin in ('face','manager')),
  note text, actor uuid, flagged boolean not null default false,
  day date generated always as (((happened at time zone 'Africa/Cairo')-interval '4 hours')::date) stored,
  foreign key(company_id,site_id) references public.wf_sites(company_id,id),
  foreign key(site_id,worker_id) references public.wf_workers(site_id,id),
  foreign key(site_id,device_id) references public.wf_devices(site_id,id)
);
create index wf_events_day on public.wf_events(company_id,site_id,day desc,worker_id,happened);
create table public.wf_reviews (
  id uuid primary key, company_id uuid not null, site_id uuid not null, worker_id uuid not null, day date not null,
  first_in timestamptz, last_out timestamptz, reason text not null check(length(trim(reason)) between 1 and 600),
  status text not null check(status in ('present','leave','excused','absent')),
  actor uuid not null, reviewed_at timestamptz not null default now(), event_count integer not null,
  check(last_out is null or first_in is null or last_out>=first_in),
  check(status='present' or (first_in is null and last_out is null)),
  foreign key(company_id,site_id) references public.wf_sites(company_id,id),
  foreign key(site_id,worker_id) references public.wf_workers(site_id,id)
);
create index wf_review_lookup on public.wf_reviews(site_id,worker_id,day,reviewed_at desc);
do $$
declare rel text;
begin
  foreach rel in array array['wf_sites','wf_workers','wf_units','wf_stays','wf_housing_source','wf_devices','wf_events','wf_reviews'] loop
    execute format('alter table public.%I enable row level security',rel);
    execute format('revoke all on public.%I from public,anon,authenticated',rel);
    execute format('grant select on public.%I to authenticated',rel);
    execute format('create policy managers on public.%I for select to authenticated using(company_id in (select agronova_private.company_ids(array[''admin'',''manager''])))',rel);
  end loop;
end $$;
revoke all on agronova_private.wf_keys, agronova_private.wf_enroll from public,anon,authenticated;
create view public.wf_people with(security_invoker=true) as
select w.*, s.name site_name, 'ST-'||w.category||'-'||substr(w.code,4) classified,
  concat_ws(' ',w.code,'ST-'||w.category||'-'||substr(w.code,4),w.name,w.job) search_text
from public.wf_workers w join public.wf_sites s on s.id=w.site_id;
create view public.wf_homes with(security_invoker=true) as
select u.*,u.name search_text, (select count(*) from public.wf_stays h where h.unit_id=u.id and h.exited is null) occupied,
(select count(*) from public.wf_housing_source x where x.unit_id=u.id and x.resolved_id is null) pending
from public.wf_units u;
create view public.wf_residents with(security_invoker=true) as
select h.*,w.name,w.code,u.name unit_name,concat_ws(' ',w.name,w.code,u.name) search_text
from public.wf_stays h join public.wf_workers w on w.id=h.worker_id join public.wf_units u on u.id=h.unit_id;
create view public.wf_unmatched with(security_invoker=true) as
select h.*,u.name unit_name,concat_ws(' ',h.source_name,u.name,h.source_job) search_text
from public.wf_housing_source h join public.wf_units u on u.id=h.unit_id where resolved_id is null;

-- Order by capture time so a second device can deliver yesterday's exit first.
create view public.wf_days with(security_invoker=true) as
with ordered as (
 select e.*,lag(happened) over(partition by site_id,worker_id,day,direction order by happened,id) previous_same
 from public.wf_events e
), totals as (
 select company_id,site_id,worker_id,day,count(*) event_count,
 min(happened) filter(where direction='in') first_in,max(happened) filter(where direction='out') last_out,
 min(happened) filter(where direction='out') earliest_out,max(happened) filter(where direction='in') latest_in,
 count(*) filter(where previous_same is not null and happened-previous_same<=interval '2 minutes') repeats,
 count(*) filter(where direction='in' and (previous_same is null or happened-previous_same>interval '2 minutes')) ins,
 count(*) filter(where direction='out' and (previous_same is null or happened-previous_same>interval '2 minutes')) outs,
 bool_or(flagged) flagged from ordered group by company_id,site_id,worker_id,day
), reviews as (
 select distinct on (site_id,worker_id,day) * from public.wf_reviews order by site_id,worker_id,day,reviewed_at desc,id desc
)
select w.company_id,w.site_id,w.id worker_id,w.name,w.code,coalesce(t.day,r.day) as day,concat_ws(' ',w.name,w.code) search_text,
case when r.event_count=coalesce(t.event_count,0) then r.first_in else t.first_in end first_in,
case when r.event_count=coalesce(t.event_count,0) then r.last_out else t.last_out end last_out,
coalesce(t.event_count,0) event_count,coalesce(t.repeats,0) repeats,
case when r.event_count=coalesce(t.event_count,0) then r.status
 when r.id is not null or t.flagged or t.ins>1 or t.outs>1 or t.earliest_out<t.latest_in or t.ins=0 then 'conflict'
 when t.outs=0 then 'open' else 'complete' end status, r.reason
from totals t full join reviews r using(company_id,site_id,worker_id,day)
join public.wf_workers w on w.id=coalesce(t.worker_id,r.worker_id);
revoke all on public.wf_people,public.wf_homes,public.wf_residents,public.wf_unmatched,public.wf_days from public,anon,authenticated;
grant select on public.wf_people,public.wf_homes,public.wf_residents,public.wf_unmatched,public.wf_days to authenticated;

create function public.wf_manage(p_company uuid,p_action text,p_request uuid,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 d jsonb:=p_data; sid uuid:=(d->>'site')::uuid; wid uuid:=(d->>'worker')::uuid; uid uuid:=(d->>'unit')::uuid;
 did uuid:=(d->>'device')::uuid; source_id uuid:=(d->>'source')::uuid; s public.wf_housing_source; w public.wf_workers;
 cap integer; n integer; token text; result jsonb:='{}'; ch_day date:=(d->>'day')::date;
begin
 perform agronova_private.require_role(p_company,array['admin','manager'],true);
 if not agronova_private.accept_create('wf.'||p_action,p_request,jsonb_build_array(p_company,d)) then
   return jsonb_build_object('id',p_request,'replayed',true);
 end if;
 if p_action='site' then
  insert into public.wf_sites values(p_request,p_company,trim(d->>'name')); return jsonb_build_object('id',p_request);
 end if;
 perform 1 from public.wf_sites where company_id=p_company and id=sid;
 if not found then raise exception 'site_unavailable'; end if;
 if wid is not null then
  select * into strict w from public.wf_workers where site_id=sid and id=wid;
 end if;
 case p_action
 when 'worker' then
  if wid is null then
   select coalesce(max(serial),0)+1 into n from public.wf_workers where company_id=p_company;
   insert into public.wf_workers(id,company_id,site_id,serial,category,name,job,work_days,rest_days)
   values(p_request,p_company,sid,n,d->>'category',trim(d->>'name'),trim(d->>'job'),(d->>'work')::int,(d->>'rest')::int);
  else
   update public.wf_workers set name=trim(d->>'name'),job=trim(d->>'job'),category=d->>'category',work_days=(d->>'work')::int,
   rest_days=(d->>'rest')::int,version=version+1 where id=wid and version=(d->>'version')::int;
   if not found then raise exception 'stale_version'; end if;
  end if;
 when 'unit' then insert into public.wf_units values(p_request,p_company,sid,trim(d->>'name'),(d->>'capacity')::int);
 when 'assign','release' then
  if not coalesce(w.active,false) then raise exception 'inactive_worker'; end if;
  if source_id is not null then
   select * into strict s from public.wf_housing_source where site_id=sid and id=source_id and resolved_id is null;
   uid:=s.unit_id;
   if exists(select 1 from public.wf_housing_source x join public.wf_stays h on h.id=x.resolved_id where h.worker_id=wid and x.site_id=sid)
   then raise exception 'worker_already_matched'; end if;
  end if;
  if (select id from public.wf_stays where worker_id=wid and exited is null) is distinct from (d->>'previous')::uuid then raise exception 'stale_version'; end if;
  if p_action='assign' then
   select capacity into strict cap from public.wf_units where site_id=sid and id=uid;
   if exists(select 1 from public.wf_stays where worker_id=wid and unit_id=uid and exited is null) then raise exception 'already_housed'; end if;
   select count(*) into n from public.wf_stays where unit_id=uid and exited is null;
   if cap<=n then raise exception 'unit_full'; end if;
  end if;
  update public.wf_stays set exited=now() where worker_id=wid and exited is null;
  if p_action='assign' then
   insert into public.wf_stays(id,company_id,site_id,worker_id,unit_id,bed,mattress,source)
   values(p_request,p_company,sid,wid,uid,coalesce(s.bed,(d->>'bed')::boolean,false),coalesce(s.mattress,(d->>'mattress')::boolean,false),
   case when source_id is null then 'manager' else 'document' end);
   if source_id is not null then update public.wf_housing_source set resolved_id=p_request where id=source_id; end if;
  end if;
 when 'device' then
  insert into public.wf_devices(id,company_id,site_id,name) values(p_request,p_company,sid,trim(d->>'name'));
  token:=gen_random_uuid()::text;
  insert into agronova_private.wf_keys(id,pairing_hash,expires) values(p_request,sha256(convert_to(token,'UTF8')),now()+interval '15 minutes');
  result:=jsonb_build_object('token',token);
 when 'revoke_device' then
  update public.wf_devices set active=false where site_id=sid and id=did;
  if not found then raise exception 'device_unavailable'; end if;
 when 'enroll' then
  if not coalesce(w.active,false) then raise exception 'inactive_worker'; end if;
  token:=gen_random_uuid()::text;
  insert into agronova_private.wf_enroll values(sha256(convert_to(token,'UTF8')),wid,now()+interval '15 minutes',auth.uid(),w.face_revision);
  result:=jsonb_build_object('token',token);
 when 'forget' then update public.wf_workers set face_revision=face_revision+1 where id=wid;
 when 'manual' then
  if nullif(trim(d->>'reason'),'') is null then raise exception 'reason_required'; end if;
  insert into public.wf_events(id,company_id,site_id,worker_id,direction,happened,origin,note,actor)
  values(p_request,p_company,sid,wid,d->>'direction',(d->>'at')::timestamptz,'manager',left(d->>'reason',600),auth.uid());
 when 'review' then
  perform pg_advisory_xact_lock(hashtextextended(wid::text,831));
  select count(*) into n from public.wf_events where worker_id=wid and day=ch_day;
  if n<>(d->>'count')::int or (select id from public.wf_reviews where worker_id=wid and day=ch_day order by reviewed_at desc,id desc limit 1) is distinct from (d->>'previous_review')::uuid then raise exception 'stale_version'; end if;
  insert into public.wf_reviews(id,company_id,site_id,worker_id,day,first_in,last_out,reason,status,actor,event_count)
  values(p_request,p_company,sid,wid,ch_day,(d->>'first')::timestamptz,(d->>'last')::timestamptz,trim(d->>'reason'),d->>'status',auth.uid(),n);
 else raise exception 'unknown_action'; end case;
 return result||jsonb_build_object('id',p_request);
end $$;
create function public.wf_pair(p_device uuid,p_token text,p_key text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if length(p_key) < 40 or length(p_key)>200 then raise exception 'invalid_device'; end if;
 perform 1 from public.wf_devices where id=p_device and active for update;
 if not found then raise exception 'invalid_device' using errcode='42501'; end if;
 update agronova_private.wf_keys set key_hash=sha256(convert_to(p_key,'UTF8')),pairing_hash=null
 where id=p_device and expires>now() and pairing_hash=sha256(convert_to(p_token,'UTF8'));
 if not found then
   if exists(select 1 from agronova_private.wf_keys where id=p_device and key_hash=sha256(convert_to(p_key,'UTF8'))) then return; end if;
   raise exception 'invalid_pairing' using errcode='42501';
 end if;
 update public.wf_devices set paired_at=now() where id=p_device;
end $$;
create function agronova_private.wf_station(p_device uuid,p_key text) returns public.wf_devices
language plpgsql set search_path='' as $$
declare dev public.wf_devices;
begin
 select d.* into dev from public.wf_devices d join agronova_private.wf_keys k on k.id=d.id
 where d.id=p_device and d.active and k.key_hash=sha256(convert_to(p_key,'UTF8')) for share of d;
 if not found then raise exception 'invalid_device' using errcode='42501'; end if;
 return dev;
end $$;
create function public.wf_roster(p_device uuid,p_key text,p_after integer default 0) returns jsonb
language plpgsql security definer set search_path='' as $$
declare dev public.wf_devices:=agronova_private.wf_station(p_device,p_key);
begin
 return (select coalesce(jsonb_agg(to_jsonb(t) order by serial),'[]') from
 (select id,name,code,serial,face_revision from public.wf_workers where site_id=dev.site_id and active and serial>p_after order by serial limit 100)t);
end $$;
create function public.wf_enrollment(p_device uuid,p_key text,p_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare dev public.wf_devices:=agronova_private.wf_station(p_device,p_key); worker public.wf_workers;
begin
 delete from agronova_private.wf_enroll e using public.wf_workers w
 where e.hash=sha256(convert_to(p_token,'UTF8')) and w.site_id=dev.site_id and w.id=e.worker_id and w.active
 and e.revision=w.face_revision and e.expires>now() returning w.* into worker;
 if not found then raise exception 'invalid_enrollment'; end if;
 return jsonb_build_object('id',worker.id,'name',worker.name,'code',worker.code,'face_revision',worker.face_revision);
end $$;
create function public.wf_punch(p_device uuid,p_key text,p_id uuid,p_worker uuid,p_direction text,p_at timestamptz,p_revision integer) returns void
language plpgsql security definer set search_path='' as $$
declare dev public.wf_devices:=agronova_private.wf_station(p_device,p_key); w public.wf_workers; old public.wf_events;
begin
 perform pg_advisory_xact_lock(hashtextextended(p_worker::text,831));
 select * into old from public.wf_events where id=p_id;
 if found then
   if (old.device_id,old.worker_id,old.direction,old.happened) is distinct from (p_device,p_worker,p_direction,p_at) then raise exception 'event_id_conflict'; end if;
   return;
 end if;
 select * into strict w from public.wf_workers where id=p_worker and site_id=dev.site_id;
 insert into public.wf_events(id,company_id,site_id,worker_id,device_id,direction,happened,origin,flagged)
 values(p_id,dev.company_id,dev.site_id,p_worker,p_device,p_direction,p_at,'face',
 not w.active or w.face_revision<>p_revision or p_at>now()+interval '5 minutes' or p_at<now()-interval '7 days');
end $$;
revoke all on function agronova_private.wf_station(uuid,text) from public,anon,authenticated;
revoke all on function public.wf_manage(uuid,text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.wf_manage(uuid,text,uuid,jsonb) to authenticated;
revoke all on function public.wf_pair(uuid,text,text),public.wf_roster(uuid,text,integer),public.wf_enrollment(uuid,text,text),public.wf_punch(uuid,text,uuid,uuid,text,timestamptz,integer) from public;
grant execute on function public.wf_pair(uuid,text,text),public.wf_roster(uuid,text,integer),public.wf_enrollment(uuid,text,text),public.wf_punch(uuid,text,uuid,uuid,text,timestamptz,integer) to anon,authenticated;
notify pgrst,'reload schema';
commit;
