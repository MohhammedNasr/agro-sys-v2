begin;

-- GL and its subledgers share one calendar per company ledger.
create table agronova_private.finance_periods (
  company_id uuid not null references agronova_private.finance_setup(company_id),
  month_start date not null check (extract(day from month_start)=1),
  opened_by uuid not null,
  opened_at timestamptz not null default now(),
  primary key(company_id,month_start)
);
alter table agronova_private.finance_periods enable row level security;
revoke all on agronova_private.finance_periods from public, anon, authenticated;

create function public.finance_periods(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); access_role text; result jsonb; first_day date;
begin
  select role into access_role from public.employees
  where company_id=p_company and user_id=actor and active;
  if actor is null or access_role is null or access_role not in ('admin','manager')
    then raise exception 'access_denied'; end if;
  if p_action='period_open' then
    if access_role<>'admin' then raise exception 'access_denied'; end if;
    if (p_data->>'month' ~ '^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])$') is not true
      then raise exception 'invalid_period'; end if;
    first_day:=((p_data->>'month')||'-01')::date;
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
    if not exists(select from agronova_private.finance_setup where company_id=p_company)
      then raise exception 'missing_setup'; end if;
    insert into agronova_private.finance_periods(company_id,month_start,opened_by)
    values(p_company,first_day,actor) on conflict do nothing;
    if not found then raise exception 'already_open'; end if;
  elsif p_action is distinct from 'period_list' then raise exception 'unknown_action';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'month',to_char(month_start,'YYYY-MM'),'opened_at',opened_at)
    order by month_start desc),'[]'::jsonb) into result
  from agronova_private.finance_periods where company_id=p_company;
  return result;
end $$;
revoke all on function public.finance_periods(uuid,text,jsonb) from public, anon, authenticated;
grant execute on function public.finance_periods(uuid,text,jsonb) to authenticated;

-- Check inserts and transitions from draft to final, including recurring entries.
create function agronova_private.finance_require_open_period() returns trigger
language plpgsql set search_path='' as $$
begin
  if not exists (
    select from agronova_private.finance_periods
    where company_id=new.company_id
      and month_start=date_trunc('month',(new.document->>'day')::date::timestamp)::date
  ) then raise exception 'period_closed'; end if;
  return new;
end $$;
revoke all on function agronova_private.finance_require_open_period() from public, anon, authenticated;
create trigger finance_check_period before insert or update on agronova_private.finance_journals
  for each row when (new.status='final')
  execute function agronova_private.finance_require_open_period();

notify pgrst,'reload schema';
commit;
