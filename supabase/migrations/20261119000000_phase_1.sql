begin;

create schema agronova_private;
revoke all on schema agronova_private from public, anon, authenticated, service_role;

create function agronova_private.trim_text(p_value text) returns text
language sql immutable strict set search_path = ''
as $$
  select regexp_replace(p_value, '^[[:space:]]+|[[:space:]]+$', '', 'g')
$$;

create table public.companies (
  id uuid primary key,
  name text not null check (agronova_private.trim_text(name) <> ''),
  code text not null check (agronova_private.trim_text(code) <> ''),
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now()
);
create unique index companies_code_key
  on public.companies (lower(agronova_private.trim_text(code)));

create table public.employees (
  id uuid primary key,
  company_id uuid not null references public.companies (id),
  user_id uuid references auth.users (id),
  name text not null check (agronova_private.trim_text(name) <> ''),
  email text not null check (agronova_private.trim_text(email) <> ''),
  role text not null check (role in ('admin', 'manager', 'employee', 'viewer')),
  active boolean not null default true,
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  unique (company_id, user_id)
);
create unique index employees_company_email_key
  on public.employees (company_id, lower(agronova_private.trim_text(email)));
create index employees_company_id_idx on public.employees (company_id, id);
create index employees_active_user_idx on public.employees (user_id, company_id) where active;
create index employees_pending_email_idx
  on public.employees (lower(agronova_private.trim_text(email))) where user_id is null and active;

create table public.contracts (
  id uuid primary key,
  company_id uuid not null references public.companies (id),
  reference text not null check (agronova_private.trim_text(reference) <> ''),
  title text not null check (agronova_private.trim_text(title) <> ''),
  client text not null check (agronova_private.trim_text(client) <> ''),
  kind text not null check (kind = 'installation'),
  status text not null check (status in ('draft', 'active', 'closed')),
  scope text not null check (agronova_private.trim_text(scope) <> ''),
  start_date date,
  end_date date,
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  unique (company_id, id),
  check (end_date >= start_date)
);
create unique index contracts_company_reference_key
  on public.contracts (company_id, lower(agronova_private.trim_text(reference)));

create table public.contract_goals (
  id uuid primary key,
  company_id uuid not null,
  contract_id uuid not null,
  title text not null check (agronova_private.trim_text(title) <> ''),
  notes text not null default '',
  due_date date,
  created_at timestamptz not null default now(),
  foreign key (company_id, contract_id) references public.contracts (company_id, id)
);
create index contract_goals_contract_idx on public.contract_goals (contract_id, company_id, id);

create table public.contract_history (
  id uuid primary key,
  company_id uuid not null,
  contract_id uuid not null,
  title text not null check (agronova_private.trim_text(title) <> ''),
  notes text not null default '',
  event_date date not null,
  source text not null check (agronova_private.trim_text(source) <> ''),
  created_at timestamptz not null default now(),
  foreign key (company_id, contract_id) references public.contracts (company_id, id)
);
create index contract_history_contract_idx on public.contract_history (contract_id, event_date, id);

-- Keep original create payloads separate from mutable public rows.
create table agronova_private.create_requests (
  operation text not null,
  id uuid not null,
  payload jsonb not null,
  primary key (operation, id)
);

revoke all on agronova_private.create_requests from public, anon, authenticated, service_role;

create function agronova_private.company_ids(p_roles text[] default null)
returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select e.company_id
  from public.employees e
  where e.user_id = (select auth.uid())
    and e.active
    and (p_roles is null or e.role = any (p_roles))
$$;

alter table public.companies enable row level security;
alter table public.employees enable row level security;
alter table public.contracts enable row level security;
alter table public.contract_goals enable row level security;
alter table public.contract_history enable row level security;

revoke all on public.companies, public.employees, public.contracts,
  public.contract_goals, public.contract_history from public, anon, authenticated, service_role;
grant select on public.companies, public.employees, public.contracts,
  public.contract_goals, public.contract_history to authenticated;

