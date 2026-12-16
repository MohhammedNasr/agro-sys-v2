begin;

alter table public.wf_units
  add column code text check (length(trim(code)) between 1 and 40),
  add column use_kind text not null default 'residential' check (use_kind in ('residential','kitchen','service')),
  add column length_m integer check (length_m in (6,9,10,12)),
  add column bathrooms integer check (bathrooms between 0 and 100),
  add column location text check (length(trim(location)) between 1 and 160),
  add column version integer not null default 1,
  add column archived_at timestamptz,
  drop constraint wf_units_capacity_check,
  drop constraint wf_units_site_id_name_key,
  add constraint wf_unit_beds check (
    (use_kind='residential' and (capacity is null or capacity between 1 and 1000))
    or (use_kind<>'residential' and capacity is not null and capacity=0)
  );

-- Only attributes present in the imported descriptions are recoverable.
update public.wf_units
set code=substring(name from '^كرفان ([0-9]+) ·'),
    length_m=substring(name from ' · (6|9|10|12) م$')::integer,
    location=case when name like 'خارج %' then split_part(name,' · ',1) end,
    use_kind=case when name like '% · مطبخ%' then 'kitchen' else 'residential' end,
    capacity=case when name like '% · مطبخ%' then 0 else capacity end
where name ~ '^(كرفان [0-9]+|خارج .+) ·';
create unique index wf_units_active_name on public.wf_units(site_id,lower(trim(name))) where archived_at is null;
create unique index wf_units_active_code on public.wf_units(site_id,lower(trim(code))) where archived_at is null and code is not null;
create index wf_pending_unit on public.wf_housing_source(unit_id,source_row) where resolved_id is null;

create function agronova_private.wf_unit_revision() returns trigger language plpgsql set search_path='' as $$
begin
  if old.archived_at is not null then raise exception 'unit_archived'; end if;
  new.version:=old.version+1;
  return new;
end $$;
revoke all on function agronova_private.wf_unit_revision() from public,anon,authenticated;
create trigger wf_unit_revision before update on public.wf_units for each row execute function agronova_private.wf_unit_revision();

create function agronova_private.wf_check_accommodation() returns trigger language plpgsql set search_path='' as $$
declare u public.wf_units;
begin
  if new.exited is null then
    select * into strict u from public.wf_units where id=new.unit_id and company_id=new.company_id and site_id=new.site_id for update;
    if u.use_kind<>'residential' or u.archived_at is not null then raise exception 'unit_not_livable'; end if;
    if u.capacity is not null and u.capacity <= (select count(*) from public.wf_stays where unit_id=u.id and exited is null and id<>new.id)
    then raise exception 'unit_full'; end if;
  end if;
  return new;
end $$;
revoke all on function agronova_private.wf_check_accommodation() from public,anon,authenticated;
create trigger wf_check_accommodation before insert or update of exited,unit_id on public.wf_stays
for each row execute function agronova_private.wf_check_accommodation();

create or replace view public.wf_homes with(security_invoker=true) as
select u.id,u.company_id,u.site_id,u.name,u.capacity,concat_ws(' ',u.name,u.code,u.location) search_text,
  (select count(*) from public.wf_stays h where h.unit_id=u.id and h.exited is null) occupied,
  (select count(*) from public.wf_housing_source x where x.unit_id=u.id and x.resolved_id is null) pending,
  u.code,u.location,u.use_kind,u.length_m,u.bathrooms,u.version
from public.wf_units u where u.archived_at is null;

create or replace view public.wf_unmatched with(security_invoker=true) as
select h.*,u.name unit_name,concat_ws(' ',h.source_name,u.name,h.source_job) search_text,u.use_kind
from public.wf_housing_source h join public.wf_units u on u.id=h.unit_id where h.resolved_id is null;

