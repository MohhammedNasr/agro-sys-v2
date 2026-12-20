-- USD supplier settlement in EGP. All money is stored as integer minor units.
begin;
set local lock_timeout='5s';
create index if not exists ap_fx_lookup on agronova_private.finance_journals
 (company_id, (document#>>'{ap_fx,invoice}')) where document ? 'ap_fx';

create or replace function agronova_private.ap_fx_amount(usd text, rate text, digits int)
returns numeric language plpgsql immutable set search_path='' as $$
declare v numeric;
begin
  if (usd ~ '^[1-9][0-9]{0,14}$' and rate ~ '^[0-9]{1,12}([.][0-9]{1,12})?$'
      and digits between 0 and 6) is not true then raise exception 'fx_amount'; end if;
  v:=round(usd::numeric*rate::numeric*power(10::numeric,digits)/100);
  if v<=0 or v>=1000000000000000 then raise exception 'fx_amount'; end if;
  return v;
end $$;
revoke all on function agronova_private.ap_fx_amount(text,text,int) from public,anon,authenticated;

-- Optional original USD amount and transaction rate live on the AP invoice.
create or replace function agronova_private.ap_fx_basis() returns trigger
language plpgsql set search_path='' as $$
declare ledger jsonb;
begin
  if new.body ? 'usd' or new.body ? 'invoiceRate' then
    select config->'ledger' into ledger from agronova_private.finance_setup where company_id=new.company_id;
    if (ledger->>'currency'='EGP' and jsonb_typeof(new.body->'usd')='string'
        and jsonb_typeof(new.body->'invoiceRate')='string'
        and agronova_private.ap_fx_amount(new.body->>'usd',new.body->>'invoiceRate',(ledger->>'scale')::int)
         =(new.body->>'total')::numeric) is not true then raise exception 'fx_basis'; end if;
  end if;
  return new;
end $$;
revoke all on function agronova_private.ap_fx_basis() from public,anon,authenticated;
drop trigger if exists ap_fx_basis on agronova_private.ap_invoices;
create trigger ap_fx_basis before insert or update of body on agronova_private.ap_invoices
 for each row execute function agronova_private.ap_fx_basis();

-- Build the complete journal from the approved bill, never from client line amounts.
create or replace function agronova_private.ap_fx_document(c uuid, x jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  inv agronova_private.ap_invoices%rowtype; cfg jsonb; digits int; orig numeric; cash numeric;
  paid numeric; applied numeric; portion numeric; remaining numeric; booked numeric;
  first_fx jsonb; last_day text; bank text:=x->>'bank'; code text; delta numeric;
  lines jsonb:='[]'; liab jsonb; k jsonb; part numeric; running numeric:=0;
  used numeric:=0; diff numeric; extra numeric:=0; amt numeric; sign_ int;
  id_ text:=x->>'invoice'; day_ text:=x->>'day'; gross numeric;
begin
  if (jsonb_typeof(x)='object' and id_ ~ '^[1-9][0-9]{0,17}$'
    and day_ ~ '^[12][0-9]{3}-[0-9]{2}-[0-9]{2}$' and length(x::text)<1000
    and (x-array['invoice','usd','invoiceRate','paid','rate','day','bank','previous'])='{}'::jsonb)
    is not true or exists(select from jsonb_each(x) e where jsonb_typeof(e.value)<>'string')
    then raise exception 'fx_amount'; end if;
  select i.* into inv from agronova_private.ap_invoices i join agronova_private.finance_journals j
    on j.id=i.journal_id and j.company_id=i.company_id and j.status='final'
    where i.id=id_::bigint and i.company_id=c and i.state='approved';
  if not found then raise exception 'fx_posted'; end if;
  select config into cfg from agronova_private.finance_setup where company_id=c;
  if cfg#>>'{ledger,currency}' is distinct from 'EGP' then raise exception 'fx_basis'; end if;
  digits:=(cfg#>>'{ledger,scale}')::int;
  orig:=agronova_private.ap_fx_amount(x->>'usd',x->>'invoiceRate',digits);
  cash:=agronova_private.ap_fx_amount(x->>'paid',x->>'rate',digits);
  gross:=(x->>'usd')::numeric; paid:=(x->>'paid')::numeric;
  select coalesce(sum((document#>>'{ap_fx,paid}')::numeric),0),
    coalesce(sum((document->>'ap_released')::numeric),0),
    (array_agg(document->'ap_fx' order by id))[1],max(document->>'day')
    into applied,booked,first_fx,last_day from agronova_private.finance_journals
    where company_id=c and document ? 'ap_fx' and document#>>'{ap_fx,invoice}'=id_ and status='final';
  if x->>'previous' is distinct from applied::text then raise exception 'stale'; end if;
  if orig<>(inv.body->>'total')::numeric or
     (coalesce(inv.body->>'usd',first_fx->>'usd',x->>'usd')<>x->>'usd') or
     (coalesce(inv.body->>'invoiceRate',first_fx->>'invoiceRate',x->>'invoiceRate')<>x->>'invoiceRate')
     then raise exception 'fx_basis'; end if;
  if day_::date<greatest((inv.body->>'day')::date,last_day::date) then raise exception 'fx_day'; end if;
  if paid+applied>gross then raise exception 'fx_excess'; end if;
  remaining:=orig-booked;
  portion:=round(orig*(applied+paid)/gross)-booked;
  if portion<=0 or (portion>=remaining and paid+applied<gross) then raise exception 'fx_amount'; end if;
  delta:=cash-portion;
  code:=case when delta>0 then '540001' when delta<0 then '430001' end;
  if (cfg#>>array['values','2',bank,'1']='Asset'
      and coalesce(cfg#>>array['hierarchy','2',bank,'type'],'Detail')='Detail'
      and not coalesce((cfg->'disabled') ? ('2:'||bank),false)) is not true
      then raise exception 'fx_bank'; end if;
  if code is not null and (cfg#>>array['values','2',code,'1']=
      (case when delta>0 then 'Expense' else 'Revenue' end)
      and coalesce(cfg#>>array['hierarchy','2',code,'type'],'Detail')='Detail'
      and not coalesce((cfg->'disabled') ? ('2:'||code),false)) is not true
      then raise exception 'fx_account'; end if;

  -- Preserve all six other segments. Allocate the release across remaining
  -- credits, then allocate the signed FX difference without mixing gain/loss.
  sign_:=sign(delta);
  for liab in
    with outstanding as (
      select l->'codes' as codes,(l->>'cr')::numeric as base
        from jsonb_array_elements(inv.accounting->'lines') l where l->>'cr'<>'0'
      union all
      select l->'codes',-(l->>'dr')::numeric from agronova_private.finance_journals j
        cross join lateral jsonb_array_elements(j.document->'lines') l
        where j.company_id=c and j.document ? 'ap_fx' and j.document#>>'{ap_fx,invoice}'=id_
          and j.status='final' and l->>'ap_part'='liability'
    ) select jsonb_build_object('codes',codes,'base',sum(base)) from outstanding
        group by codes having sum(base)>0 order by codes
  loop
    k:=liab->'codes'; running:=running+(liab->>'base')::numeric;
    part:=round(portion*running/remaining)-used;
    if part=0 then continue; end if;
    used:=used+part;
    diff:=round(abs(delta)*used/portion)-extra;
    extra:=extra+diff; amt:=part+sign_*diff;
    lines:=lines||jsonb_build_array(jsonb_build_object('ap_part','liability','codes',k,
      'dr',part::text,'cr','0','note',inv.body->>'number'));
    if diff>0 then
      lines:=lines||jsonb_build_array(jsonb_build_object('ap_part','fx','codes',jsonb_set(k,'{2}',to_jsonb(code)),
        'dr',case when delta>0 then diff::text else '0' end,'cr',case when delta<0 then diff::text else '0' end,
        'note',case when delta>0 then 'Realized FX loss' else 'Realized FX gain' end));
    end if;
    if amt>0 then
      lines:=lines||jsonb_build_array(jsonb_build_object('ap_part','bank','codes',jsonb_set(k,'{2}',to_jsonb(bank)),
        'dr','0','cr',amt::text,'note',inv.body->>'number'));
    end if;
  end loop;
  if used<>portion or extra<>abs(delta) then raise exception 'unbalanced'; end if;
  return jsonb_build_object('source','AP','kind','payment','ref','APFX-'||id_||'-'||applied::text,
    'unit',inv.body->>'unit','day',day_,'party',inv.accounting->>'party','ap_number',inv.body->>'number',
    'description','USD payment / '||(inv.body->>'number'),'ap_fx',x,'ap_released',portion::text,
    'ap_cash',cash::text,'ap_difference',delta::text,'ap_account',code,'lines',lines);
end $$;
revoke all on function agronova_private.ap_fx_document(uuid,jsonb) from public,anon,authenticated;

-- The normal journal register and bulk GL posting also pass through this guard.
create or replace function agronova_private.ap_fx_guard() returns trigger
language plpgsql set search_path='' as $$
begin
  if tg_op='UPDATE' and old.document ? 'ap_fx' then
    if old.status<>'draft' or new.document->>'ref' is distinct from old.document->>'ref'
       or not (new.document ? 'ap_fx') or (new.status='final' and new.document<>old.document)
       then raise exception 'linked_invoice'; end if;
  elsif new.document ? 'ap_fx' and (tg_op<>'INSERT' or new.status<>'draft') then
    raise exception 'linked_invoice';
  end if;
  if new.document ? 'ap_fx' then
    if new.document is distinct from agronova_private.ap_fx_document(new.company_id,new.document->'ap_fx')
      then raise exception 'linked_invoice'; end if;
  end if;
  return new;
end $$;
revoke all on function agronova_private.ap_fx_guard() from public,anon,authenticated;
drop trigger if exists ap_fx_guard on agronova_private.finance_journals;
create trigger ap_fx_guard before insert or update on agronova_private.finance_journals
 for each row execute function agronova_private.ap_fx_guard();

create or replace function public.finance_ap_fx(p_company uuid,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare doc jsonb; history jsonb; res jsonb; request_ jsonb;
begin
  if not exists(select from public.employees where company_id=p_company and user_id=auth.uid()
     and active and role in ('admin','manager')) then raise exception 'access_denied'; end if;
  if p_action='ap_fx_history' then
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'version',version,'status',status,
      'input',document->'ap_fx','cash',document->>'ap_cash','released',document->>'ap_released',
      'difference',document->>'ap_difference','code',document->>'ap_account') order by id),'[]'::jsonb)
      into history from agronova_private.finance_journals where company_id=p_company and document ? 'ap_fx'
        and document#>>'{ap_fx,invoice}'=p_data->>'invoice';
    return history;
  end if;
  if p_action is distinct from 'ap_fx_save' then raise exception 'unknown_action'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  doc:=agronova_private.ap_fx_document(p_company,p_data->'input');
  if p_data->>'expectedCash' is distinct from doc->>'ap_cash'
     or p_data->>'expectedReleased' is distinct from doc->>'ap_released' then raise exception 'stale'; end if;
  request_:=jsonb_build_object('document',doc,'final',false);
  if p_data->>'id' is not null then
    request_:=request_||jsonb_build_object('id',p_data->'id','version',p_data->'version');
  end if;
  res:=public.finance_workspace(p_company,'save',request_);
  return res;
end $$;
revoke all on function public.finance_ap_fx(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_ap_fx(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
