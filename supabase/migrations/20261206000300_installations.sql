begin;

create unique index employees_company_employee_key on public.employees (company_id, id);

create table agronova_private.install_settings (
  contract_id uuid primary key,
  company_id uuid not null,
  operator_id uuid,
  target integer not null default 1700 check (target > 0),
  as_of date,
  contractor_groups jsonb not null default '{}' check (jsonb_typeof(contractor_groups) = 'object'),
  foreign key (company_id, contract_id) references public.contracts (company_id, id),
  foreign key (company_id, operator_id) references public.employees (company_id, id)
);
create index install_settings_operator_idx on agronova_private.install_settings (company_id, operator_id);

create table agronova_private.install_pivots (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  contract_id uuid not null,
  code text not null check (btrim(code) <> ''),
  zone text,
  contractor text,
  sector text,
  pad text,
  serial text,
  installed boolean not null default false,
  installed_on date,
  installed_contractor text,
  electrical boolean not null default false,
  held boolean not null default false,
  hold_release_on date,
  hold_release_reference text,
  prepared boolean,
  pad_exists boolean,
  pad_fit boolean,
  transport_on date,
  cage boolean,
  axle boolean,
  checklist text,
  checklist_on date,
  supervisor text,
  zimmatic text,
  zimmatic_on date,
  foe_on date,
  dry_on date,
  wet_on date,
  coico_status text,
  coico_sent_on date,
  coico_signed boolean not null default false,
  coico_signed_on date,
  remarks text,
  checklist_notes text,
  foe_notes text,
  committee text,
  ug_members text,
  zimmatic_members text,
  pad_notes text,
  data jsonb not null default '{}' check (jsonb_typeof(data) = 'object'),
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (contract_id, code),
  unique (company_id, contract_id, id),
  foreign key (company_id, contract_id) references public.contracts (company_id, id)
);
create unique index install_pivots_code_key on agronova_private.install_pivots (contract_id, lower(btrim(code)));
create index install_pivots_installed_on_idx on agronova_private.install_pivots (contract_id, installed_on) where installed;
create index install_pivots_foe_on_idx on agronova_private.install_pivots (contract_id, foe_on) where foe_on is not null;

create table agronova_private.install_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  contract_id uuid not null,
  pivot_id uuid not null,
  actor_id uuid,
  actor_name text,
  kind text not null,
  payload jsonb not null,
  source text,
  event_on date,
  created_at timestamptz not null default now(),
  foreign key (company_id, contract_id, pivot_id) references agronova_private.install_pivots (company_id, contract_id, id),
  foreign key (company_id, actor_id) references public.employees (company_id, id)
);
create index install_events_pivot_idx on agronova_private.install_events (company_id, contract_id, pivot_id, created_at desc, id);
create index install_events_actor_idx on agronova_private.install_events (company_id, actor_id);

create table agronova_private.install_issues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  contract_id uuid not null,
  pivot_id uuid not null,
  title text not null check (btrim(title) <> ''),
  due_on date not null,
  blocking boolean not null default false,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (company_id, contract_id, pivot_id) references agronova_private.install_pivots (company_id, contract_id, id)
);
create index install_issues_pivot_idx on agronova_private.install_issues (company_id, contract_id, pivot_id, created_at, id);
create index install_issues_open_idx on agronova_private.install_issues (company_id, contract_id, due_on, blocking desc, id) where resolved_at is null;

create table agronova_private.install_documents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  contract_id uuid not null,
  kind text not null check (kind in ('foe', 'coico')),
  filename text not null check (char_length(filename) between 1 and 255),
  mime text not null,
  contents bytea not null check (octet_length(contents) between 1 and 5242880),
  created_at timestamptz not null default now(),
  unique (company_id, contract_id, id),
  foreign key (company_id, contract_id) references public.contracts (company_id, id)
);

create table agronova_private.install_document_pivots (
  company_id uuid not null,
  contract_id uuid not null,
  document_id uuid not null,
  pivot_id uuid not null,
  primary key (company_id, contract_id, document_id, pivot_id),
  foreign key (company_id, contract_id, document_id) references agronova_private.install_documents (company_id, contract_id, id),
  foreign key (company_id, contract_id, pivot_id) references agronova_private.install_pivots (company_id, contract_id, id)
);
create index install_document_pivots_pivot_idx on agronova_private.install_document_pivots (company_id, contract_id, pivot_id, document_id);