-- Keep the recorded source unit when the manager corrects a kitchen entry.
create function public.wf_match_relocated_home(p_company uuid,p_request uuid,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.wf_housing_source; stay uuid; sid uuid:=(p_data->>'site')::uuid;
  worker uuid:=(p_data->>'worker')::uuid; dest uuid:=(p_data->>'unit')::uuid;
begin
  perform agronova_private.require_role(p_company,array['admin','manager'],true);
  if not agronova_private.accept_create('wf.relocate_source',p_request,jsonb_build_array(p_company,p_data))
    then return jsonb_build_object('id',p_request); end if;
  select h.* into strict s from public.wf_housing_source h join public.wf_units u on u.id=h.unit_id
    where h.id=(p_data->>'source')::uuid and h.company_id=p_company and h.site_id=sid and h.resolved_id is null and u.use_kind<>'residential';
  if not exists(select 1 from public.wf_units where id=dest and company_id=p_company and site_id=sid and archived_at is null and use_kind='residential')
    then raise exception 'unit_not_livable'; end if;
  if exists(select 1 from public.wf_housing_source x join public.wf_stays h on h.id=x.resolved_id where x.site_id=sid and h.worker_id=worker)
    then raise exception 'worker_already_matched'; end if;
  select id into stay from public.wf_stays where site_id=sid and unit_id=dest and worker_id=worker and exited is null;
  if stay is null then
    perform public.wf_manage(p_company,'assign',p_request,(p_data-'source')||jsonb_build_object('bed',s.bed,'mattress',s.mattress));
    stay:=p_request;
  elsif stay is distinct from (p_data->>'previous')::uuid then raise exception 'stale_version'; end if;
  update public.wf_housing_source set resolved_id=stay where id=s.id;
  return jsonb_build_object('id',p_request);
end $$;
revoke all on function public.wf_match_relocated_home(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.wf_match_relocated_home(uuid,uuid,jsonb) to authenticated;

create function public.wf_manage_home(p_company uuid,p_site uuid,p_unit uuid,p_request uuid,p_action text,p_version integer,p_data jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  u public.wf_units;
  v_kind text:=p_data->>'use_kind'; v_capacity int:=(p_data->>'capacity')::int;
  n int; pending boolean;
begin
  perform agronova_private.require_role(p_company,array['admin','manager'],true);
  if not exists(select 1 from public.wf_sites where id=p_site and company_id=p_company) then raise exception 'site_unavailable'; end if;
  if p_action is null or p_action not in ('create','update','delete') or p_unit is null or (p_action='create' and p_unit<>p_request) then raise exception 'invalid_unit'; end if;
  if not agronova_private.accept_create('wf.home.'||p_action,p_request,jsonb_build_array(p_company,p_site,p_unit,p_version,p_data)) then return p_unit; end if;
  if p_action<>'create' then
    select * into u from public.wf_units where id=p_unit and site_id=p_site and company_id=p_company and archived_at is null for update;
    if not found or u.version is distinct from p_version then raise exception 'stale_version'; end if;
    select count(*) into n from public.wf_stays where unit_id=p_unit and exited is null;
    select exists(select 1 from public.wf_housing_source where unit_id=p_unit and resolved_id is null) into pending;
    if p_action='delete' then
      if n>0 or pending then raise exception 'housing_in_use'; end if;
      update public.wf_units set archived_at=now() where id=p_unit;
      return p_unit;
    end if;
    if u.use_kind='residential' and v_kind<>'residential' and (n>0 or pending) then raise exception 'housing_in_use'; end if;
    if v_kind='residential' and v_capacity<n then raise exception 'unit_full'; end if;
  end if;
  if nullif(trim(p_data->>'name'),'') is null or nullif(trim(p_data->>'code'),'') is null or nullif(trim(p_data->>'location'),'') is null
    or p_data->>'length_m' is null or p_data->>'bathrooms' is null or v_capacity is null or v_kind is null then raise exception 'invalid_unit'; end if;
  if p_action='create' then
    insert into public.wf_units(id,company_id,site_id,name,code,location,use_kind,length_m,bathrooms,capacity)
    values(p_unit,p_company,p_site,trim(p_data->>'name'),trim(p_data->>'code'),trim(p_data->>'location'),v_kind,(p_data->>'length_m')::int,(p_data->>'bathrooms')::int,v_capacity);
  else
    update public.wf_units set name=trim(p_data->>'name'),code=trim(p_data->>'code'),location=trim(p_data->>'location'),
      use_kind=v_kind,length_m=(p_data->>'length_m')::int,bathrooms=(p_data->>'bathrooms')::int,capacity=v_capacity where id=p_unit;
  end if;
  return p_unit;
end $$;
create function public.wf_home_plan(p_company uuid,p_site uuid,p_unit uuid,p_page int)
returns jsonb language sql stable security invoker set search_path='' as $$
  select jsonb_build_object('unit',to_jsonb(u),'residents',coalesce((
    select jsonb_agg(to_jsonb(r) order by r.entered,r.id) from (
      select id,name,code,entered from public.wf_residents
      where company_id=p_company and site_id=p_site and unit_id=p_unit and exited is null
      order by entered,id offset (greatest(0,p_page)::bigint*8) limit 8
    ) r
  ),'[]'::jsonb))
  from public.wf_homes u where u.company_id=p_company and u.site_id=p_site and u.id=p_unit;
$$;
revoke all on function public.wf_manage_home(uuid,uuid,uuid,uuid,text,int,jsonb),public.wf_home_plan(uuid,uuid,uuid,int) from public,anon,authenticated;
grant execute on function public.wf_manage_home(uuid,uuid,uuid,uuid,text,int,jsonb),public.wf_home_plan(uuid,uuid,uuid,int) to authenticated;
notify pgrst,'reload schema';
commit;
