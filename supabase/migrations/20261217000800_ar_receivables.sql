begin;

-- Customer control accounts and the business unit are fixed once used.
-- Amounts exchanged with Flutter are integer strings in ledger minor units.
create table agronova_private.ar_customers(
  id bigint generated always as identity primary key,
  company_id uuid not null references agronova_private.finance_setup(company_id),
  profile jsonb not null, version int not null default 1,
  updated_at timestamptz not null default now(), updated_by uuid not null,
  unique(company_id,id)
);
create unique index ar_customer_number on agronova_private.ar_customers(company_id,lower(profile->>'code'));

create table agronova_private.ar_documents(
  id bigint generated always as identity primary key, company_id uuid not null,
  customer_id bigint not null, version int not null default 1,
  customer_version int not null,
  kind text not null check(kind in ('invoice','debit','credit','receipt','recognition','reversal')),
  body jsonb not null, amount bigint not null check(amount>0),
  journal_id bigint unique references agronova_private.finance_journals(id),
  parent_id bigint, created_at timestamptz not null default now(), created_by uuid not null,
  updated_at timestamptz not null default now(), updated_by uuid not null,
  unique(company_id,id),
  foreign key(company_id,customer_id) references agronova_private.ar_customers(company_id,id),
  foreign key(company_id,parent_id) references agronova_private.ar_documents(company_id,id)
);
create unique index ar_document_number on agronova_private.ar_documents(company_id,lower(body->>'number'));
create index ar_documents_customer on agronova_private.ar_documents(company_id,customer_id);
create index ar_related on agronova_private.ar_documents(company_id,parent_id);
create unique index ar_one_reversal on agronova_private.ar_documents(company_id,parent_id) where kind='reversal';

create table agronova_private.ar_applications(
  id bigint generated always as identity primary key, company_id uuid not null,
  source_id bigint not null, target_id bigint not null,
  amount bigint not null check(amount>0), applied_by uuid not null, applied_at timestamptz not null default now(),
  foreign key(company_id,source_id) references agronova_private.ar_documents(company_id,id),
  foreign key(company_id,target_id) references agronova_private.ar_documents(company_id,id)
);
create index ar_applied_from on agronova_private.ar_applications(company_id,source_id);
create index ar_applied_to on agronova_private.ar_applications(company_id,target_id);
alter table agronova_private.ar_customers enable row level security;
alter table agronova_private.ar_documents enable row level security;
alter table agronova_private.ar_applications enable row level security;
revoke all on agronova_private.ar_customers,agronova_private.ar_documents,agronova_private.ar_applications
  from public,anon,authenticated;

-- Reversals preserve application history and reopen the related invoices.
create view agronova_private.ar_items as
select d.*, j.status as journal_status, s.reversed,
  case when d.journal_id is null or s.reversed or d.kind in ('recognition','reversal') then 0
    else d.amount-coalesce(a.used,0) end as remaining,
  case when d.journal_id is not null and d.kind='invoice' and d.body ? 'deferred'
    then d.amount-coalesce(s.recognized,0) else 0 end as deferred,
  coalesce(a.history,'[]'::jsonb) as applications
from agronova_private.ar_documents d
left join agronova_private.finance_journals j on j.company_id=d.company_id and j.id=d.journal_id
cross join lateral (
  select count(*) filter(where kind='reversal')>0 as reversed,
    sum(amount) filter(where kind='recognition') as recognized
  from agronova_private.ar_documents x where x.company_id=d.company_id and x.parent_id=d.id
) s
cross join lateral (
  select sum(t.amount) filter(where r.id is null) as used,
    jsonb_agg(jsonb_build_object('number',o.body->>'number','amount',t.amount::text,
      'reversed',r.id is not null,'date',t.applied_at) order by t.id) as history
  from agronova_private.ar_applications t
  join agronova_private.ar_documents o on o.company_id=t.company_id and o.id=
    case when d.id=t.target_id then t.source_id else t.target_id end
  left join agronova_private.ar_documents r on r.company_id=t.company_id and r.parent_id=t.source_id and r.kind='reversal'
  where t.company_id=d.company_id and (t.source_id=d.id or t.target_id=d.id)
) a;
revoke all on agronova_private.ar_items from public,anon,authenticated;