create table agronova_private.install_requests (
  company_id uuid not null,
  contract_id uuid not null,
  id uuid not null,
  actor_id uuid not null,
  operation text not null,
  payload jsonb not null,
  result jsonb,
  primary key (company_id, contract_id, id),
  foreign key (company_id, contract_id) references public.contracts (company_id, id),
  foreign key (company_id, actor_id) references public.employees (company_id, id)
);
create index install_requests_actor_idx on agronova_private.install_requests (company_id, actor_id);

alter table agronova_private.install_settings enable row level security;
alter table agronova_private.install_pivots enable row level security;
alter table agronova_private.install_events enable row level security;
alter table agronova_private.install_issues enable row level security;
alter table agronova_private.install_documents enable row level security;
alter table agronova_private.install_document_pivots enable row level security;
alter table agronova_private.install_requests enable row level security;

revoke all on agronova_private.install_settings, agronova_private.install_pivots,
  agronova_private.install_events, agronova_private.install_issues,
  agronova_private.install_documents, agronova_private.install_document_pivots,
  agronova_private.install_requests from public, anon, authenticated, service_role;

create function agronova_private.install_access(p_contract uuid, p_write boolean default false)
returns public.employees language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees;
  v_operator uuid;
begin
  select e.* into v_actor
  from public.contracts c
  join public.employees e on e.company_id = c.company_id
  where c.id = p_contract and c.kind = 'installation' and e.active and e.user_id = auth.uid();
  if not found then
    raise exception 'You do not have permission for this installation contract.' using errcode = '42501';
  end if;

  if p_write then
    perform agronova_private.require_role(v_actor.company_id, array['admin', 'manager', 'employee', 'viewer']);
    select operator_id into v_operator
    from agronova_private.install_settings s
    where s.company_id = v_actor.company_id and s.contract_id = p_contract
    for share;
    if v_operator is distinct from v_actor.id or not exists (
      select 1 from public.employees e
      where e.id = v_actor.id and e.active and e.user_id = auth.uid() and e.role <> 'viewer'
    ) then
      raise exception 'Only the assigned operator can edit this installation contract.' using errcode = '42501';
    end if;
  end if;
  return v_actor;
end
$$;

create function agronova_private.install_can_edit(p_contract uuid, p_actor public.employees)
returns boolean language sql stable set search_path = '' as $$
  select p_actor.role <> 'viewer' and exists (
    select 1 from agronova_private.install_settings s
    where s.company_id = p_actor.company_id and s.contract_id = p_contract and s.operator_id = p_actor.id
  )
$$;

