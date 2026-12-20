begin;

-- The company lock is the same one used by setup changes and GL posting.
-- One purchase line can have multiple receipts. Each receipt is transferred once.
create table agronova_private.finance_items (
  id bigint generated always as identity primary key,
  company_id uuid not null references agronova_private.finance_setup(company_id),
  kind text not null check(kind in ('book','category','pr','order','receipt','asset','event','bank','cash','statement','statement_line')),
  code text not null check(length(btrim(code)) between 1 and 100),
  state text not null, body jsonb not null,
  parent_id bigint, journal_id bigint unique references agronova_private.finance_journals(id),
  version int not null default 1, created_by uuid not null, updated_by uuid not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(company_id,id), foreign key(company_id,parent_id) references agronova_private.finance_items(company_id,id)
);
create unique index finance_item_codes on agronova_private.finance_items(company_id,kind,lower(code));
create index finance_item_lineage on agronova_private.finance_items(company_id,parent_id);
create unique index finance_one_child on agronova_private.finance_items(company_id,kind,parent_id)
  where kind in ('order','asset') and parent_id is not null;
create unique index finance_asset_numbers on agronova_private.finance_items(company_id,lower(body->>'number'))
  where kind='asset' and coalesce(body->>'number','')<>'';
create unique index finance_bank_accounts on agronova_private.finance_items(company_id,(body->'account')) where kind='bank';
create unique index finance_statement_match on agronova_private.finance_items(company_id,(body->>'match')) where kind='statement_line';
alter table agronova_private.finance_items enable row level security;
revoke all on agronova_private.finance_items from public,anon,authenticated;

create function agronova_private.operation_guard() returns trigger language plpgsql set search_path='' as $$
begin
  if tg_op='UPDATE' and old.document ? 'operation_id' then
    if new.document is distinct from old.document or old.status<>'draft' or new.status<>'final'
      then raise exception 'op_locked'; end if;
  elsif new.document ? 'operation_id' and (tg_op<>'INSERT' or not exists(
    select from agronova_private.finance_items i where i.company_id=new.company_id and i.state='accounting'
      and i.id::text=new.document->>'operation_id' and i.journal_id is null))
    then raise exception 'op_locked'; end if;
  return new;
end $$;
create trigger operation_guard before insert or update on agronova_private.finance_journals
  for each row execute function agronova_private.operation_guard();

create function agronova_private.operations_setup_guard() returns trigger language plpgsql set search_path='' as $$
begin
  if exists(select from agronova_private.finance_items f,
      lateral jsonb_each(f.body) a,
      lateral jsonb_array_elements_text(case when a.key in ('account','costAccount','clearing','reserve','expense','offset')
          then a.value else '[]'::jsonb end) with ordinality s(code,pos)
      where f.company_id=new.company_id and
        ((new.config->'values'->((s.pos-1)::text)) ? s.code
         and new.config->'units'->(f.body->>'unit')->>1=a.value->>0) is not true)
    then raise exception 'segment_in_use'; end if;
  return new;
end $$;
create trigger operations_setup_guard before update on agronova_private.finance_setup
  for each row execute function agronova_private.operations_setup_guard();

create function agronova_private.op_line(codes jsonb,amount bigint) returns jsonb language sql immutable set search_path='' as $$
  select jsonb_build_object('codes',codes,'dr',greatest(amount,0)::text,'cr',greatest(-amount,0)::text,'note','')
$$;

-- One stable key per posted journal line, also for AP, AR and GL.
create view agronova_private.cash_ledger as
select f.company_id,f.code bank,j.id journal_id,j.id::text||'/'||l.pos::text as key,
       j.document->>'day' as day,j.document->>'ref' as ref,j.document->>'source' as source,
       ((l.line->>'dr')::bigint-(l.line->>'cr')::bigint)::text as amount
from agronova_private.finance_items f join agronova_private.finance_journals j
  on j.company_id=f.company_id and j.status='final'
cross join lateral jsonb_array_elements(j.document->'lines') with ordinality l(line,pos)
where f.kind='bank' and l.line->'codes'=f.body->'account';
revoke all on agronova_private.cash_ledger from public,anon,authenticated;