create function agronova_private.ar_account(cfg jsonb,unit_code text,codes jsonb,account_type text) returns void
language plpgsql set search_path='' as $$
declare i int;
begin
  if (jsonb_typeof(codes)='array' and jsonb_array_length(codes)=7 and codes->>0=cfg->'units'->unit_code->>1
      and cfg#>>array['values','2',codes->>2,'1']=account_type) is not true then raise exception 'ar_account'; end if;
  for i in 0..6 loop
    if (jsonb_typeof(codes->i)='string' and (cfg->'values'->(i::text)) ? (codes->>i)) is not true
      then raise exception 'unknown_segment'; end if;
    if (cfg->'disabled') ? (i::text||':'||(codes->>i)) then raise exception 'disabled_segment'; end if;
  end loop;
end $$;

-- Protect unposted customer accounts even before the first finance journal.
create function agronova_private.ar_setup_guard() returns trigger language plpgsql set search_path='' as $$
begin
  if exists (
    select from (
      select profile->>'unit' as unit,profile->'account' as codes from agronova_private.ar_customers where company_id=new.company_id
      union all
      select c.profile->>'unit',v.codes from agronova_private.ar_documents d
      join agronova_private.ar_customers c on c.company_id=d.company_id and c.id=d.customer_id
      cross join lateral (values(d.body->'account'),(d.body->'deferred')) v(codes)
      where d.company_id=new.company_id and d.journal_id is null and v.codes is not null
    ) l, lateral jsonb_array_elements_text(l.codes) with ordinality seg(code,pos)
    where (new.config->'units'->l.unit->>1=l.codes->>0 and
      (new.config->'values'->((seg.pos-1)::text)) ? seg.code) is not true
  ) then raise exception 'segment_in_use'; end if;
  return new;
end $$;
create trigger ar_setup_guard before update on agronova_private.finance_setup
for each row execute function agronova_private.ar_setup_guard();

-- Only the AR completion path can attach a journal. Reserve the journal id
-- before insertion and use a deferred foreign key for that one transaction.
alter table agronova_private.ar_documents alter constraint ar_documents_journal_id_fkey deferrable initially deferred;
create function agronova_private.ar_journal_guard() returns trigger language plpgsql set search_path='' as $$
begin
  if tg_op='UPDATE' and old.document ? 'ar_document_id' then
    if new.document is distinct from old.document or new.status<>'final' or old.status<>'draft'
      then raise exception 'ar_locked'; end if;
    if exists (select from agronova_private.ar_documents d join agronova_private.ar_documents p
        on p.company_id=d.company_id and p.id=d.parent_id
        join agronova_private.finance_journals j on j.id=p.journal_id
        where d.company_id=new.company_id and d.journal_id=new.id and j.status<>'final')
      then raise exception 'ar_parent'; end if;
  elsif new.document ? 'ar_document_id' and (tg_op<>'INSERT' or new.status<>'draft' or not exists(
     select from agronova_private.ar_documents d where d.company_id=new.company_id and d.journal_id=new.id
       and d.id::text=new.document->>'ar_document_id'))
    then raise exception 'ar_locked'; end if;
  return new;
end $$;
create trigger ar_journal_guard before insert or update on agronova_private.finance_journals
for each row execute function agronova_private.ar_journal_guard();
revoke all on function agronova_private.ar_account(jsonb,text,jsonb,text),
  agronova_private.ar_setup_guard(),agronova_private.ar_journal_guard() from public,anon,authenticated;

create function public.finance_ar(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); membership text; cfg jsonb; result jsonb;
  b jsonb:=p_data->'body'; profile jsonb; unit_code text; k text; amt bigint;
  cust agronova_private.ar_customers; item agronova_private.ar_items; target agronova_private.ar_items;
  doc agronova_private.ar_documents; dr jsonb; cr jsonb; j_id bigint; number_ text;
begin
  select role into membership from public.employees where company_id=p_company and user_id=actor and active;
  if actor is null or membership is null or membership not in ('admin','manager') then raise exception 'access_denied'; end if;
  if p_action='ar_customers' then
    select coalesce(jsonb_agg(to_jsonb(t) order by id desc),'[]') into result from (
      select id,version,c.profile from agronova_private.ar_customers c where company_id=p_company
        and (p_data->>'before' is null or id<(p_data->>'before')::bigint) order by id desc limit 100
    ) t;
    return result;
  elsif p_action='ar_documents' then
    select coalesce(jsonb_agg(to_jsonb(t) order by id desc),'[]') into result from (
      select id,version,customer_id,kind,body,journal_id,journal_status,parent_id,created_at,
        remaining::text,deferred::text,reversed,applications from agronova_private.ar_items
      where company_id=p_company and (p_data->>'before' is null or id<(p_data->>'before')::bigint)
      order by id desc limit 100
    ) t;
    return result;
  end if;
  if p_action is null or p_action not in ('ar_customer_save','ar_save','ar_complete','ar_apply','ar_recognize','ar_reverse')
    then raise exception 'unknown_action'; end if;
  if membership<>'admin' and p_action in ('ar_complete','ar_apply','ar_recognize','ar_reverse') then raise exception 'access_denied'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select config into cfg from agronova_private.finance_setup where company_id=p_company;
  if cfg is null then raise exception 'missing_setup'; end if;
  if length(p_data::text)>12000 then raise exception 'ar_invalid'; end if;
  if p_action='ar_customer_save' then
    unit_code:=b->>'unit';
    if (jsonb_typeof(b)='object' and jsonb_typeof(b->'name')='string' and length(btrim(b->>'name')) between 1 and 160
      and jsonb_typeof(b->'code')='string' and length(btrim(b->>'code')) between 1 and 40
      and jsonb_typeof(b->'unit')='string' and jsonb_typeof(b->'active')='boolean'
      and jsonb_typeof(b->'terms')='number' and b->>'terms' ~ '^[0-9]{1,3}$'
      and jsonb_typeof(b->'limit')='string' and b->>'limit' ~ '^(0|[1-9][0-9]{0,14})$'
      and jsonb_typeof(b->'sites')='array' and jsonb_array_length(b->'sites') between 1 and 30
      and jsonb_typeof(b->'phone')='string' and length(b->>'phone')<=60
      and jsonb_typeof(b->'tax')='string' and length(b->>'tax')<=60) is not true then raise exception 'ar_customer'; end if;
    if exists (select from jsonb_array_elements(b->'sites') s
      where (jsonb_typeof(s->'name')='string' and length(btrim(s->>'name')) between 1 and 100
        and jsonb_typeof(s->'address')='string' and length(s->>'address')<=250) is not true)
      or exists (select from jsonb_array_elements(b->'sites') s group by lower(btrim(s->>'name')) having count(*)>1)
      then raise exception 'invalid_site'; end if;
    perform agronova_private.ar_account(cfg,unit_code,b->'account','Asset');
    b:=b||jsonb_build_object('code',btrim(b->>'code'),'name',btrim(b->>'name'));
    if p_data->>'id' is null then
      insert into agronova_private.ar_customers(company_id,profile,updated_by) values(p_company,b,actor) returning * into cust;
    else
      select * into cust from agronova_private.ar_customers
        where company_id=p_company and id=(p_data->>'id')::bigint and version=(p_data->>'version')::int;
      if not found then raise exception 'stale'; end if;
      if b->'code'<>cust.profile->'code' or ((cust.profile->'account'<>b->'account' or cust.profile->'unit'<>b->'unit')
         and exists(select from agronova_private.ar_documents where company_id=p_company and customer_id=cust.id))
        then raise exception 'ar_fixed'; end if;
      update agronova_private.ar_customers set profile=b,updated_at=now(),updated_by=actor,version=version+1
        where company_id=p_company and id=cust.id returning * into cust;
    end if;
    return jsonb_build_object('id',cust.id,'version',cust.version);
  end if;

  if p_data->>'id' is not null then
    select * into item from agronova_private.ar_items where company_id=p_company
      and id=(p_data->>'id')::bigint and version=(p_data->>'version')::int;
    if not found then raise exception 'stale'; end if;
  elsif p_action<>'ar_save' then raise exception 'stale'; end if;
  select * into cust from agronova_private.ar_customers where company_id=p_company and id=
    case when p_action='ar_save' then (p_data->>'customer_id')::bigint else item.customer_id end;
  if not found then raise exception 'ar_customer'; end if;
  profile:=cust.profile; unit_code:=profile->>'unit';

  if p_action='ar_apply' then
    select * into target from agronova_private.ar_items where company_id=p_company
      and id=(p_data->>'target')::bigint and version=(p_data->>'target_version')::int;
    if not found then raise exception 'stale'; end if;
    if (item.kind in ('receipt','credit') and target.kind in ('invoice','debit')
      and target.customer_id=item.customer_id and p_data->>'amount' ~ '^[1-9][0-9]{0,14}$'
      and (p_data->>'amount')::bigint<=least(item.remaining,target.remaining)) is not true
      then raise exception 'ar_apply'; end if;
    insert into agronova_private.ar_applications(company_id,source_id,target_id,amount,applied_by)
      values(p_company,item.id,target.id,(p_data->>'amount')::bigint,actor);
    update agronova_private.ar_documents set version=version+1,updated_at=now(),updated_by=actor
      where company_id=p_company and id in (item.id,target.id);
    return jsonb_build_object('id',item.id);
  end if;
  if p_action in ('ar_save','ar_complete') then
    if item.journal_id is not null then raise exception 'ar_locked'; end if;
    if (profile->'active'='true' and cust.version=case when p_action='ar_save'
        then (p_data->>'customer_version')::int else item.customer_version end) is not true
      then raise exception 'ar_changed'; end if;
    if p_action='ar_complete' then b:=item.body; end if;
    k:=b->>'kind';
    if (jsonb_typeof(b->'kind')='string' and (b-array['kind','number','day','amount','description','site','account']
        - case when k='receipt' then array['method','batch']
               when k='invoice' then array['due','deferred','condition']
               when k='debit' then array['due'] else array[]::text[] end)='{}'::jsonb)
        is not true then raise exception 'ar_invalid'; end if;
    if (k in ('invoice','debit','credit','receipt') and (item.id is null or k=item.kind)
        and jsonb_typeof(b->'amount')='string' and b->>'amount' ~ '^[1-9][0-9]{0,14}$'
        and exists(select from jsonb_array_elements(profile->'sites') s where s->'name'=b->'site')
        and (not b ? 'deferred' or (k='invoice' and jsonb_typeof(b->'condition')='string'
          and length(btrim(b->>'condition')) between 1 and 200))) is not true then raise exception 'ar_invalid'; end if;
    if k in ('invoice','debit') and (b->>'due' ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$'
       and (b->>'due')::date>=(b->>'day')::date) is not true then raise exception 'invalid_invoice_date'; end if;
    if k='receipt' and (b->>'method' in ('transfer','cheque','cash','electronic')
        and jsonb_typeof(b->'batch')='string' and length(b->>'batch')<=60 and b->'account'<>profile->'account')
        is not true then raise exception 'ar_receipt'; end if;
    perform agronova_private.ar_account(cfg,unit_code,profile->'account','Asset');
    perform agronova_private.ar_account(cfg,unit_code,b->'account',case when k='receipt' then 'Asset' else 'Revenue' end);
    if b ? 'deferred' then perform agronova_private.ar_account(cfg,unit_code,b->'deferred','Liability'); end if;
    amt:=(b->>'amount')::bigint;
    dr:=case when k in ('credit','receipt') then b->'account' else profile->'account' end;
    cr:=case when k in ('credit','receipt') then profile->'account' else coalesce(b->'deferred',b->'account') end;
  else
    if item.journal_id is null or (b->>'day')::date<(item.body->>'day')::date then raise exception 'ar_invalid'; end if;
    if p_action='ar_recognize' then
      if (item.kind='invoice' and b->>'amount' ~ '^[1-9][0-9]{0,14}$' and (b->>'amount')::bigint<=item.deferred)
        is not true then raise exception 'ar_recognize'; end if;
      amt:=(b->>'amount')::bigint; k:='recognition'; dr:=item.body->'deferred'; cr:=item.body->'account';
    else
      if item.kind<>'receipt' or item.reversed then raise exception 'ar_locked'; end if;
      amt:=item.amount; k:='reversal'; dr:=profile->'account'; cr:=item.body->'account';
      update agronova_private.ar_documents set version=version+1,updated_at=now(),updated_by=actor
        where company_id=p_company and id in (select target_id from agronova_private.ar_applications
          where company_id=p_company and source_id=item.id);
    end if;
    b:=jsonb_build_object('number',b->'number','day',b->'day','description',b->'description',
      'kind',k,'amount',amt::text,'site',item.body->'site','original',item.body->'number');
    update agronova_private.ar_documents set version=version+1,updated_at=now(),updated_by=actor
      where company_id=p_company and id=item.id;
  end if;
  number_:=btrim(b->>'number');
  if (jsonb_typeof(b->'number')='string' and length(number_) between 1 and 60
      and jsonb_typeof(b->'description')='string' and length(btrim(b->>'description')) between 1 and 250
      and b->>'day' ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$') is not true then raise exception 'ar_invalid'; end if;
  perform (b->>'day')::date;
  b:=b||jsonb_build_object('number',number_);
  if p_action='ar_complete' then
    select * into doc from agronova_private.ar_documents where company_id=p_company and id=item.id;
  elsif p_action='ar_save' and item.id is not null then
    update agronova_private.ar_documents set body=b,amount=amt,customer_id=cust.id,customer_version=cust.version,
      version=version+1,updated_by=actor,updated_at=now() where company_id=p_company and id=item.id returning * into doc;
  else
    insert into agronova_private.ar_documents(company_id,customer_id,customer_version,kind,body,amount,parent_id,created_by,updated_by)
      values(p_company,cust.id,cust.version,k,b,amt,item.id,actor,actor) returning * into doc;
  end if;
  if p_action<>'ar_save' then
    j_id:=nextval(pg_get_serial_sequence('agronova_private.finance_journals','id'));
    update agronova_private.ar_documents set journal_id=j_id,version=version+1,updated_at=now(),updated_by=actor
      where company_id=p_company and id=doc.id returning * into doc;
    insert into agronova_private.finance_journals(id,company_id,document,status,created_by,updated_by) overriding system value
    values(j_id,p_company,jsonb_build_object('source','AR','kind',k,'ar_document_id',doc.id,'ar_number',number_,
        'party',profile->>'name','unit',unit_code,'day',b->>'day','description',b->>'description','ref','AR/'||number_,
        'lines',jsonb_build_array(
          jsonb_build_object('codes',dr,'dr',amt::text,'cr','0','note',b->>'description'),
          jsonb_build_object('codes',cr,'dr','0','cr',amt::text,'note',b->>'description'))),'draft',actor,actor);
  end if;
  return jsonb_build_object('id',doc.id,'version',doc.version,'journal_id',doc.journal_id);
exception
  when unique_violation then
    if p_action='ar_customer_save' then raise exception 'ar_duplicate'; end if;
    raise exception 'duplicate_reference';
  when invalid_datetime_format or datetime_field_overflow then raise exception 'invalid_invoice_date';
end $$;
revoke all on function public.finance_ar(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_ar(uuid,text,jsonb) to authenticated;

-- Keep the existing GL register and AP request ids. Scope submissions and history by source.
create or replace function public.finance_ap_gl(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  src text:=case when left(p_action,6)='ar_gl_' then 'AR' else 'AP' end;
  actor_id uuid:=auth.uid(); membership text; cfg jsonb; result jsonb; rec record;
  params jsonb:=p_data->'parameters'; mode_ text:=params->>'mode';
  category_ text:=params->>'category'; events_ text:=params->>'events';
  unit_ text:=params->>'unit'; end_ text:=params->>'end';
  target_batch text:=btrim(params->>'batch'); origin_batch text:=btrim(params->>'from_batch');
  post_ boolean:=(params->'post'='true'::jsonb); transfer_ boolean:=(params->'transfer'='true'::jsonb);
  items jsonb; snapshot jsonb; n int; blocked int; amount numeric; request_no bigint;
begin
  select role into membership from public.employees
    where company_id=p_company and user_id=actor_id and active;
  if actor_id is null or membership is null or membership not in ('admin','manager')
    then raise exception 'access_denied'; end if;

  if src='AR' then p_action:='ap_gl_'||substr(p_action,7); end if;
  if p_action='list' then
    -- Keep the existing register, filters, keyset pagination and linked documents.
    -- A changed draft must be transferred anew. Posting an unchanged draft
    -- from the register keeps its original batch.
    select coalesce(jsonb_agg(j.row_data||coalesce(x.tags,'{}'::jsonb) order by j.pos),'[]'::jsonb)
      into result
      from jsonb_array_elements(public.finance_workspace(p_company,'list',p_data)) with ordinality j(row_data,pos)
      left join lateral (
        select jsonb_build_object('gl_batch',r.batch,'gl_request_id',r.id) as tags
        from agronova_private.ap_gl_items i join agronova_private.ap_gl_requests r
          on r.company_id=i.company_id and r.id=i.request_id
        where i.company_id=p_company and i.journal_id=(j.row_data->>'id')::bigint
          and (i.version=(j.row_data->>'version')::int or (
            j.row_data->>'status'='final' and i.version=(j.row_data->>'version')::int-1
            and i.document_hash=sha256(convert_to((j.row_data->'document')::text,'UTF8'))))
        order by i.version desc limit 1
      ) x on true;
    return result;
  elsif p_action='ap_gl_history' then
    select coalesce(jsonb_agg(to_jsonb(t) order by t.id desc),'[]'::jsonb) into result from (
      select id,created_at,batch,parameters->>'mode' as mode,parameters->'transfer' as transfer,report->'count' as count
        from agronova_private.ap_gl_requests where company_id=p_company and parameters->>'source'=src order by id desc limit 20
    ) t;
    return result;
  elsif p_action='ap_gl_report' then
    select report||jsonb_build_object('request_id',id,'batch',batch,'parameters',parameters,'created_at',created_at)
      into result from agronova_private.ap_gl_requests
      where company_id=p_company and parameters->>'source'=src and id=(p_data->>'id')::bigint;
    if result is null then raise exception 'access_denied'; end if;
    return result;
  elsif p_action is null or p_action not in ('ap_gl_preview','ap_gl_submit') then
    raise exception 'unknown_action';
  end if;

  -- Serialize submission with all journal, setup and period writes. Preview
  -- is read-only. The user must review the precise set being submitted.
  if p_action='ap_gl_submit' then
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  end if;
  select config into cfg from agronova_private.finance_setup where company_id=p_company;
  if cfg is null then raise exception 'missing_setup'; end if;
  if (jsonb_typeof(params)='object' and length(params::text)<=6000
    and params->>'source'=src and params->>'ledger'=cfg#>>'{ledger,name}'
    and (case when src='AP' then category_ in ('all','bill','payment','credit','opening')
              else category_ in ('all','invoice','receipt','debit','credit','recognition','reversal','opening') end)
    and (unit_='' or (cfg->'units') ? unit_)
    and end_ ~ '^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])-[0-3][0-9]$'
    and mode_ in ('draft','final') and events_ in ('all','new','transferred')
    and params->>'report' in ('summary','detail')
    and jsonb_typeof(params->'transfer')='boolean' and jsonb_typeof(params->'post')='boolean'
    and jsonb_typeof(params->'identifiers')='boolean' and jsonb_typeof(params->'notify')='boolean'
    and jsonb_typeof(params->'batch')='string' and length(target_batch)<=100
    and jsonb_typeof(params->'from_batch')='string' and length(origin_batch)<=100
    and jsonb_typeof(params->'notes')='string' and length(params->>'notes')<=400
    and post_=(transfer_ and mode_='final')
    and (origin_batch='' or events_='transferred')
    and (not transfer_ or post_ or events_<>'transferred')
    ) is not true then raise exception 'invalid_ap_request'; end if;
  perform end_::date;
  if mode_='final' and membership<>'admin' then raise exception 'access_denied'; end if;

  with eligible as (
    select j.id,j.version,j.document as doc,r.id as previous_id,r.batch as previous_batch,
      (select sum((l->>'dr')::numeric) from jsonb_array_elements(j.document->'lines') l) as value_,
      case when exists(select from jsonb_array_elements(j.document->'lines') l,
          lateral jsonb_array_elements_text(l->'codes') with ordinality seg(code,pos)
          where (cfg->'disabled') ? ((seg.pos-1)::text||':'||seg.code)) then 'disabled_segment'
        when mode_='final' and not exists(select from agronova_private.finance_periods p
          where p.company_id=p_company and p.module=src
            and p.month_start=date_trunc('month',(j.document->>'day')::timestamp)::date) then 'period_closed'
        else '' end as validation
    from agronova_private.finance_journals j
    left join agronova_private.ap_gl_items i on i.company_id=j.company_id and i.journal_id=j.id and i.version=j.version
    left join agronova_private.ap_gl_requests r on r.company_id=i.company_id and r.id=i.request_id
    where j.company_id=p_company and j.status='draft' and j.document->>'source'=src
      and j.document->>'day'<=end_ and (category_='all' or j.document->>'kind'=category_)
      and (unit_='' or j.document->>'unit'=unit_)
      and (events_='all' or (events_='new' and r.id is null) or (events_='transferred' and r.id is not null))
      and (origin_batch='' or r.batch=origin_batch)
      and (not transfer_ or post_ or r.id is null)
  ), candidates as (
    select e.*,case when e.validation='' and src='AR' and mode_='final' and exists (
      select from agronova_private.ar_documents d join agronova_private.ar_documents parent_doc
        on parent_doc.company_id=d.company_id and parent_doc.id=d.parent_id
        join agronova_private.finance_journals j on j.id=parent_doc.journal_id
        where d.company_id=p_company and d.journal_id=e.id and j.status='draft'
          and not exists (select from eligible parent where parent.id=j.id)
    ) then 'ar_parent' else e.validation end as issue from eligible e
  )
  select count(*),count(*) filter(where issue<>''),coalesce(sum(value_),0),
    coalesce(jsonb_agg(jsonb_build_object('id',id,'version',version,'day',doc->>'day','kind',doc->>'kind',
      'unit',doc->>'unit','amount',value_::text,'ref',doc->>'ref','issue',issue,'previous_batch',previous_batch)
      ||case when (params->>'identifiers')::boolean then
        jsonb_build_object('invoice',case when src='AP' then doc->>'ap_number' else doc->>'ar_number' end,
          'party',doc->>'party','invoice_id',case when src='AP' then doc->'ap_invoice_id' else doc->'ar_document_id' end)
      else '{}'::jsonb end order by id),'[]'::jsonb),
    coalesce(jsonb_agg(jsonb_build_array(id,version,previous_id,issue) order by id),'[]'::jsonb)
    into n,blocked,amount,items,snapshot from candidates;

  result:=jsonb_build_object('count',n,'blocked',blocked,'amount',amount::text,'rows',items);
  if p_action='ap_gl_preview' then
    return result||jsonb_build_object('expected',snapshot);
  end if;
  if snapshot is distinct from p_data->'expected' then raise exception 'ap_preview_changed'; end if;
  if n=0 then raise exception 'ap_no_entries'; end if;
  if blocked>0 and transfer_ then raise exception 'ap_blocked'; end if;

  insert into agronova_private.ap_gl_requests(company_id,actor,parameters,batch,report)
    values(p_company,actor_id,params,target_batch,result) returning id into request_no;
  if transfer_ and target_batch='' then
    target_batch:=src||'-'||request_no::text;
    update agronova_private.ap_gl_requests set batch=target_batch where id=request_no;
  end if;
  if transfer_ then
    -- Reuse the single-entry posting path including period, version, role,
    -- linked invoice and enabled-code checks. The whole request is atomic.
    if post_ then
      for rec in select x.id,x.version from jsonb_to_recordset(items) x(id bigint,version int) order by x.id loop
        perform public.finance_workspace(p_company,'post',jsonb_build_object('id',rec.id,'version',rec.version));
      end loop;
    end if;
    insert into agronova_private.ap_gl_items(company_id,journal_id,version,document_hash,request_id)
    select j.company_id,j.id,j.version,sha256(convert_to(j.document::text,'UTF8')),request_no
      from agronova_private.finance_journals j join jsonb_to_recordset(items) x(id bigint,version int)
        on x.id=j.id and j.version=x.version+case when post_ then 1 else 0 end
      where j.company_id=p_company and j.document->>'source'=src;
    get diagnostics blocked=row_count;
    if blocked<>n then raise exception 'ap_preview_changed'; end if;
  end if;
  return result||jsonb_build_object('request_id',request_no,'batch',target_batch,'parameters',params);
exception when invalid_datetime_format or datetime_field_overflow then raise exception 'invalid_ap_request';
end $$;

revoke all on function public.finance_ap_gl(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_ap_gl(uuid,text,jsonb) to authenticated;

notify pgrst,'reload schema';
commit;