create function public.install_assign_operator(p_contract uuid, p_employee uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
begin
  perform agronova_private.require_role(v_actor.company_id, array['admin'], true);
  if p_employee is not null and not exists (
    select 1 from public.employees e
    where e.company_id = v_actor.company_id and e.id = p_employee
      and e.active and e.user_id is not null and e.role <> 'viewer'
  ) then
    raise exception 'Select an active operator from this company.' using errcode = '22023';
  end if;
  insert into agronova_private.install_settings (company_id, contract_id, operator_id)
  values (v_actor.company_id, p_contract, p_employee)
  on conflict (contract_id) do update set operator_id = excluded.operator_id;
  return p_employee;
end
$$;

create function agronova_private.install_ready(p agronova_private.install_pivots)
returns boolean language sql stable set search_path = '' as $$
  select not p.installed and not p.held and p.prepared is true
    and p.pad_exists is true and p.pad_fit is true and p.transport_on is not null
    and p.data -> 'out_of_scope' is distinct from 'true'::jsonb
    and not exists (
      select 1 from agronova_private.install_issues i
      where i.company_id = p.company_id and i.contract_id = p.contract_id
        and i.pivot_id = p.id and i.resolved_at is null and i.blocking
    )
$$;

create function agronova_private.install_request(
  p_actor public.employees, p_contract uuid, p_request uuid, p_operation text, p_payload jsonb
) returns jsonb language plpgsql set search_path = '' as $$
declare
  v_saved agronova_private.install_requests;
begin
  if p_request is null then
    raise exception 'A submission ID is required.' using errcode = '22023';
  end if;
  insert into agronova_private.install_requests (company_id, contract_id, id, actor_id, operation, payload)
  values (p_actor.company_id, p_contract, p_request, p_actor.id, p_operation, p_payload)
  on conflict do nothing;
  if found then
    return null;
  end if;
  select * into strict v_saved from agronova_private.install_requests r
  where r.company_id = p_actor.company_id and r.contract_id = p_contract and r.id = p_request;
  if (v_saved.actor_id, v_saved.operation, v_saved.payload) is distinct from (p_actor.id, p_operation, p_payload) then
    raise exception 'This submission ID already belongs to a different request.' using errcode = '23505';
  end if;
  return v_saved.result;
end
$$;

create function agronova_private.install_result(
  p_actor public.employees, p_contract uuid, p_request uuid, p_result jsonb
) returns jsonb language plpgsql set search_path = '' as $$
begin
  update agronova_private.install_requests
  set result = p_result
  where company_id = p_actor.company_id and contract_id = p_contract and id = p_request;
  return p_result;
end
$$;

create function agronova_private.install_event(
  p_actor public.employees, p_contract uuid, p_pivot uuid, p_kind text,
  p_payload jsonb, p_source text default null, p_event_on date default null
) returns void language sql volatile set search_path = '' as $$
  insert into agronova_private.install_events
    (company_id, contract_id, pivot_id, actor_id, actor_name, kind, payload, source, event_on)
  values (p_actor.company_id, p_contract, p_pivot, p_actor.id, p_actor.name, p_kind, p_payload, p_source, p_event_on)
$$;

create function public.install_page(
  p_contract uuid, p_search text, p_filter text, p_zone text, p_contractor text,
  p_from date, p_to date, p_offset integer, p_limit integer
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
  v_search text := lower(btrim(coalesce(p_search, '')));
  v_filter text := coalesce(nullif(p_filter, ''), 'all');
begin
  if v_filter not in ('all','missing_date','date_review','electrical_pending','held','ready','issues','commissioned',
       'installed','coico_signed','dry','wet','recorded','remaining','assigned','foe_received','pad_pending')
     or p_from > p_to then
    raise exception 'Invalid installation filters.' using errcode = '22023';
  end if;
  return (
    with filtered as materialized (
      select p.id, p.code, p.zone, p.contractor, p.sector, p.pad, p.serial, p.installed, p.installed_on,
        p.electrical, p.data, p.version, p.held, p.foe_on, p.coico_signed
      from agronova_private.install_pivots p
      where p.company_id = v_actor.company_id and p.contract_id = p_contract
        and (p_zone is null or coalesce(p.zone, '') = p_zone)
        and (p_contractor is null or coalesce(
          case when v_filter = 'installed' and p.installed then coalesce(p.installed_contractor, p.contractor)
            else p.contractor end, '') = p_contractor)
        and (p_from is null or case v_filter when 'commissioned' then p.foe_on when 'dry' then p.dry_on
          when 'wet' then p.wet_on else p.installed_on end >= p_from)
        and (p_to is null or case v_filter when 'commissioned' then p.foe_on when 'dry' then p.dry_on
          when 'wet' then p.wet_on else p.installed_on end <= p_to)
        and (v_search = '' or strpos(lower(concat_ws(' ', p.code, p.pad, p.serial, p.zone, p.contractor)), v_search) > 0
          or (regexp_replace(v_search, '[^[:alnum:]]', '', 'g') <> ''
            and strpos(regexp_replace(lower(coalesce(p.serial, '')), '[^[:alnum:]]', '', 'g'),
              regexp_replace(v_search, '[^[:alnum:]]', '', 'g')) > 0))
        and case v_filter
          when 'missing_date' then p.installed and p.installed_on is null
            and p.data -> 'install_date_review' is distinct from 'true'::jsonb
          when 'date_review' then p.installed and p.installed_on is null
            and p.data -> 'install_date_review' = 'true'::jsonb
          when 'electrical_pending' then p.installed and not p.electrical
          when 'held' then p.held
          when 'ready' then agronova_private.install_ready(p)
          when 'issues' then exists (select 1 from agronova_private.install_issues i where
            i.company_id = p.company_id and i.contract_id = p.contract_id and i.pivot_id = p.id and i.resolved_at is null)
          when 'commissioned' then p.foe_on is not null
          when 'installed' then p.installed
          when 'coico_signed' then p.coico_signed
          when 'dry' then p.dry_on is not null or p.data -> 'dry_recorded' = 'true'::jsonb
          when 'wet' then p.wet_on is not null or p.data -> 'wet_recorded' = 'true'::jsonb
          when 'remaining' then not p.installed
          when 'assigned' then lower(btrim(p.contractor)) not in ('', 'not assigned')
          when 'foe_received' then true
          when 'pad_pending' then not p.installed and (p.pad_exists is not true or p.pad_fit is not true)
          else true
        end
    ), page as (
      select * from filtered order by lower(code), id
      offset greatest(0, coalesce(p_offset, 0)) limit greatest(1, least(200, coalesce(p_limit, 40)))
    )
    select jsonb_build_object('rows', coalesce((select jsonb_agg(to_jsonb(page) order by lower(code), id) from page), '[]'),
      'total', (select count(*) from filtered), 'can_edit', agronova_private.install_can_edit(p_contract, v_actor))
  );
end
$$;

create function public.install_detail(p_contract uuid, p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
  v_pivot agronova_private.install_pivots;
begin
  select * into v_pivot from agronova_private.install_pivots p
  where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.id = p_id;
  if not found then
    raise exception 'Installation point not found.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'pivot', to_jsonb(v_pivot),
    'can_edit', agronova_private.install_can_edit(p_contract, v_actor),
    'events', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.created_at desc, e.id)
      from agronova_private.install_events e
      where e.company_id = v_actor.company_id and e.contract_id = p_contract and e.pivot_id = p_id
    ), '[]'),
    'issues', coalesce((
      select jsonb_agg(to_jsonb(i) || jsonb_build_object('resolved', i.resolved_at is not null)
        order by i.resolved_at nulls first, i.due_on, i.blocking desc, i.id)
      from agronova_private.install_issues i
      where i.company_id = v_actor.company_id and i.contract_id = p_contract and i.pivot_id = p_id
    ), '[]'),
    'documents', coalesce((
      select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'filename', d.filename,
        'mime', d.mime, 'created_at', d.created_at) order by d.created_at desc, d.id)
      from agronova_private.install_document_pivots l
      join agronova_private.install_documents d on (d.company_id, d.contract_id, d.id) =
        (l.company_id, l.contract_id, l.document_id)
      where l.company_id = v_actor.company_id and l.contract_id = p_contract and l.pivot_id = p_id
    ), '[]')
  );
