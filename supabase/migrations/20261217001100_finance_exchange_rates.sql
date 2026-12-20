begin;

-- A quote is the ledger-currency amount for one unit of foreign currency.
-- Corrections append a version. The greatest version for a pair/month is current.
create table agronova_private.finance_exchange_rates (
  company_id uuid not null references agronova_private.finance_setup(company_id),
  period date not null check(extract(day from period)=1),
  base_currency text not null check(base_currency ~ '^[A-Z]{3}$'),
  currency text not null check(currency ~ '^[A-Z]{3}$' and currency<>base_currency),
  version integer not null check(version>=1),
  rate numeric not null check(rate>0 and rate<1000000000000 and scale(rate)<=12),
  note text not null default '' check(length(note)<=200),
  created_at timestamptz not null default now(),
  created_by uuid not null,
  primary key(company_id,base_currency,period,currency,version)
);
alter table agronova_private.finance_exchange_rates enable row level security;
revoke all on agronova_private.finance_exchange_rates from public,anon,authenticated;

create function public.finance_exchange_rates(p_company uuid,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  membership text;
  base text;
  code text:=upper(btrim(p_data->>'currency'));
  period_start date;
  current_version integer;
  result jsonb;
begin
  select role into membership from public.employees
    where company_id=p_company and user_id=actor and active;
  if actor is null or membership is null or membership not in ('admin','manager')
    then raise exception 'access_denied'; end if;
  if p_action is null or p_action not in ('fx_list','fx_save') then raise exception 'unknown_action'; end if;
  if p_action='fx_save' then
    if membership<>'admin' then raise exception 'access_denied'; end if;
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  end if;
  select config#>>'{ledger,currency}' into base
    from agronova_private.finance_setup where company_id=p_company;
  if base is null then raise exception 'missing_setup'; end if;
  if base is distinct from p_data->>'base' then raise exception 'fx_base'; end if;
  if (p_data->>'month' ~ '^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])$') is not true
    then raise exception 'fx_period'; end if;
  period_start:=((p_data->>'month')||'-01')::date;

  if p_action='fx_save' then
    if (code ~ '^[A-Z]{3}$' and code<>base and jsonb_typeof(p_data->'currency')='string') is not true
      then raise exception 'fx_currency'; end if;
    if (jsonb_typeof(p_data->'rate')='string' and p_data->>'rate' ~ '^[0-9]{1,12}([.][0-9]{1,12})?$') is not true
      then raise exception 'fx_rate'; end if;
    if (p_data->>'rate')::numeric<=0 then raise exception 'fx_rate'; end if;
    if jsonb_typeof(p_data->'note') is distinct from 'string' or length(p_data->>'note')>200
      then raise exception 'fx_note'; end if;
    select coalesce(max(r.version),0) into current_version
      from agronova_private.finance_exchange_rates r
      where r.company_id=p_company and r.base_currency=base and r.currency=code and r.period=period_start;
    if current_version::text is distinct from p_data->>'version' then raise exception 'stale'; end if;
    insert into agronova_private.finance_exchange_rates
      (company_id,base_currency,period,currency,version,rate,note,created_by)
      values(p_company,base,period_start,code,current_version+1,(p_data->>'rate')::numeric,btrim(p_data->>'note'),actor);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'currency',r.currency,'rate',r.rate::text,'version',r.version,'note',r.note,'created_at',r.created_at)
      order by r.currency,r.version desc),'[]'::jsonb) into result
    from agronova_private.finance_exchange_rates r
    where r.company_id=p_company and r.base_currency=base and r.period=period_start;
  return result;
end $$;
revoke all on function public.finance_exchange_rates(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_exchange_rates(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
