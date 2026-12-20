begin;

-- "bank" remains the cash account used by postings and reconciliation.
-- Existing accounts can be assigned to a branch without changing their IDs.
alter table agronova_private.finance_items drop constraint finance_items_kind_check,
  add constraint finance_items_kind_check check (kind in (
    'book','category','pr','order','receipt','asset','event','bank','cash','statement',
    'statement_line','institution','branch','cm_process'));

-- Preserve the existing, independently permission-checked accounting engine.
alter function public.finance_operations(uuid,text,jsonb) set schema agronova_private;
alter function agronova_private.finance_operations(uuid,text,jsonb) rename to finance_operations_base;
revoke all on function agronova_private.finance_operations_base(uuid,text,jsonb) from public,anon,authenticated;

create function public.finance_operations(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  a text:=p_action;
  b jsonb:=p_data->'body';
  code_ text:=btrim(b->>'code');
  description_ text:=btrim(b->>'description');
  target_ text:=coalesce(b->>'balanceTarget','0');
  group_ text:=btrim(coalesce(b->>'group',''));
  institution agronova_private.finance_items;
  branch agronova_private.finance_items;
  item agronova_private.finance_items;
  attrs jsonb;
  result jsonb;
  end_day text;
  last_day text;
  account_code text;
  statement_code text;
  process_id bigint;
  n integer;
begin
  if a in ('op_institution','op_branch','op_bank','op_bank_details') then
    if actor is null or not exists(select from public.employees
        where company_id=p_company and user_id=actor and active and role='admin')
      then raise exception 'access_denied'; end if;
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
    if not exists(select from agronova_private.finance_setup where company_id=p_company)
      then raise exception 'missing_setup'; end if;
    if (jsonb_typeof(b)='object' and length(b::text)<=12000) is not true
      then raise exception 'op_invalid'; end if;
    if a<>'op_bank_details' and (jsonb_typeof(b->'code')='string' and length(code_) between 1 and 50
        and jsonb_typeof(b->'description')='string' and length(description_) between 1 and 160) is not true
      then raise exception 'op_invalid'; end if;

    if a<>'op_institution' then
      select * into institution from agronova_private.finance_items
        where company_id=p_company and kind='institution' and code=b->>'institution';
      if not found then raise exception 'op_institution'; end if;
    end if;
    if a in ('op_institution','op_branch') then
      if length(b->>'country')>80 or length(b->>'city')>100 then raise exception 'op_invalid'; end if;
      attrs:=jsonb_build_object('description',description_) ||
        case when a='op_branch' then jsonb_build_object('institution',institution.code,'city',b->>'city')
          else jsonb_build_object('country',b->>'country') end;
      insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
        values(p_company,substr(a,4),code_,'active',attrs,institution.id,actor,actor) returning * into item;
    else
      select * into branch from agronova_private.finance_items
        where company_id=p_company and kind='branch' and code=b->>'branchCode' and parent_id=institution.id;
      if not found then raise exception 'op_branch'; end if;
      if target_ !~ '^-?[0-9]{1,17}$' or length(group_)>80 then raise exception 'op_invalid'; end if;
      attrs:=jsonb_build_object('institution',institution.code,'branchCode',branch.code,
        'branch',branch.body->>'description','balanceTarget',target_,'group',group_);
      if a='op_bank' then
        result:=agronova_private.finance_operations_base(p_company,a,p_data);
        update agronova_private.finance_items set parent_id=branch.id, body=body||attrs
          where company_id=p_company and kind='bank' and id=(result->>'id')::bigint returning * into item;
      else
        -- Restrict maintenance to reporting attributes and the branch assignment.
        update agronova_private.finance_items set parent_id=branch.id, body=body||attrs,
          version=version+1,updated_at=now(),updated_by=actor
          where company_id=p_company and kind='bank' and id=(p_data->>'id')::bigint
            and version=(p_data->>'version')::int returning * into item;
        if not found then raise exception 'stale'; end if;
      end if;
    end if;
    return jsonb_build_object('id',item.id,'version',item.version);
  end if;

  result:=agronova_private.finance_operations_base(p_company,a,p_data);
  if a not in ('op_statement','op_auto','op_match','op_unmatch') then return result; end if;

  -- The parent of the returned statement line identifies the imported statement.
  -- Validate before commit so an invalid end date rolls back the entire import.
  account_code:=b->>'bank';
  n:=(result->>'count')::integer;
  if a<>'op_auto' then
    select * into strict item from agronova_private.finance_items
      where company_id=p_company and kind='statement_line' and id=(result->>'id')::bigint;
    account_code:=item.body->>'bank';
    statement_code:=item.body->>'statement';
    if a='op_statement' then
      select max(value->>'day') into last_day from jsonb_array_elements(p_data->'rows');
      end_day:=coalesce(nullif(btrim(b->>'endDay'),''),last_day);
      if end_day !~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$' or end_day<last_day
        then raise exception 'op_statement'; end if;
      perform end_day::date;
      update agronova_private.finance_items set body=body||jsonb_build_object('endDay',end_day)
        where company_id=p_company and kind='statement' and id=item.parent_id;
    else
      n:=1;
    end if;
  end if;

  -- Successful requests share the transaction of their matching/import work.
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
    values(p_company,'cm_process',gen_random_uuid()::text,'completed',
      jsonb_build_object('bank',account_code,'statement',statement_code,'action',substr(a,4),'count',n),
      actor,actor) returning id into process_id;
  return result||jsonb_build_object('process_id',process_id);
end $$;
revoke all on function public.finance_operations(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_operations(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
