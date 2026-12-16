begin;

create function public.list_contract_register(
  p_company_id uuid,
  p_query text,
  p_status text,
  p_sort text,
  p_ascending boolean,
  p_page integer,
  p_page_size integer,
  p_start_from date,
  p_start_to date
) returns jsonb
language sql stable security invoker
set search_path = ''
begin atomic
  with options as (
    select
      agronova_private.contract_search_key(coalesce(p_query, '')) as query,
      greatest(1, least(100, p_page_size)) as size
  ),
  filtered as materialized (
    select c.id, c.company_id, c.reference, c.title, c.client, c.kind, c.status,
      c.start_date, c.end_date, c.version, c.created_at
    from public.contracts c cross join options o
    where c.company_id = p_company_id
      and (p_status is null or c.status = p_status)
      and (p_start_from is null or c.start_date >= p_start_from)
      and (p_start_to is null or c.start_date <= p_start_to)
      and (
        o.query = ''
        or strpos(agronova_private.contract_search_key(c.reference), o.query) > 0
        or strpos(agronova_private.contract_search_key(c.title), o.query) > 0
        or strpos(agronova_private.contract_search_key(c.client), o.query) > 0
      )
  ),
  totals as (select count(*) as total from filtered),
  bounds as (
    select total, o.size,
      least(greatest(0, p_page), greatest(0, (total - 1) / o.size)) as page
    from totals cross join options o
  )
  select jsonb_build_object(
    'total', total,
    'page', page,
    'records', coalesce((
      select jsonb_agg(to_jsonb(rows))
      from (
        select f.*
        from filtered f
        order by
          case when p_ascending then (case p_sort
            when 'title' then agronova_private.contract_search_key(f.title)
            when 'client' then agronova_private.contract_search_key(f.client)
            when 'status' then f.status
            when 'startDate' then null
            else agronova_private.contract_search_key(f.reference)
          end) end collate "C" asc,
          case when not p_ascending then (case p_sort
            when 'title' then agronova_private.contract_search_key(f.title)
            when 'client' then agronova_private.contract_search_key(f.client)
            when 'status' then f.status
            when 'startDate' then null
            else agronova_private.contract_search_key(f.reference)
          end) end collate "C" desc,
          case when p_sort = 'startDate' and p_ascending then f.start_date end asc nulls first,
          case when p_sort = 'startDate' and not p_ascending then f.start_date end desc nulls last,
          f.id asc
        limit bounds.size offset bounds.page * bounds.size
      ) rows
    ), '[]'::jsonb)
  )
  from bounds;
end;

-- Keep the original call signature for existing installed clients, including the scope column.
-- Newer clients fetch the full contract only when opening a file.

create function public.workspace_snapshot(p_preferred uuid, p_claim boolean)
returns jsonb language plpgsql volatile security invoker set search_path = ''
as $$
declare
  result jsonb;
begin
  if p_claim then perform public.claim_employees(); end if;
  select jsonb_build_object(
    'company', to_jsonb(c), 'member', to_jsonb(e),
    'multiple', exists (select 1 from public.companies other where other.id <> c.id),
    'counts', case when e.role in ('admin','manager') then public.count_contracts(c.id) else '{}'::jsonb end
  ) into result
  from public.employees e join public.companies c on c.id = e.company_id
  where e.user_id = (select auth.uid()) and e.active
  order by (c.id = p_preferred) desc nulls last, c.name, c.id
  limit 1;
  return result;
end;
$$;

create function public.search_companies(p_query text)
returns setof public.companies language sql stable security invoker set search_path = ''
begin atomic
  select c.* from public.companies c
  cross join (select agronova_private.contract_search_key(coalesce(p_query,'')) as q) search
  where search.q = '' or strpos(agronova_private.contract_search_key(c.name), search.q) > 0
    or strpos(agronova_private.contract_search_key(c.code), search.q) > 0;
end;

create function public.search_employees(
  p_company_id uuid, p_query text, p_role text, p_active boolean, p_from date, p_to date
) returns setof public.employees language sql stable security invoker set search_path = ''
begin atomic
  select e.* from public.employees e
  cross join (select agronova_private.contract_search_key(coalesce(p_query,'')) as q) search
  where e.company_id = p_company_id
    and (p_role is null or e.role = p_role)
    and (p_active is null or e.active = p_active)
    and (p_from is null or e.created_at >= (p_from::timestamp at time zone 'Africa/Cairo'))
    and (p_to is null or e.created_at < ((p_to + 1)::timestamp at time zone 'Africa/Cairo'))
    and (search.q = '' or strpos(agronova_private.contract_search_key(e.name),search.q)>0
      or strpos(agronova_private.contract_search_key(e.email),search.q)>0);
end;

create function public.search_contract_goals(
  p_company_id uuid, p_contract_id uuid, p_query text, p_from date, p_to date
) returns setof public.contract_goals language sql stable security invoker set search_path = ''
begin atomic
  select r.* from public.contract_goals r
  cross join (select agronova_private.contract_search_key(coalesce(p_query,'')) as q) search
  where r.company_id = p_company_id and r.contract_id = p_contract_id
    and (p_from is null or r.due_date >= p_from)
    and (p_to is null or r.due_date <= p_to)
    and (search.q = '' or strpos(agronova_private.contract_search_key(r.title),search.q)>0
      or strpos(agronova_private.contract_search_key(r.notes),search.q)>0);
end;

create function public.search_contract_history(
  p_company_id uuid, p_contract_id uuid, p_query text, p_from date, p_to date
) returns setof public.contract_history language sql stable security invoker set search_path = ''
begin atomic
  select r.* from public.contract_history r
  cross join (select agronova_private.contract_search_key(coalesce(p_query,'')) as q) search
  where r.company_id = p_company_id and r.contract_id = p_contract_id
    and (p_from is null or r.event_date >= p_from)
    and (p_to is null or r.event_date <= p_to)
    and (search.q = '' or strpos(agronova_private.contract_search_key(r.title),search.q)>0
      or strpos(agronova_private.contract_search_key(r.notes),search.q)>0
      or strpos(agronova_private.contract_search_key(r.source),search.q)>0);
end;

create index contract_company_start on public.contracts(company_id,start_date,id);
create index contract_company_status on public.contracts(company_id,status);
create index employee_company_name on public.employees(company_id,name,id);
create index goal_contract_created on public.contract_goals(company_id,contract_id,created_at,id);
create index history_contract_event on public.contract_history(company_id,contract_id,event_date desc,id);

revoke all on function public.list_contract_register(uuid,text,text,text,boolean,integer,integer,date,date),
  public.workspace_snapshot(uuid,boolean), public.search_companies(text),
  public.search_employees(uuid,text,text,boolean,date,date),
  public.search_contract_goals(uuid,uuid,text,date,date),
  public.search_contract_history(uuid,uuid,text,date,date)
from public, anon, authenticated, service_role;
grant execute on function public.list_contract_register(uuid,text,text,text,boolean,integer,integer,date,date),
  public.workspace_snapshot(uuid,boolean), public.search_companies(text),
  public.search_employees(uuid,text,text,boolean,date,date),
  public.search_contract_goals(uuid,uuid,text,date,date),
  public.search_contract_history(uuid,uuid,text,date,date)
to authenticated;

commit;
