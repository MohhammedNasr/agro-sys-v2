begin;

-- Keep setup drafts out of every existing operational lookup (kind = 'book').
-- A draft becomes the active book in place, keeping its ID and audit columns.
alter table agronova_private.finance_items drop constraint finance_items_kind_check,
  add constraint finance_items_kind_check check (kind in (
    'book','book_draft','category','pr','order','receipt','asset','event','bank',
    'cash','statement','statement_line','institution','branch','cm_process'));
create unique index finance_book_names on agronova_private.finance_items(company_id,lower(code))
  where kind in ('book','book_draft');

-- Incomplete choices in a draft must not lock the chart of accounts.
create or replace function agronova_private.operations_setup_guard()
returns trigger language plpgsql set search_path='' as $$
begin
  if exists(select from agronova_private.finance_items f,
      lateral jsonb_each(f.body) a,
      lateral jsonb_array_elements_text(case when a.key in ('account','costAccount','clearing','reserve','expense','offset')
          then a.value else '[]'::jsonb end) with ordinality s(code,pos)
      where f.company_id=new.company_id and f.kind<>'book_draft' and
        ((new.config->'values'->((s.pos-1)::text)) ? s.code
         and new.config->'units'->(f.body->>'unit')->>1=a.value->>0) is not true)
    then raise exception 'segment_in_use'; end if;
  if exists(select from agronova_private.finance_items f
      where f.company_id=new.company_id and f.kind='book' and f.body ? 'ledger'
        and ((f.body->'ledger')-'name') is distinct from ((new.config->'ledger')-'name'))
    then raise exception 'op_book_ledger'; end if;
  return new;
end $$;

alter function public.finance_operations(uuid,text,jsonb) set schema agronova_private;
alter function agronova_private.finance_operations(uuid,text,jsonb) rename to finance_operations_pre_books;
revoke all on function agronova_private.finance_operations_pre_books(uuid,text,jsonb) from public,anon,authenticated;