create policy companies_read on public.companies for select to authenticated
using (id in (select agronova_private.company_ids()));
create policy employees_read on public.employees for select to authenticated
using (
  company_id in (select agronova_private.company_ids(array['admin', 'manager']))
  or (
    user_id = (select auth.uid()) and active
  )
);
create policy contracts_read on public.contracts for select to authenticated
using (company_id in (select agronova_private.company_ids()));
create policy goals_read on public.contract_goals for select to authenticated
using (company_id in (select agronova_private.company_ids()));
create policy history_read on public.contract_history for select to authenticated
using (company_id in (select agronova_private.company_ids()));

-- A shared company lock keeps role authorization valid through a write.
-- Employee and company edits take the exclusive lock before checking roles.
create function agronova_private.require_role(
  p_company_id uuid, p_roles text[], p_exclusive boolean default false
) returns void
language plpgsql set search_path = ''
as $$
begin
  -- Reject unauthorized callers before they can take tenant locks.
  if not exists (
    select 1 from public.employees
    where company_id = p_company_id and user_id = auth.uid() and active and role = any (p_roles)
  ) then
    raise exception 'You do not have permission for this company.' using errcode = '42501';
  end if;

  if p_exclusive then
    perform 1 from public.companies where id = p_company_id for no key update;
  else
    perform 1 from public.companies where id = p_company_id for share;
  end if;

  if not exists (
    select 1 from public.employees
    where company_id = p_company_id and user_id = auth.uid() and active and role = any (p_roles)
  ) then
    raise exception 'You do not have permission for this company.' using errcode = '42501';
  end if;
end
$$;

create function agronova_private.accept_create(p_operation text, p_id uuid, p_payload jsonb)
returns boolean
language plpgsql set search_path = ''
as $$
declare
  v_payload jsonb;
begin
  insert into agronova_private.create_requests (operation, id, payload)
  values (p_operation, p_id, p_payload)
  on conflict (operation, id) do nothing;

  if found then
    return true;
  end if;

  select payload into strict v_payload
  from agronova_private.create_requests
  where operation = p_operation and id = p_id;

  if v_payload is distinct from p_payload then
    raise exception 'This submission ID already belongs to a different request.' using errcode = '23505';
  end if;
  return false;
end
$$;

create function agronova_private.raise_stale() returns void
language plpgsql set search_path = ''
as $$
begin
  raise exception 'This record has changed. Reload it before saving again.' using errcode = 'P0001';
end
$$;

create function public.claim_employees() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_email text;
begin
  select lower(agronova_private.trim_text(u.email)) into v_email
  from auth.users u
  where u.id = v_user_id and u.email_confirmed_at is not null and u.email is not null
  for share;

  if v_email is null or v_email = '' then
    return;
  end if;

  -- Lock matches in a consistent order across workspaces and claims.
  with matches as materialized (
    select e.id
    from public.employees e
    where e.user_id is null and e.active
      and lower(agronova_private.trim_text(e.email)) = v_email
      and not exists (
        select 1 from public.employees linked
        where linked.company_id = e.company_id and linked.user_id = v_user_id
      )
    order by e.id
    for update of e
  )
  update public.employees e
  set user_id = v_user_id, version = e.version + 1
  from matches
  where e.id = matches.id;
end
$$;

