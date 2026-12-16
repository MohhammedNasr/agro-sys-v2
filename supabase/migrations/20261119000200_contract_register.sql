begin;

create function agronova_private.contract_search_key(p_value text)
returns text
language sql immutable strict
set search_path = ''
return translate(
  regexp_replace(lower(p_value), U&'[\0640\064B-\065F\0670]', '', 'g'),
  'أإآٱىة٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹',
  'اااايه01234567890123456789'
);

revoke all on function agronova_private.contract_search_key(text)
from public, anon, authenticated, service_role;
grant execute on function agronova_private.contract_search_key(text) to authenticated;
grant execute on function agronova_private.trim_text(text) to authenticated;

-- SQL-standard bodies resolve the private helper functions at definition time.
-- Table policies apply to all three reads under the caller's identity.
create function public.list_contract_register(
  p_company_id uuid,
  p_query text,
  p_status text,
  p_sort text,
  p_ascending boolean,
  p_page integer,
  p_page_size integer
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
    select c.*
    from public.contracts c cross join options o
    where c.company_id = p_company_id
      and (p_status is null or c.status = p_status)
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

create function public.count_contracts(p_company_id uuid) returns jsonb
language sql stable security invoker
set search_path = ''
begin atomic
  select coalesce(jsonb_object_agg(status, total), '{}'::jsonb)
  from (
    select c.status, count(*) as total
    from public.contracts c
    where c.company_id = p_company_id
    group by c.status
  ) counts;
end;

create function public.find_contract_reference(p_company_id uuid, p_reference text)
returns jsonb
language sql stable security invoker
set search_path = ''
begin atomic
  select to_jsonb(c)
  from public.contracts c
  where c.company_id = p_company_id
    and lower(agronova_private.trim_text(c.reference)) =
        lower(agronova_private.trim_text(p_reference));
end;

revoke all on function
  public.list_contract_register(uuid, text, text, text, boolean, integer, integer),
  public.count_contracts(uuid),
  public.find_contract_reference(uuid, text)
from public, anon, authenticated, service_role;

grant execute on function
  public.list_contract_register(uuid, text, text, text, boolean, integer, integer),
  public.count_contracts(uuid),
  public.find_contract_reference(uuid, text)
to authenticated;

commit;