create function public.finance_operations(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  b jsonb:=p_data->'body';
  cfg jsonb;
  item agronova_private.finance_items;
  activate boolean:=p_action in ('op_book','op_book_activate');
  name_ text:=btrim(b->>'code');
  descr text:=btrim(coalesce(b->>'description',''));
  unit_ text:=b->>'unit';
  dt text:=b->>'startDate';
  life_ text:=coalesce(b->>'life','');
  min_cost text:=coalesce(nullif(b->>'minCost',''),'0');
  min_units text:=coalesce(nullif(b->>'minUnits',''),'0');
  attrs jsonb;
  k text;
  kind_ text;
  state_ text;
begin
  if p_action is null or p_action not in ('op_book','op_book_draft','op_book_activate') then
    return agronova_private.finance_operations_pre_books(p_company,p_action,p_data);
  end if;
  if actor is null or not exists(select from public.employees where company_id=p_company
          and user_id=actor and active and role='admin') then raise exception 'access_denied'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select config into cfg from agronova_private.finance_setup where company_id=p_company;
  if cfg is null then raise exception 'missing_setup'; end if;
  if (jsonb_typeof(b)='object' and length(b::text)<=12000 and jsonb_typeof(b->'code')='string'
      and length(name_) between 1 and 50 and jsonb_typeof(b->'unit')='string' and (cfg->'units') ? unit_
      and (not b ? 'description' or jsonb_typeof(b->'description')='string') and length(descr)<=160
      and coalesce(b->>'bookType','corporate')='corporate') is not true then raise exception 'op_invalid'; end if;
  if (dt ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$') is not true then raise exception 'op_start_date'; end if;
  begin
    perform dt::date;
  exception when datetime_field_overflow or invalid_datetime_format then
    raise exception 'op_start_date';
  end;
  if b->'ledger' is distinct from cfg->'ledger' then raise exception 'op_book_ledger'; end if;
  if (cfg->'disabled') ? ('0:'||(cfg->'units'->unit_->>1)) then raise exception 'disabled_segment'; end if;
  if min_cost !~ '^(0|[1-9][0-9]{0,14})$' or min_units !~ '^(0|[1-9][0-9]{0,5})$'
    then raise exception 'op_book_rules'; end if;
  if (life_<>'' and life_ !~ '^[1-9][0-9]{0,2}$') or (activate and (life_='' or descr=''))
    then raise exception 'op_asset'; end if;

  if p_data ? 'id' or p_data ? 'version' then
    select * into item from agronova_private.finance_items where company_id=p_company
      and kind='book_draft' and state='draft' and id=(p_data->>'id')::bigint
      and version=(p_data->>'version')::int for update;
    if not found then raise exception 'stale'; end if;
  end if;
  if exists(select from agronova_private.finance_items f where f.company_id=p_company
      and f.kind in ('book','book_draft') and lower(f.code)=lower(name_) and f.id is distinct from item.id)
    then raise exception 'op_book_duplicate'; end if;

  attrs:=jsonb_build_object('bookType','corporate','ledger',cfg->'ledger','unit',unit_,
    'startDate',dt,'description',descr,'life',life_,'minCost',min_cost,'minUnits',min_units);
  foreach k in array array['costAccount','clearing','reserve','expense'] loop
    if not activate and (b->k is null or b->k in ('null'::jsonb,'[]'::jsonb)) then continue; end if;
    if jsonb_typeof(b->k) is distinct from 'array' then raise exception 'ar_account'; end if;
    perform agronova_private.ar_account(cfg,unit_,b->k,case when k='expense' then 'Expense' else 'Asset' end);
    attrs:=attrs||jsonb_build_object(k,b->k);
  end loop;
  if attrs->'costAccount' in (attrs->'clearing',attrs->'reserve') or attrs->'clearing'=attrs->'reserve'
    then raise exception 'op_distinct'; end if;

  kind_:=case when activate then 'book' else 'book_draft' end;
  state_:=case when activate then 'active' else 'draft' end;
  if item.id is null then
    insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
      values(p_company,kind_,name_,state_,attrs,actor,actor) returning * into item;
  else
    update agronova_private.finance_items set kind=kind_,code=name_,state=state_,body=attrs,
      updated_by=actor,updated_at=now(),version=version+1 where id=item.id returning * into item;
  end if;
  return jsonb_build_object('id',item.id,'version',item.version,'code',item.code,'state',item.state);
end $$;

-- Enforce the book independently of the client and the module period gate.
-- Legacy books retain their historical eligibility. No dates are invented.
create function agronova_private.asset_book_guard() returns trigger
language plpgsql set search_path='' as $$
declare
  book jsonb;
  dt text:=nullif(new.body->>'day','');
  qty bigint;
  amount bigint;
  remaining bigint;
begin
  if new.kind in ('pr','receipt') and new.body->>'type'='service' then return new; end if;
  select body into book from agronova_private.finance_items
    where company_id=new.company_id and kind='book' and state='active' and code=new.body->>'book';
  if book is null then raise exception 'op_book'; end if;
  if not book ? 'startDate' then return new; end if;
  if dt is not null and dt::date < (book->>'startDate')::date then raise exception 'op_before_book'; end if;
  if new.kind='pr' or (new.kind='receipt' and new.state='accounting')
      or (new.kind='asset' and new.state in ('ready','accounting')) then
    qty:=(new.body->>'units')::bigint;
    amount:=case when new.kind='pr' then qty*(new.body->>'price')::bigint else (new.body->>'cost')::bigint end;
    if qty < (book->>'minUnits')::bigint or amount < (book->>'minCost')::bigint
      then raise exception 'op_threshold'; end if;
    if new.kind='receipt' then
      -- A partial receipt must leave either zero or a capitalizable remainder.
      select (body->>'units')::bigint-(body->>'receivedUnits')::bigint into remaining
        from agronova_private.finance_items where company_id=new.company_id and id=new.parent_id and kind='order';
      if remaining>0 and (remaining < (book->>'minUnits')::bigint or
          remaining*(new.body->>'price')::bigint < (book->>'minCost')::bigint)
        then raise exception 'op_threshold'; end if;
    end if;
  end if;
  return new;
end $$;
create trigger asset_book_guard before insert or update on agronova_private.finance_items
  for each row when (new.kind in ('pr','receipt','asset','event'))
  execute function agronova_private.asset_book_guard();

revoke all on function agronova_private.asset_book_guard(), public.finance_operations(uuid,text,jsonb)
  from public,anon,authenticated;
grant execute on function public.finance_operations(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