create function public.create_company(p_id uuid, p_name text, p_code text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_email text;
  v_admin_name text;
  v_name text := agronova_private.trim_text(p_name);
  v_code text := agronova_private.trim_text(p_code);
begin
  select lower(agronova_private.trim_text(u.email)) into v_email
  from auth.users u
  where u.id = v_user_id and u.email_confirmed_at is not null and u.email is not null
  for share;

  if v_email is null or v_email = '' then
    raise exception 'A verified email is required.' using errcode = '42501';
  end if;

  select name into v_admin_name from public.employees
  where user_id = v_user_id and active and role = 'admin'
  order by company_id
  limit 1
  for share;

  if not found then
    raise exception 'Only an active administrator can create a company.' using errcode = '42501';
  end if;

  if agronova_private.accept_create('company', p_id, jsonb_build_array(v_user_id, v_name, v_code)) then
    insert into public.companies (id, name, code) values (p_id, v_name, v_code);
    insert into public.employees (id, company_id, user_id, name, email, role)
    values (gen_random_uuid(), p_id, v_user_id, v_admin_name, v_email, 'admin');
  elsif not exists (
    select 1 from public.employees
    where company_id = p_id and user_id = v_user_id and active and role = 'admin'
  ) then
    raise exception 'You do not have permission for this company.' using errcode = '42501';
  end if;
  return p_id;
end
$$;

create function public.update_company(
  p_id uuid, p_version integer, p_name text, p_code text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
begin
  perform agronova_private.require_role(p_id, array['admin'], true);

  update public.companies
  set name = agronova_private.trim_text(p_name), code = agronova_private.trim_text(p_code),
      version = version + 1
  where id = p_id and version = p_version;

  if not found then
    perform agronova_private.raise_stale();
  end if;
  return p_id;
end
$$;

create function public.create_employee(
  p_id uuid, p_company_id uuid, p_name text, p_email text, p_role text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_name text := agronova_private.trim_text(p_name);
  v_email text := lower(agronova_private.trim_text(p_email));
begin
  perform agronova_private.require_role(p_company_id, array['admin']);

  if agronova_private.accept_create('employee', p_id,
    jsonb_build_array(p_company_id, v_name, v_email, p_role)) then
    insert into public.employees (id, company_id, name, email, role)
    values (p_id, p_company_id, v_name, v_email, p_role);
  end if;
  return p_id;
end
$$;

create function public.update_employee(
  p_id uuid, p_version integer, p_name text, p_role text, p_active boolean
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_employee public.employees%rowtype;
begin
  select company_id into v_employee.company_id from public.employees where id = p_id;
  perform agronova_private.require_role(v_employee.company_id, array['admin'], true);

  select * into strict v_employee from public.employees where id = p_id for update;
  if v_employee.version is distinct from p_version then
    perform agronova_private.raise_stale();
  end if;

  if v_employee.user_id is not null
    and (v_employee.role is distinct from p_role or v_employee.active is distinct from p_active) then
    -- Force stale authorization snapshots to conflict at higher isolation levels.
    -- Membership changes are independent of the company form's edit version.
    update public.companies set version = version where id = v_employee.company_id;
  end if;

  if v_employee.active and v_employee.role = 'admin' and v_employee.user_id is not null
    and (p_role <> 'admin' or not p_active) then
    if not exists (
      select 1 from public.employees
      where company_id = v_employee.company_id and id <> p_id
        and active and role = 'admin' and user_id is not null
    ) then
      raise exception 'Each company must keep at least one active linked administrator.'
        using errcode = '23514';
    end if;
  end if;

  update public.employees
  set name = agronova_private.trim_text(p_name), role = p_role, active = p_active,
      version = version + 1
  where id = p_id;
  return p_id;
end
$$;

create function public.create_contract(
  p_id uuid, p_company_id uuid, p_reference text, p_title text, p_client text,
  p_kind text, p_status text, p_scope text, p_start_date date, p_end_date date
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_reference text := agronova_private.trim_text(p_reference);
  v_title text := agronova_private.trim_text(p_title);
  v_client text := agronova_private.trim_text(p_client);
  v_scope text := agronova_private.trim_text(p_scope);
begin
  perform agronova_private.require_role(p_company_id, array['admin', 'manager']);

  if agronova_private.accept_create('contract', p_id,
    jsonb_build_array(p_company_id, v_reference, v_title, v_client, p_kind,
      p_status, v_scope, p_start_date, p_end_date)) then
    insert into public.contracts (id, company_id, reference, title, client, kind,
      status, scope, start_date, end_date)
    values (p_id, p_company_id, v_reference, v_title, v_client, p_kind,
      p_status, v_scope, p_start_date, p_end_date);
  end if;
  return p_id;
end
$$;

create function public.update_contract(
  p_id uuid, p_version integer, p_reference text, p_title text, p_client text,
  p_status text, p_scope text, p_start_date date, p_end_date date
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_company_id uuid;
begin
  select company_id into v_company_id from public.contracts where id = p_id;
  perform agronova_private.require_role(v_company_id, array['admin', 'manager']);

  update public.contracts
  set reference = agronova_private.trim_text(p_reference),
      title = agronova_private.trim_text(p_title), client = agronova_private.trim_text(p_client),
      status = p_status, scope = agronova_private.trim_text(p_scope),
      start_date = p_start_date, end_date = p_end_date, version = version + 1
  where id = p_id and version = p_version;

  if not found then
    perform agronova_private.raise_stale();
  end if;
  return p_id;
end
$$;

create function public.add_contract_goal(
  p_id uuid, p_contract_id uuid, p_title text, p_notes text, p_due_date date
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_company_id uuid;
  v_title text := agronova_private.trim_text(p_title);
  v_notes text := coalesce(agronova_private.trim_text(p_notes), '');
begin
  select company_id into v_company_id from public.contracts where id = p_contract_id;
  perform agronova_private.require_role(v_company_id, array['admin', 'manager']);

  if agronova_private.accept_create('goal', p_id,
    jsonb_build_array(p_contract_id, v_title, v_notes, p_due_date)) then
    insert into public.contract_goals (id, company_id, contract_id, title, notes, due_date)
    values (p_id, v_company_id, p_contract_id, v_title, v_notes, p_due_date);
  end if;
  return p_id;
end
$$;

create function public.add_contract_history(
  p_id uuid, p_contract_id uuid, p_title text, p_notes text, p_event_date date, p_source text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_company_id uuid;
  v_title text := agronova_private.trim_text(p_title);
  v_notes text := coalesce(agronova_private.trim_text(p_notes), '');
  v_source text := agronova_private.trim_text(p_source);
begin
  select company_id into v_company_id from public.contracts where id = p_contract_id;
  perform agronova_private.require_role(v_company_id, array['admin', 'manager']);

  if agronova_private.accept_create('history', p_id,
    jsonb_build_array(p_contract_id, v_title, v_notes, p_event_date, v_source)) then
    insert into public.contract_history
      (id, company_id, contract_id, title, notes, event_date, source)
    values (p_id, v_company_id, p_contract_id, v_title, v_notes, p_event_date, v_source);
  end if;
  return p_id;
end
$$;

revoke all on all functions in schema agronova_private from public, anon, authenticated, service_role;
grant execute on function agronova_private.company_ids(text[]) to authenticated;

revoke all on function
  public.claim_employees(),
  public.create_company(uuid, text, text),
  public.update_company(uuid, integer, text, text),
  public.create_employee(uuid, uuid, text, text, text),
  public.update_employee(uuid, integer, text, text, boolean),
  public.create_contract(uuid, uuid, text, text, text, text, text, text, date, date),
  public.update_contract(uuid, integer, text, text, text, text, text, date, date),
  public.add_contract_goal(uuid, uuid, text, text, date),
  public.add_contract_history(uuid, uuid, text, text, date, text)
from public, anon, authenticated, service_role;

grant execute on function
  public.claim_employees(),
  public.create_company(uuid, text, text),
  public.update_company(uuid, integer, text, text),
  public.create_employee(uuid, uuid, text, text, text),
  public.update_employee(uuid, integer, text, text, boolean),
  public.create_contract(uuid, uuid, text, text, text, text, text, text, date, date),
  public.update_contract(uuid, integer, text, text, text, text, text, date, date),
  public.add_contract_goal(uuid, uuid, text, text, date),
  public.add_contract_history(uuid, uuid, text, text, date, text)
to authenticated;

commit;