end
$$;

create function public.install_create(
  p_contract uuid, p_request uuid, p_code text, p_zone text, p_sector text, p_pad text,
  p_contractor text, p_serial text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract, true);
  v_point agronova_private.install_pivots;
  v_payload jsonb := jsonb_build_object(
    'code', nullif(agronova_private.trim_text(p_code), ''),
    'zone', nullif(agronova_private.trim_text(p_zone), ''),
    'sector', nullif(agronova_private.trim_text(p_sector), ''),
    'pad', nullif(agronova_private.trim_text(p_pad), ''),
    'contractor', nullif(agronova_private.trim_text(p_contractor), ''),
    'serial', nullif(agronova_private.trim_text(p_serial), '')
  );
  v_result jsonb;
begin
  if v_payload ->> 'code' is null then
    raise exception 'A point code is required.' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_each_text(v_payload) where char_length(value) > 250) then
    raise exception 'Installation identities cannot exceed 250 characters.' using errcode = '22023';
  end if;
  v_result := agronova_private.install_request(v_actor, p_contract, p_request, 'create', v_payload);
  if v_result is not null then
    return v_result;
  end if;
  insert into agronova_private.install_pivots (company_id, contract_id, code, zone, sector, pad, contractor, serial)
  values (v_actor.company_id, p_contract, v_payload ->> 'code', v_payload ->> 'zone',
    v_payload ->> 'sector', v_payload ->> 'pad', v_payload ->> 'contractor', v_payload ->> 'serial')
  returning * into v_point;
  perform agronova_private.install_event(v_actor, p_contract, v_point.id, 'created', v_payload);
  return agronova_private.install_result(v_actor, p_contract, p_request, to_jsonb(v_point));
end
$$;

create function public.install_save(
  p_contract uuid, p_id uuid, p_version integer, p_request uuid, p_patch jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract, true);
  v_old agronova_private.install_pivots;
  v_new agronova_private.install_pivots;
  v_result jsonb;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_event_on date;
  v_field text;
  v_value jsonb;
  v_kind text;
  v_patch jsonb := '{}'::jsonb;
  v_before jsonb;
  v_after jsonb;