create function agronova_private.op_validate_asset(cfg jsonb,b jsonb) returns void language plpgsql set search_path='' as $$
begin
  if (length(btrim(b->>'number')) between 1 and 60 and length(btrim(b->>'description')) between 1 and 160
    and length(btrim(b->>'location')) between 1 and 120 and length(btrim(b->>'category')) between 1 and 60
    and b->>'units' ~ '^[1-9][0-9]{0,5}$' and b->>'life' ~ '^[1-9][0-9]{0,2}$'
    and b->>'day' ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$'
    and b->>'cost' ~ '^[1-9][0-9]{0,14}$' and b->>'residual' ~ '^(0|[1-9][0-9]{0,14})$'
    and (b->>'residual')::bigint<(b->>'cost')::bigint
    and (not b ? 'received' or (b->>'day')::date>=(b->>'received')::date)) is not true
    then raise exception 'op_asset'; end if;
  perform (b->>'day')::date;
  perform agronova_private.ar_account(cfg,b->>'unit',b->'expense','Expense');
end $$;
revoke all on function agronova_private.operation_guard(),agronova_private.operations_setup_guard(),
  agronova_private.op_line(jsonb,bigint),agronova_private.op_validate_asset(jsonb,jsonb) from public,anon,authenticated;

create function public.finance_operations(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); membership text; cfg jsonb; a text:=p_action; b jsonb:=p_data->'body';
  r agronova_private.finance_items; parent agronova_private.finance_items; book agronova_private.finance_items;
  bank agronova_private.finance_items; other agronova_private.finance_items; cat agronova_private.finance_items;
  res jsonb; entry jsonb; lines jsonb; x jsonb; attrs jsonb; debit jsonb; credit jsonb; bank_line record;
  src text; kind_ text; code_ text:=btrim(b->>'code'); next_state text; u text:=b->>'unit';
  action_day text:=b->>'day'; note text; party text; op text:=b->>'action'; header text;
  journal bigint; journal_version int; n int:=0; qty int; total_ bigint:=0; amount bigint;
  cost bigint; accum bigint; life int; used int; salvage bigint;
