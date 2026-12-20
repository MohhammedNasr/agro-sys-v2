begin;

-- Each previously shared opening already allowed all five sources.
-- Keep its original administrator and timestamp on every module copy.
alter table agronova_private.finance_periods
  add column module text not null default 'GL'
    check (module in ('GL','AR','AP','FA','CM'));
alter table agronova_private.finance_periods
  alter column module drop default,
  drop constraint finance_periods_pkey,
  add primary key(company_id,module,month_start);

insert into agronova_private.finance_periods(company_id,module,month_start,opened_by,opened_at)
select p.company_id, m.code, p.month_start, p.opened_by, p.opened_at
from agronova_private.finance_periods p
cross join (values ('AR'),('AP'),('FA'),('CM')) m(code)
where p.module='GL';

create or replace function public.finance_periods(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); access_role text; result jsonb; first_day date;
  selected_module text:=p_data->>'module';
begin
  select role into access_role from public.employees
  where company_id=p_company and user_id=actor and active;
  if actor is null or access_role is null or access_role not in ('admin','manager')
    then raise exception 'access_denied'; end if;

  if p_action='period_overview' then
    selected_module:=null;
  elsif p_action in ('period_list','period_open') then
    -- Older GL clients can still read their own calendar. Never infer a write target.
    if p_action='period_list' and selected_module is null then selected_module:='GL'; end if;
    if selected_module is null or selected_module not in ('GL','AR','AP','FA','CM')
      then raise exception 'invalid_module'; end if;
  else raise exception 'unknown_action';
  end if;

  if p_action='period_open' then
    if access_role<>'admin' then raise exception 'access_denied'; end if;
    if (p_data->>'month' ~ '^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])$') is not true
      then raise exception 'invalid_period'; end if;
    first_day:=((p_data->>'month')||'-01')::date;
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
    if not exists(select from agronova_private.finance_setup where company_id=p_company)
      then raise exception 'missing_setup'; end if;
    insert into agronova_private.finance_periods(company_id,module,month_start,opened_by)
    values(p_company,selected_module,first_day,actor) on conflict do nothing;
    if not found then raise exception 'already_open'; end if;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'module',p.module,'month',to_char(p.month_start,'YYYY-MM'),'opened_at',p.opened_at)
    order by p.month_start desc,p.module),'[]'::jsonb) into result
  from agronova_private.finance_periods p
  where p.company_id=p_company and (selected_module is null or p.module=selected_module);
  return result;
end $$;

-- Both direct postings and draft transitions use the persisted journal source,
-- including a subledger draft posted through the GL review screen.
create or replace function agronova_private.finance_require_open_period() returns trigger
language plpgsql set search_path='' as $$
begin
  if not exists (
    select from agronova_private.finance_periods p
    where p.company_id=new.company_id and p.module=(new.document->>'source')
      and p.month_start=date_trunc('month',(new.document->>'day')::date::timestamp)::date
  ) then raise exception 'period_closed'; end if;
  return new;
end $$;

notify pgrst,'reload schema';
commit;