begin
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' or octet_length(p_patch::text) > 65536 then
    raise exception 'Provide an installation update object.' using errcode = '22023';
  end if;
  for v_field, v_value in select * from jsonb_each(p_patch) loop
    v_kind := jsonb_typeof(v_value);
    if v_field in ('installed','electrical','held','out_of_scope','prepared','pad_exists','pad_fit','cage','axle') then
      if v_kind <> 'boolean' and (v_kind <> 'null' or v_field in ('installed','electrical','held')) then
        raise exception 'Expected a Boolean for %.', v_field using errcode = '22023';
      end if;
    elsif v_field in ('installed_on','transport_on','checklist_on','zimmatic_on','foe_on','dry_on','wet_on',
        'coico_sent_on','event_on','hold_release_on') then
      if v_kind <> 'null' and (
        v_kind <> 'string' or (v_value #>> '{}') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      ) then
        raise exception 'Expected a date for %.', v_field using errcode = '22023';
      end if;
      if (v_value #>> '{}')::date > v_today then
        raise exception 'Actual event dates cannot be in the future.' using errcode = '22023';
      end if;
    elsif v_field in ('serial','contractor','checklist','supervisor','zimmatic','coico_status','remarks',
        'checklist_notes','foe_notes','committee','ug_members','zimmatic_members','pad_notes','source',
        'hold_release_reference') then
      if v_kind not in ('string','null') or char_length(v_value #>> '{}') > 4000 then
        raise exception 'Expected text of up to 4000 characters for %.', v_field using errcode = '22023';
      end if;
      v_value := coalesce(to_jsonb(nullif(agronova_private.trim_text(v_value #>> '{}'), '')), 'null');
    else
      raise exception 'Unknown installation update field %.', v_field using errcode = '22023';
    end if;
    v_patch := v_patch || jsonb_build_object(v_field, v_value);
  end loop;
  v_result := agronova_private.install_request(v_actor, p_contract, p_request, 'save',
    jsonb_build_object('id', p_id, 'version', p_version, 'patch', v_patch));
  if v_result is not null then
    return v_result;
  end if;

  select * into v_old from agronova_private.install_pivots p
  where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.id = p_id
  for update;
  if not found then
    raise exception 'Installation point not found.' using errcode = 'P0002';
  end if;
  if v_old.version is distinct from p_version then
    perform agronova_private.raise_stale();
  end if;
  v_event_on := (v_patch ->> 'event_on')::date;
  v_new := jsonb_populate_record(v_old, v_patch - 'source' - 'event_on' - 'out_of_scope');
  if v_patch ? 'out_of_scope' then
    v_new.data := jsonb_set(v_new.data, '{out_of_scope}', coalesce(nullif(v_patch -> 'out_of_scope', 'null'), 'false'));
  end if;
  if v_patch ? 'dry_on' then
    v_new.data := jsonb_set(v_new.data, '{dry_recorded}', to_jsonb(v_new.dry_on is not null));
  end if;
  if v_patch ? 'wet_on' then
    v_new.data := jsonb_set(v_new.data, '{wet_recorded}', to_jsonb(v_new.wet_on is not null));
  end if;
  if v_new.installed_on is not null then
    v_new.data := v_new.data - 'install_date_review';
  end if;

  if v_old.held and not v_new.held then
    if v_patch ->> 'hold_release_on' is null or v_patch ->> 'hold_release_reference' is null then
      raise exception 'Releasing a held point requires the date and reference of the release.' using errcode = '22023';
    end if;
  elsif v_patch ?| array['hold_release_on', 'hold_release_reference'] then
    if (v_old.hold_release_on, v_old.hold_release_reference)
      is distinct from (v_new.hold_release_on, v_new.hold_release_reference) then
      raise exception 'Record the release while clearing the hold.' using errcode = '22023';
    end if;
  end if;
  if v_new.installed and not v_old.installed and (v_new.installed_on is null or v_new.held) then
    raise exception 'Confirm the mechanical installation date and release any hold first.' using errcode = '22023';
  end if;
  if (v_new.installed, v_new.installed_on) is distinct from (v_old.installed, v_old.installed_on)
      and v_new.installed_on is not null and not v_new.installed then
    raise exception 'An installation date requires confirmed mechanical installation.' using errcode = '22023';
  end if;
  if v_old.installed_on is not null and v_new.installed and v_new.installed_on is null then
    raise exception 'Keep a date for this confirmed mechanical installation.' using errcode = '22023';
  end if;
  if (v_new.foe_on, v_new.coico_sent_on) is distinct from (v_old.foe_on, v_old.coico_sent_on)
    and v_new.coico_sent_on is not null and (v_new.foe_on is null or v_new.coico_sent_on < v_new.foe_on) then
    raise exception 'COICO can be sent on or after the signed handover date.' using errcode = '22023';
  end if;
  if v_new.foe_on is null and v_old.foe_on is not null and
      (v_old.coico_signed or exists (
        select 1 from agronova_private.install_document_pivots l
        join agronova_private.install_documents d on (d.company_id, d.contract_id, d.id) =
          (l.company_id, l.contract_id, l.document_id)
        where l.company_id = v_actor.company_id and l.contract_id = p_contract and l.pivot_id = p_id and d.kind = 'foe'
      )) then
    raise exception 'Keep the signed handover date for the linked document.' using errcode = '22023';
  end if;
  if v_new.installed and not v_old.installed then
    v_new.installed_contractor := coalesce(v_new.contractor, '');
  elsif v_new.installed and v_old.installed_contractor is null then
    v_new.installed_contractor := coalesce(v_old.contractor, '');
  elsif not v_new.installed and v_old.installed then
    v_new.installed_contractor := null;
  end if;

  -- Keep the import provenance intact and capture only changed operational fields.
  select coalesce(jsonb_object_agg(k, to_jsonb(v_old) -> k), '{}'),
         coalesce(jsonb_object_agg(k, to_jsonb(v_new) -> k), '{}')
  into v_before, v_after
  from jsonb_object_keys(to_jsonb(v_new)) as fields(k)
  where to_jsonb(v_old) -> k is distinct from to_jsonb(v_new) -> k;
  if v_after = '{}'::jsonb then
    return agronova_private.install_result(v_actor, p_contract, p_request, to_jsonb(v_old));
  end if;

  update agronova_private.install_pivots
  set serial = v_new.serial, contractor = v_new.contractor, installed_contractor = v_new.installed_contractor,
    installed = v_new.installed, installed_on = v_new.installed_on, electrical = v_new.electrical,
    held = v_new.held, hold_release_on = v_new.hold_release_on, hold_release_reference = v_new.hold_release_reference,
    prepared = v_new.prepared, pad_exists = v_new.pad_exists, pad_fit = v_new.pad_fit, transport_on = v_new.transport_on,
    cage = v_new.cage, axle = v_new.axle, checklist = v_new.checklist, checklist_on = v_new.checklist_on,
    supervisor = v_new.supervisor, zimmatic = v_new.zimmatic, zimmatic_on = v_new.zimmatic_on, foe_on = v_new.foe_on,
    dry_on = v_new.dry_on, wet_on = v_new.wet_on, coico_status = v_new.coico_status, coico_sent_on = v_new.coico_sent_on,
    remarks = v_new.remarks, checklist_notes = v_new.checklist_notes, foe_notes = v_new.foe_notes,
    committee = v_new.committee, ug_members = v_new.ug_members, zimmatic_members = v_new.zimmatic_members,
    pad_notes = v_new.pad_notes, data = v_new.data, version = v_old.version + 1, updated_at = now()
  where company_id = v_actor.company_id and contract_id = p_contract and id = p_id
  returning * into v_new;
  perform agronova_private.install_event(v_actor, p_contract, p_id, 'updated',
    jsonb_build_object('before', v_before, 'after', v_after, 'version', v_new.version), v_patch ->> 'source', v_event_on);
  return agronova_private.install_result(v_actor, p_contract, p_request, to_jsonb(v_new));
end
$$;

create function public.install_issue(
  p_contract uuid, p_pivot uuid, p_request uuid, p_issue uuid, p_title text,
  p_due date, p_blocking boolean, p_resolve boolean
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract, true);
  v_old agronova_private.install_issues;
  v_issue agronova_private.install_issues;
  v_result jsonb;
  v_title text := nullif(agronova_private.trim_text(p_title), '');
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  if char_length(v_title) > 4000 or (p_issue is null and (v_title is null or p_resolve is true)) then
    raise exception 'An open follow-up requires a title up to 4000 characters.' using errcode = '22023';
  end if;
  v_result := agronova_private.install_request(v_actor, p_contract, p_request, 'issue',
    jsonb_build_object('pivot', p_pivot, 'issue', p_issue, 'title', v_title,
      'due', p_due, 'blocking', p_blocking, 'resolve', p_resolve));
  if v_result is not null then
    return v_result;
  end if;

  perform 1 from agronova_private.install_pivots p
  where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.id = p_pivot for update;
  if not found then
    raise exception 'Installation point not found.' using errcode = 'P0002';
  end if;
  if p_issue is null then
    insert into agronova_private.install_issues (company_id, contract_id, pivot_id, title, due_on, blocking)
    values (v_actor.company_id, p_contract, p_pivot, v_title,
      coalesce(p_due, v_today + case when p_blocking is true then 0 else 1 end), coalesce(p_blocking, false))
    returning * into v_issue;
  else
    select * into v_old from agronova_private.install_issues i
    where i.company_id = v_actor.company_id and i.contract_id = p_contract and i.pivot_id = p_pivot and i.id = p_issue;
    if not found then
      raise exception 'Installation follow-up not found.' using errcode = 'P0002';
    end if;
    update agronova_private.install_issues
    set title = coalesce(v_title, v_old.title), due_on = coalesce(p_due, v_old.due_on),
      blocking = coalesce(p_blocking, v_old.blocking),
      resolved_at = case when p_resolve then coalesce(v_old.resolved_at, now()) else v_old.resolved_at end,
      updated_at = now()
    where company_id = v_actor.company_id and contract_id = p_contract and pivot_id = p_pivot and id = p_issue
    returning * into v_issue;
  end if;
  v_result := to_jsonb(v_issue) || jsonb_build_object('resolved', v_issue.resolved_at is not null);
  perform agronova_private.install_event(v_actor, p_contract, p_pivot, 'issue',
    jsonb_build_object('before', case when p_issue is not null then to_jsonb(v_old) end, 'after', v_result));
  return agronova_private.install_result(v_actor, p_contract, p_request, v_result);
end
$$;

create function public.install_worklist(p_contract uuid, p_offset integer, p_limit integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  return (
    with issue_rows as materialized (
      select i.id, i.pivot_id, p.code, i.title, i.due_on, i.blocking, false as resolved,
        case when i.due_on < v_today then 0 when i.due_on = v_today then 1 else 2 end as urgency
      from agronova_private.install_issues i
      join agronova_private.install_pivots p on (p.company_id, p.contract_id, p.id) =
        (i.company_id, i.contract_id, i.pivot_id)
      where i.company_id = v_actor.company_id and i.contract_id = p_contract and i.resolved_at is null
    ), page as (
      select * from issue_rows order by urgency, blocking desc, due_on, id
      offset greatest(0, coalesce(p_offset, 0)) limit greatest(1, least(200, coalesce(p_limit, 40)))
    )
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(to_jsonb(page) - 'urgency' order by urgency, blocking desc, due_on, id) from page), '[]'),
      'total', (select count(*) from issue_rows),
      'missing_dates', (select count(*) from agronova_private.install_pivots p
        where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.installed and p.installed_on is null
          and p.data -> 'install_date_review' is distinct from 'true'::jsonb),
      'date_review', (select count(*) from agronova_private.install_pivots p
        where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.installed and p.installed_on is null
          and p.data -> 'install_date_review' = 'true'::jsonb),
      'pad_pending', (select count(*) from agronova_private.install_pivots p
        where p.company_id = v_actor.company_id and p.contract_id = p_contract and not p.installed
          and (p.pad_exists is not true or p.pad_fit is not true)),
      'electrical_pending', (select count(*) from agronova_private.install_pivots p
        where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.installed and not p.electrical),
      'can_edit', agronova_private.install_can_edit(p_contract, v_actor)
    )
  );
end
$$;

create function public.install_attach(
  p_contract uuid, p_request uuid, p_kind text, p_pivots uuid[],
  p_filename text, p_mime text, p_base64 text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract, true);
  v_document agronova_private.install_documents;
  v_result jsonb;
  v_pivot uuid;
  v_pivots uuid[];
  v_contents bytea;
  v_filename text := nullif(agronova_private.trim_text(p_filename), '');
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_count integer;
begin
  if p_kind is null or p_kind not in ('foe','coico') or p_mime is null
      or p_mime not in ('application/pdf','image/jpeg','image/png')
      or v_filename is null or char_length(v_filename) > 255 or v_filename ~ '[[:cntrl:]/]' or strpos(v_filename, chr(92)) > 0
      or p_base64 is null or octet_length(p_base64) > 6990508
      or coalesce(cardinality(p_pivots), 0) not between 1 and 2000
      or array_ndims(p_pivots) <> 1 or array_position(p_pivots, null) is not null then
    raise exception 'Provide a PDF, JPEG, or PNG up to 5 MiB and select its installation points.' using errcode = '22023';
  end if;
  v_contents := decode(p_base64, 'base64');
  if octet_length(v_contents) not between 1 and 5242880 then
    raise exception 'Maximum installation document size is 5 MiB.' using errcode = '22023';
  end if;
  select array_agg(distinct id order by id) into v_pivots from unnest(p_pivots) as ids(id);
  v_result := agronova_private.install_request(v_actor, p_contract, p_request, 'attach', jsonb_build_object(
    'kind', p_kind, 'pivots', v_pivots, 'filename', v_filename, 'mime', p_mime,
    'sha256', encode(sha256(v_contents), 'hex')));
  if v_result is not null then
    return v_result;
  end if;

  perform 1 from agronova_private.install_pivots p
  where p.company_id = v_actor.company_id and p.contract_id = p_contract and p.id = any(v_pivots) and p.foe_on is not null
  order by p.id for update;
  get diagnostics v_count = row_count;
  if v_count <> cardinality(v_pivots) then
    raise exception 'Each selected point must belong to this contract and have a signed handover date.' using errcode = '22023';
  end if;
  insert into agronova_private.install_documents (company_id, contract_id, kind, filename, mime, contents)
  values (v_actor.company_id, p_contract, p_kind, v_filename, p_mime, v_contents)
  returning * into v_document;

  insert into agronova_private.install_document_pivots (company_id, contract_id, document_id, pivot_id)
  select v_actor.company_id, p_contract, v_document.id, id from unnest(v_pivots) as ids(id);
  if p_kind = 'coico' then
    update agronova_private.install_pivots
    set coico_signed = true, coico_signed_on = v_today, version = version + 1, updated_at = now()
    where company_id = v_actor.company_id and contract_id = p_contract and id = any(v_pivots) and not coico_signed;
  end if;

  v_result := jsonb_build_object('id', v_document.id, 'kind', p_kind, 'filename', v_filename,
    'mime', p_mime, 'created_at', v_document.created_at);
  foreach v_pivot in array v_pivots loop
    perform agronova_private.install_event(v_actor, p_contract, v_pivot, 'document', v_result, null, v_today);
  end loop;
  return agronova_private.install_result(v_actor, p_contract, p_request, v_result);
end
$$;

create function public.install_document(p_contract uuid, p_document uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
  v_result jsonb;
begin
  select jsonb_build_object('filename', d.filename, 'mime', d.mime, 'base64', replace(encode(d.contents, 'base64'), chr(10), ''))
  into v_result
  from agronova_private.install_documents d
  where d.company_id = v_actor.company_id and d.contract_id = p_contract and d.id = p_document;
  if not found then
    raise exception 'Installation document not found.' using errcode = 'P0002';
  end if;
  return v_result;
end
$$;

create function public.install_set_contractor_group(p_contract uuid, p_contractor text, p_group text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
  v_contractor text := nullif(agronova_private.trim_text(p_contractor), '');
  v_groups jsonb;
begin
  -- Acquire the company lock before the settings row to serialize mapping and operator changes.
  perform agronova_private.require_role(v_actor.company_id, array['admin', 'manager', 'employee'], true);
  perform agronova_private.install_access(p_contract, true);
  if v_contractor is null or (p_group is not null and p_group not in ('ug', 'tanta', 'eldeeb', 'international')) then
    raise exception 'Select a contractor and a valid group.' using errcode = '22023';
  end if;
  if not exists (
    select 1 from agronova_private.install_pivots p where p.company_id = v_actor.company_id and p.contract_id = p_contract
      and (p.contractor = v_contractor or p.installed_contractor = v_contractor)
  ) then
    raise exception 'Installation contractor not found.' using errcode = 'P0002';
  end if;
  update agronova_private.install_settings
  set contractor_groups = case when p_group is null then contractor_groups - v_contractor
    else jsonb_set(contractor_groups, array[v_contractor], to_jsonb(p_group)) end
  where company_id = v_actor.company_id and contract_id = p_contract
  returning contractor_groups into v_groups;
  return v_groups;
end
$$;

revoke all on function
  agronova_private.install_access(uuid, boolean),
  agronova_private.install_can_edit(uuid, public.employees),
  agronova_private.install_ready(agronova_private.install_pivots),
  agronova_private.install_request(public.employees, uuid, uuid, text, jsonb),
  agronova_private.install_result(public.employees, uuid, uuid, jsonb),
  agronova_private.install_event(public.employees, uuid, uuid, text, jsonb, text, date)
from public, anon, authenticated, service_role;

revoke all on function
  public.install_assign_operator(uuid, uuid),
  public.install_page(uuid, text, text, text, text, date, date, integer, integer),
  public.install_detail(uuid, uuid),
  public.install_create(uuid, uuid, text, text, text, text, text, text),
  public.install_save(uuid, uuid, integer, uuid, jsonb),
  public.install_issue(uuid, uuid, uuid, uuid, text, date, boolean, boolean),
  public.install_worklist(uuid, integer, integer),
  public.install_attach(uuid, uuid, text, uuid[], text, text, text),
  public.install_document(uuid, uuid),
  public.install_set_contractor_group(uuid, text, text)
from public, anon, authenticated, service_role;

grant execute on function
  public.install_assign_operator(uuid, uuid),
  public.install_page(uuid, text, text, text, text, date, date, integer, integer),
  public.install_detail(uuid, uuid),
  public.install_create(uuid, uuid, text, text, text, text, text, text),
  public.install_save(uuid, uuid, integer, uuid, jsonb),
  public.install_issue(uuid, uuid, uuid, uuid, text, date, boolean, boolean),
  public.install_worklist(uuid, integer, integer),
  public.install_attach(uuid, uuid, text, uuid[], text, text, text),
  public.install_document(uuid, uuid),
  public.install_set_contractor_group(uuid, text, text)
to authenticated;

commit;