begin
  select role into membership from public.employees where company_id=p_company and user_id=actor and active;
  if actor is null or membership is null or membership not in ('admin','manager') then raise exception 'access_denied'; end if;
  if a='op_tasks' then
    return jsonb_build_object(
      'journals',(select count(*) from agronova_private.finance_journals where company_id=p_company and status='draft'),
      'bills',(select count(*) from agronova_private.ap_invoices where company_id=p_company and state in ('draft','submitted')),
      'billing',(select count(*) from agronova_private.ar_documents where company_id=p_company and journal_id is null),
      'additions',(select count(*) from agronova_private.finance_items where company_id=p_company and kind='asset' and state in ('new','hold','ready')),
      'purchasing',(select count(*) from agronova_private.finance_items where company_id=p_company and
         ((kind in ('pr','order') and state='open') or (kind='receipt' and state='received' and body->>'type'='asset'))),
      'unmatched',(select count(*) from agronova_private.finance_items where company_id=p_company and kind='statement_line' and state='open')
    );
  elsif a='op_list' then
    select coalesce(jsonb_agg(to_jsonb(t) order by id desc),'[]') into res from (
      select f.id,f.version,f.kind,f.code,f.state,f.body,f.parent_id,f.journal_id,j.status journal_status,
        f.created_at,f.updated_at
      from agronova_private.finance_items f left join agronova_private.finance_journals j
        on j.company_id=f.company_id and j.id=f.journal_id
      where f.company_id=p_company and (p_data->>'before' is null or f.id<(p_data->>'before')::bigint)
      order by f.id desc limit 100) t;
    return res;
  elsif a='op_ledger' then
    select coalesce(jsonb_agg(to_jsonb(t)-'company_id' order by t.journal_id desc,t.key),'[]') into res from (
      select * from agronova_private.cash_ledger l where l.company_id=p_company
      order by l.journal_id desc,l.key limit 250 offset coalesce((p_data->>'offset')::int,0)) t;
    return res;
  end if;
  if a='op_batch' then
    if membership<>'admin' then raise exception 'access_denied'; end if;
    if (op in ('transfer','post','final') and jsonb_array_length(p_data->'rows') between 1 and 200)
       is not true then raise exception 'op_invalid'; end if;
    -- Execute the exact reviewed versions. A stale or ineligible record rolls back the group.
    for x in select value from jsonb_array_elements(p_data->'rows') loop
      perform public.finance_operations(p_company,'op_'||op,
        jsonb_build_object('id',x->'id','version',x->'version','body','{}'::jsonb));
      n:=n+1;
    end loop;
    return jsonb_build_object('count',n);
  end if;
  if a is null or a not in ('op_book','op_category','op_pr','op_order','op_receive','op_transfer','op_prepare',
      'op_add','op_upload','op_post','op_event','op_bank','op_cash','op_statement','op_match','op_auto','op_unmatch','op_final')
      then raise exception 'unknown_action'; end if;
  if membership<>'admin' and a not in ('op_pr','op_add','op_upload','op_prepare','op_cash','op_statement')
      then raise exception 'access_denied'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select config into cfg from agronova_private.finance_setup where company_id=p_company;
  if cfg is null then raise exception 'missing_setup'; end if;
  if (jsonb_typeof(b)='object' and length(b::text)<=12000) is not true then raise exception 'op_invalid'; end if;
  if a in ('op_order','op_receive','op_transfer','op_prepare','op_post','op_event','op_match','op_unmatch','op_final') then
    select * into r from agronova_private.finance_items where company_id=p_company
      and id=(p_data->>'id')::bigint and version=(p_data->>'version')::int;
    if not found then raise exception 'stale'; end if;
  end if;
  if a='op_final' then
    select version into journal_version from agronova_private.finance_journals where company_id=p_company
      and status='draft' and id=r.journal_id and document->>'operation_id'=r.id::text;
    if not found then raise exception 'stale'; end if;
    return public.finance_workspace(p_company,'post',jsonb_build_object('id',r.journal_id,'version',journal_version));
  end if;
  if a in ('op_book','op_category','op_pr','op_order','op_receive','op_bank','op_statement','op_cash') and
      (jsonb_typeof(b->'code')='string' and length(code_) between 1 and 50) is not true then raise exception 'op_invalid'; end if;
  if a in ('op_receive','op_cash','op_event') then
    if (action_day ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$') is not true then raise exception 'op_invalid'; end if;
    perform action_day::date;
  end if;
  if a in ('op_book','op_bank','op_pr') and
    ((cfg->'units') ? u and length(btrim(b->>'description')) between 1 and 160) is not true then raise exception 'op_invalid'; end if;
  if a in ('op_category','op_add','op_upload','op_prepare','op_post','op_event') or (a='op_pr' and b->>'type'='asset') then
    select * into book from agronova_private.finance_items where company_id=p_company and kind='book'
      and code=coalesce(r.body->>'book',b->>'book');
    if not found then raise exception 'op_book'; end if;
    u:=book.body->>'unit';
  end if;

  if a in ('op_book','op_category') then
    perform agronova_private.ar_account(cfg,u,b->'costAccount','Asset');
    perform agronova_private.ar_account(cfg,u,b->'clearing','Asset');
    perform agronova_private.ar_account(cfg,u,b->'reserve','Asset');
    perform agronova_private.ar_account(cfg,u,b->'expense','Expense');
    if b->'costAccount' in (b->'clearing',b->'reserve') or b->'clearing'=b->'reserve'
        then raise exception 'op_distinct'; end if;
    if (b->>'life' ~ '^[1-9][0-9]{0,2}$') is not true then raise exception 'op_asset'; end if;
    attrs:=jsonb_build_object('unit',u,'description',b->>'description','life',b->>'life',
      'costAccount',b->'costAccount','clearing',b->'clearing','reserve',b->'reserve','expense',b->'expense','book',book.code);
    insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
      values(p_company,substr(a,4),code_,'active',attrs,book.id,actor,actor) returning * into r;
  elsif a='op_pr' then
    if (b->>'type' in ('asset','service') and b->>'units' ~ '^[1-9][0-9]{0,5}$'
        and b->>'price' ~ '^[1-9][0-9]{0,14}$' and (b->>'price')::numeric*(b->>'units')::int<1e15
        and (b->>'type'='service' or b->>'unit'=u)) is not true then raise exception 'op_invalid'; end if;
    if b->>'type'='service' then perform agronova_private.ar_account(cfg,u,b->'expense','Expense'); end if;
    attrs:=jsonb_build_object('unit',u,'description',b->>'description','type',b->>'type','units',b->>'units',
      'price',b->>'price','book',book.code,'pr',code_,'project',coalesce(b->>'project',''));
    if book.id is null then attrs:=attrs||jsonb_build_object('expense',b->'expense'); end if;
    insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
      values(p_company,'pr',code_,'open',attrs,actor,actor) returning * into r;
  elsif a='op_order' then
    if r.kind<>'pr' or r.state<>'open' or (length(btrim(b->>'supplier')) between 1 and 160) is not true
      then raise exception 'op_invalid'; end if;
    perform agronova_private.ar_account(cfg,r.body->>'unit',b->'offset','Liability');
    update agronova_private.finance_items set state='ordered',version=version+1,updated_by=actor,updated_at=now() where id=r.id;
    attrs:=r.body||jsonb_build_object('supplier',b->>'supplier','po',code_,'offset',b->'offset','receivedUnits','0');
    insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
      values(p_company,'order',code_,'open',attrs,r.id,actor,actor) returning * into r;
  elsif a='op_receive' then
    if r.kind<>'order' or r.state<>'open' or (b->>'units' ~ '^[1-9][0-9]{0,5}$') is not true then raise exception 'op_invalid'; end if;
    qty:=(r.body->>'receivedUnits')::int+(b->>'units')::int;
    if qty>(r.body->>'units')::int then raise exception 'op_quantity'; end if;
    update agronova_private.finance_items set state=case when qty=(body->>'units')::int then 'received' else 'open' end,
      body=body||jsonb_build_object('receivedUnits',qty::text),version=version+1,updated_at=now(),updated_by=actor where id=r.id;
    u:=r.body->>'unit'; party:=r.body->>'supplier'; amount:=(r.body->>'price')::bigint*(b->>'units')::int;
    if r.body->>'type'='asset' then
      select body->'clearing' into debit from agronova_private.finance_items
        where company_id=p_company and kind='book' and code=r.body->>'book';
    else debit:=r.body->'expense'; end if;
    credit:=r.body->'offset';
    attrs:=r.body||jsonb_build_object('receipt',code_,'received',action_day,'day',action_day,'units',b->>'units',
      'cost',amount::text,'invoice',coalesce(b->>'invoice',''));
    insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
      values(p_company,'receipt',code_,'accounting',attrs,r.id,actor,actor) returning * into r;
    src:='GL';kind_:='manual';header:='Receipt accounting';next_state:='received';
  elsif a='op_transfer' then
    if r.kind<>'receipt' or r.state<>'received' or r.body->>'type'<>'asset' or not exists(
       select from agronova_private.finance_journals j where j.id=r.journal_id and j.company_id=p_company
       and j.document->>'operation_id'=r.id::text and j.status='final') then raise exception 'op_receipt'; end if;
    update agronova_private.finance_items set state='transferred',version=version+1,updated_at=now(),updated_by=actor where id=r.id;
    select * into book from agronova_private.finance_items where company_id=p_company and kind='book' and code=r.body->>'book';
    attrs:=r.body||jsonb_build_object('life',book.body->>'life','residual','0','expense',book.body->'expense','origin','PO');
    insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
      values(p_company,'asset','PO/'||r.code,'new',attrs,r.id,actor,actor) returning * into r;
  elsif a in ('op_add','op_upload','op_prepare') then
    if a='op_upload' and (jsonb_array_length(p_data->'rows') between 1 and 200) is not true then raise exception 'op_invalid'; end if;
    if a='op_prepare' and (r.kind<>'asset' or r.state not in ('new','hold','ready')) then raise exception 'op_locked'; end if;
    for x in select value from jsonb_array_elements(case when a='op_upload' then p_data->'rows' else jsonb_build_array(b) end) loop
      n:=n+1;
      if length(x::text)>12000 then raise exception 'op_invalid'; end if;
      select * into cat from agronova_private.finance_items where company_id=p_company and kind='category'
        and parent_id=book.id and lower(code)=lower(btrim(x->>'category'));
      next_state:=coalesce(x->>'queue','ready');
      if next_state not in ('new','hold','ready') then raise exception 'op_invalid'; end if;
      select jsonb_object_agg(k,coalesce(btrim(x->>k),'')) into attrs from unnest(array[
        'description','number','category','location','employee','serial','tag','manufacturer','model',
        'comments','day','units','cost','life','residual','project','invoice','supplier']) k;
      attrs:=attrs||jsonb_build_object('book',book.code,'unit',u,'costAccount',coalesce(cat.body,book.body)->'costAccount',
        'clearing',coalesce(cat.body,book.body)->'clearing','reserve',coalesce(cat.body,book.body)->'reserve',
        'expense',coalesce(nullif(x->'expense','null'),coalesce(cat.body,book.body)->'expense'),
        'life',coalesce(nullif(attrs->>'life',''),coalesce(cat.body,book.body)->>'life'),
        'residual',coalesce(nullif(attrs->>'residual',''),'0'),'accumulated','0','months',0);
      if a='op_prepare' then
        if r.parent_id is not null then
          if attrs->>'cost'<>r.body->>'cost' or attrs->>'units'<>r.body->>'units' then raise exception 'op_locked'; end if;
          attrs:=r.body||(attrs-'supplier'-'invoice'-'project')||jsonb_build_object('clearing',book.body->'clearing');
        else attrs:=attrs||jsonb_build_object('origin',r.body->>'origin'); end if;
      else attrs:=attrs||jsonb_build_object('origin',case when a='op_add' then 'Manual' else 'Excel' end); end if;
      if attrs->'costAccount'=attrs->'clearing' or attrs->'reserve'=attrs->'clearing' then raise exception 'op_distinct'; end if;
      perform agronova_private.ar_account(cfg,u,attrs->'expense','Expense');
      if next_state='ready' then perform agronova_private.op_validate_asset(cfg,attrs); end if;
      if a='op_prepare' then
        update agronova_private.finance_items set body=attrs,state=next_state,updated_by=actor,updated_at=now(),version=version+1
          where id=r.id returning * into r;
      else
        insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
          values(p_company,'asset',gen_random_uuid()::text,next_state,attrs,actor,actor) returning * into r;
      end if;
    end loop;
  elsif a='op_post' then
    if r.kind<>'asset' or r.state<>'ready' then raise exception 'op_locked'; end if;
    if not exists(select from agronova_private.finance_periods where company_id=p_company and module='FA'
      and month_start=date_trunc('month',(r.body->>'day')::date)) then raise exception 'period_closed'; end if;
    perform agronova_private.op_validate_asset(cfg,r.body);
    debit:=r.body->'costAccount'; credit:=r.body->'clearing'; amount:=(r.body->>'cost')::bigint;
    action_day:=r.body->>'day'; party:=r.body->>'number';
    src:='FA'; kind_:='acquisition'; header:='Asset addition'; next_state:='posted';
    update agronova_private.finance_items set state='accounting',version=version+1 where id=r.id returning * into r;
  elsif a='op_event' then
    if r.kind<>'asset' or r.state<>'posted' or not exists(select from agronova_private.finance_journals
      where company_id=p_company and id=r.journal_id and status='final') then raise exception 'op_locked'; end if;
    if action_day<coalesce(r.body->>'lastDay',r.body->>'day') then raise exception 'op_sequence'; end if;
    if not exists(select from agronova_private.finance_periods where company_id=p_company and module='FA'
      and month_start=date_trunc('month',action_day::date)) then raise exception 'period_closed'; end if;
    cost:=(r.body->>'cost')::bigint; accum:=(r.body->>'accumulated')::bigint; used:=(r.body->>'months')::int;
    life:=(r.body->>'life')::int; salvage:=(r.body->>'residual')::bigint;
    attrs:=r.body||jsonb_build_object('lastDay',action_day);
    party:=r.body->>'number'; next_state:='posted'; src:='FA';
    if op='move' then
      perform agronova_private.ar_account(cfg,u,b->'expense','Expense');
      if (length(btrim(b->>'location')) between 1 and 120) is not true then raise exception 'op_asset'; end if;
      attrs:=attrs||jsonb_build_object('location',b->>'location','employee',b->>'employee','expense',b->'expense');
      src:=null;
    elsif op='adjust' then
      if (b->>'cost' ~ '^[1-9][0-9]{0,14}$' and (b->>'cost')::bigint>salvage+accum and used<life) is not true
        then raise exception 'op_asset'; end if;
      amount:=(b->>'cost')::bigint-cost;
      if amount=0 then raise exception 'op_invalid'; end if;
      attrs:=attrs||jsonb_build_object('cost',b->>'cost');
      debit:=r.body->'costAccount'; credit:=r.body->'clearing'; kind_:='acquisition'; header:='Cost adjustment';
    elsif op='depreciation' then
      if used>=life or left(action_day,7)<>to_char((r.body->>'day')::date + make_interval(months=>used),'YYYY-MM')
        then raise exception 'op_sequence'; end if;
      amount:=round((cost-accum-salvage)::numeric/(life-used))::bigint;
      if amount<=0 then raise exception 'op_asset'; end if;
      debit:=r.body->'expense';credit:=r.body->'reserve';kind_:='depreciation';header:='Depreciation';
      attrs:=attrs||jsonb_build_object('months',used+1,'accumulated',(accum+amount)::text);
    elsif op='disposal' then
      lines:=jsonb_build_array(agronova_private.op_line(r.body->'costAccount',-cost));
      if accum>0 then lines:=lines||jsonb_build_array(agronova_private.op_line(r.body->'reserve',accum)); end if;
      if cost>accum then
        perform agronova_private.ar_account(cfg,u,b->'loss','Expense');
        lines:=lines||jsonb_build_array(agronova_private.op_line(b->'loss',cost-accum));
      end if;
      amount:=cost-accum;kind_:='disposal';header:='Retirement';
    else raise exception 'op_invalid'; end if;
    update agronova_private.finance_items set body=attrs,state=case when op='disposal' then 'retired' else 'posted' end,
      updated_at=now(),updated_by=actor,version=version+1 where id=r.id;
    attrs:=attrs||jsonb_build_object('action',op,'day',action_day,'amount',amount::text,'previousCost',cost::text,
      'previousLocation',r.body->>'location','comments',b->>'comments');
    insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
      values(p_company,'event',gen_random_uuid()::text,case when src is null then 'posted' else 'accounting' end,attrs,r.id,actor,actor)
      returning * into r;
  elsif a='op_bank' then
    perform agronova_private.ar_account(cfg,u,b->'account','Asset');
    if coalesce(b->>'last4','') !~ '^([0-9]{4})?$' then raise exception 'op_invalid'; end if;
    attrs:=jsonb_build_object('unit',u,'description',b->>'description','account',b->'account','branch',b->>'branch','last4',b->>'last4');
    insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
      values(p_company,'bank',code_,'active',attrs,actor,actor) returning * into r;
  else
    select * into bank from agronova_private.finance_items where company_id=p_company and kind='bank'
      and code=coalesce(r.body->>'bank',b->>'bank');
    if not found then raise exception 'op_bank'; end if;
    u:=bank.body->>'unit';
    if a='op_cash' then
      if (op in ('deposit','withdrawal','transfer','fee','interest') and b->>'amount' ~ '^[1-9][0-9]{0,14}$'
        and length(btrim(b->>'description')) between 1 and 160) is not true then raise exception 'op_invalid'; end if;
      amount:=(b->>'amount')::bigint;kind_:=op; party:=bank.code;
      if op='transfer' then
        select * into other from agronova_private.finance_items where company_id=p_company and kind='bank'
          and code=b->>'target' and id<>bank.id and body->>'unit'=u;
        if not found then raise exception 'op_bank'; end if;
        credit:=bank.body->'account';debit:=other.body->'account';
      else
        kind_:=case when op in ('deposit','interest') then 'deposit' else 'withdrawal' end;
        debit:=bank.body->'account';credit:=b->'offset';
        if debit=credit then raise exception 'op_distinct'; end if;
        if op='fee' then perform agronova_private.ar_account(cfg,u,credit,'Expense'); end if;
        if op='interest' then perform agronova_private.ar_account(cfg,u,credit,'Revenue'); end if;
        if kind_='withdrawal' then amount:=-amount; end if;
      end if;
      attrs:=jsonb_build_object('day',action_day,'action',op,'description',b->>'description','unit',u,
        'bank',bank.code,'target',other.code,'amount',b->>'amount');
      insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
        values(p_company,'cash',code_,'accounting',attrs,bank.id,actor,actor) returning * into r;
      src:='CM';header:=op;next_state:='recorded';
    elsif a='op_statement' then
      if (jsonb_array_length(p_data->'rows') between 1 and 1000 and b->>'opening' ~ '^-?[0-9]{1,17}$'
          and b->>'closing' ~ '^-?[0-9]{1,17}$') is not true then raise exception 'op_statement'; end if;
      attrs:=jsonb_build_object('bank',bank.code,'opening',b->>'opening','closing',b->>'closing');
      insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
        values(p_company,'statement',code_,'imported',attrs,bank.id,actor,actor) returning * into parent;
      for x in select value from jsonb_array_elements(p_data->'rows') loop
        n:=n+1;
        if (x->>'amount' ~ '^-?[1-9][0-9]{0,14}$' and length(btrim(x->>'ref')) between 1 and 100
            and x->>'day' ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$') is not true then raise exception 'op_statement'; end if;
        perform (x->>'day')::date;
        total_:=total_+(x->>'amount')::bigint;
        attrs:=jsonb_build_object('bank',bank.code,'statement',code_,'ref',btrim(x->>'ref'),'day',x->>'day','amount',x->>'amount');
        insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
          values(p_company,'statement_line',parent.id||'/'||n,'open',attrs,parent.id,actor,actor) returning * into r;
      end loop;
      if (b->>'opening')::bigint+total_<>(b->>'closing')::bigint then raise exception 'op_statement'; end if;
    elsif a='op_auto' then
      with candidates as (
        select i.id,l.key,count(*) over(partition by i.id) as per_item,count(*) over(partition by l.key) as per_line
        from agronova_private.finance_items i join agronova_private.cash_ledger l on
          l.company_id=i.company_id and l.bank=bank.code and l.day=i.body->>'day' and l.ref=i.body->>'ref' and l.amount=i.body->>'amount'
        where i.company_id=p_company and i.kind='statement_line' and i.state='open' and i.body->>'bank'=bank.code
          and not exists(select from agronova_private.finance_items t where t.company_id=p_company
            and t.kind='statement_line' and t.body->>'match'=l.key))
      update agronova_private.finance_items i set state='matched',body=i.body||jsonb_build_object('match',m.key),
        updated_by=actor,updated_at=now(),version=i.version+1 from candidates m
        where m.per_line=1 and m.per_item=1 and i.id=m.id;
      get diagnostics n=row_count;
    else
      if r.kind<>'statement_line' then raise exception 'op_invalid'; end if;
      attrs:=r.body-'match'; next_state:='open';
      if a='op_match' then
        if r.state<>'open' or not exists(select from agronova_private.cash_ledger l where l.company_id=p_company
          and l.bank=bank.code and l.key=b->>'match' and l.amount=r.body->>'amount') then raise exception 'op_match'; end if;
        attrs:=attrs||jsonb_build_object('match',b->>'match');next_state:='matched';
      elsif r.state<>'matched' then raise exception 'op_match'; end if;
      update agronova_private.finance_items set state=next_state,body=attrs,updated_by=actor,updated_at=now(),version=version+1
        where id=r.id returning * into r;
    end if;
  end if;

  if src is not null then
    if lines is null then
      lines:=jsonb_build_array(agronova_private.op_line(debit,amount),agronova_private.op_line(credit,-amount));
    end if;
    entry:=jsonb_build_object('source',src,'kind',kind_,'ref',case r.kind when 'receipt' then 'RCV/'||r.code
      when 'asset' then 'FA/'||party when 'event' then 'FA/'||r.id||'/'||op else r.code end,
      'description',left(header||' - '||(r.body->>'description'),400),'unit',u,'party',party,'day',action_day,
      'lines',lines,'operation_id',r.id,'category',header);
    journal:=(public.finance_workspace(p_company,'save',jsonb_build_object('document',entry,'final',a='op_event'))->>'id')::bigint;
    if journal is null then raise exception 'op_invalid'; end if;
    update agronova_private.finance_items set journal_id=journal,state=next_state,updated_at=now(),updated_by=actor where id=r.id;
  end if;
  return jsonb_build_object('id',r.id,'version',r.version,'journal_id',journal,'count',n);
end $$;
revoke all on function public.finance_operations(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_operations(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
