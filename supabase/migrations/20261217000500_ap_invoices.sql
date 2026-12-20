begin;

create table agronova_private.ap_suppliers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references agronova_private.finance_setup(company_id),
  profile jsonb not null,
  version integer not null default 1,
  created_by uuid not null, created_at timestamptz not null default now(),
  updated_by uuid not null, updated_at timestamptz not null default now(),
  unique(company_id,id)
);
create unique index ap_supplier_code on agronova_private.ap_suppliers(company_id,lower(profile->>'code'));

create table agronova_private.ap_invoices (
  id bigint generated always as identity primary key,
  company_id uuid not null,
  supplier_id uuid not null,
  supplier_version int not null,
  body jsonb not null,
  accounting jsonb not null,
  state text not null default 'draft' check (state in ('draft','submitted','creating','approved')),
  journal_id bigint unique references agronova_private.finance_journals(id),
  version integer not null default 1,
  created_by uuid not null, created_at timestamptz not null default now(),
  updated_by uuid not null, updated_at timestamptz not null default now(),
  submitted_by uuid, submitted_at timestamptz, approved_by uuid, approved_at timestamptz,
  foreign key(company_id,supplier_id) references agronova_private.ap_suppliers(company_id,id),
  check ((state='approved')=(journal_id is not null))
);
create unique index ap_supplier_invoice on agronova_private.ap_invoices(company_id,supplier_id,lower(btrim(body->>'number')));
create index ap_invoice_history on agronova_private.ap_invoices(company_id,id desc);
alter table agronova_private.ap_suppliers enable row level security;
alter table agronova_private.ap_invoices enable row level security;
revoke all on agronova_private.ap_suppliers,agronova_private.ap_invoices from public,anon,authenticated;

-- Amounts use the ledger's minor units. A rate of 125 basis points is 1.25%.
-- The supplier liability and each tax debit inherit the distribution dimensions.
create function agronova_private.ap_build_bill(cfg jsonb, supplier jsonb, b jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  item jsonb; codes jsonb; i int; net numeric; tax numeric; rate int; gross numeric:=0;
  lines jsonb:='[]'; payable text:=supplier->>'liability'; tax_code text:=b->>'taxAccount';
  unit text:=b->>'unit'; num text:=btrim(b->>'number'); note text; k text;
begin
  if (jsonb_typeof(b)='object' and length(b::text)<=100000
      and jsonb_typeof(b->'number')='string' and length(num) between 1 and 60
      and jsonb_typeof(b->'description')='string' and length(btrim(b->>'description')) between 1 and 400
      and (not (b ? 'po') or (jsonb_typeof(b->'po')='string' and length(b->>'po')<=60))
      and jsonb_typeof(b->'site')='string' and jsonb_typeof(b->'taxAccount')='string'
      and b->>'total' ~ '^[1-9][0-9]{0,14}$' and jsonb_typeof(b->'total')='string'
      and jsonb_typeof(b->'unit')='string' and (cfg->'units') ? unit
      and cfg#>>array['values','2',payable,'1']='Liability'
      and jsonb_typeof(b->'lines')='array' and jsonb_array_length(b->'lines') between 1 and 60
      and exists(select from jsonb_array_elements(supplier->'sites') s where s->>'name'=b->>'site')
  ) is not true then raise exception 'invalid_invoice'; end if;
  foreach k in array array['day','invoiceDay','due'] loop
    if (jsonb_typeof(b->k)='string' and b->>k ~ '^(19[0-9]{2}|2[0-9]{3})-[0-9]{2}-[0-9]{2}$') is not true
      then raise exception 'invalid_invoice_date'; end if;
    perform (b->>k)::date;
  end loop;
  if (b->>'due')::date < (b->>'invoiceDay')::date then raise exception 'invalid_invoice_date'; end if;
  for item in select value from jsonb_array_elements(b->'lines') loop
    codes:=item->'codes'; note:=btrim(item->>'note');
    if (jsonb_typeof(codes)='array' and jsonb_array_length(codes)=7
        and codes->>0=cfg->'units'->unit->>1
        and codes->>2<>payable
        and jsonb_typeof(item->'net')='string' and item->>'net' ~ '^[1-9][0-9]{0,14}$'
        and jsonb_typeof(item->'rate')='number' and item->>'rate' ~ '^[0-9]{1,5}$'
        and jsonb_typeof(item->'note')='string' and length(note)<=250) is not true
      then raise exception 'invalid_line'; end if;
    for i in 0..6 loop
      if (jsonb_typeof(codes->i)='string' and (cfg->'values'->(i::text)) ? (codes->>i)) is not true
        then raise exception 'unknown_segment'; end if;
    end loop;
    net:=(item->>'net')::numeric; rate:=(item->>'rate')::int;
    if rate>10000 then raise exception 'invalid_tax'; end if;
    tax:=round(net*rate/10000);
    if rate>0 and ((cfg#>'{values,2}') ? tax_code and tax_code<>payable) is not true
      then raise exception 'invalid_tax'; end if;
    gross:=gross+net+tax;
    lines:=lines||jsonb_build_array(jsonb_build_object('codes',codes,'dr',net::text,'cr','0','note',note));
    if tax>0 then
      lines:=lines||jsonb_build_array(jsonb_build_object('codes',jsonb_set(codes,'{2}',to_jsonb(tax_code)),
        'dr',tax::text,'cr','0','note','ضريبة الفاتورة'));
    end if;
    lines:=lines||jsonb_build_array(jsonb_build_object('codes',jsonb_set(codes,'{2}',to_jsonb(payable)),
      'dr','0','cr',(net+tax)::text,'note',note));
  end loop;
  if gross<>(b->>'total')::numeric then raise exception 'invoice_total'; end if;
  return jsonb_build_object('source','AP','kind','bill','unit',unit,'day',b->>'day',
    'party',supplier->>'name','description',b->>'description','ref','AP-'||(supplier->>'code')||'/'||num,
    'lines',lines,'ap_number',num,'ap_site',b->>'site');
exception when datetime_field_overflow or invalid_datetime_format then raise exception 'invalid_invoice_date';
end $$;
revoke all on function agronova_private.ap_build_bill(jsonb,jsonb,jsonb) from public,anon,authenticated;

-- A linked journal can only be generated during approval. Later, the existing
-- GL posting function may post it, but a manual editor cannot change its lines.
create function agronova_private.ap_journal_guard() returns trigger
language plpgsql set search_path='' as $$
begin
  if tg_op='UPDATE' and old.document ? 'ap_invoice_id' then
    if new.document is distinct from old.document or new.status<>'final' or old.status<>'draft'
      then raise exception 'linked_invoice'; end if;
  elsif new.document ? 'ap_invoice_id' and (tg_op<>'INSERT' or new.status<>'draft' or not exists(
      select from agronova_private.ap_invoices i where i.company_id=new.company_id
        and i.state='creating' and i.id::text=new.document->>'ap_invoice_id'
        and (new.document-'ap_invoice_id')=i.accounting
    )) then raise exception 'linked_invoice';
  end if;
  return new;
end $$;
revoke all on function agronova_private.ap_journal_guard() from public,anon,authenticated;
create trigger ap_journal_guard before insert or update on agronova_private.finance_journals
  for each row execute function agronova_private.ap_journal_guard();

create function public.finance_ap(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); role_ text; cfg jsonb; b jsonb:=p_data->'body';
  s agronova_private.ap_suppliers%rowtype;
  inv agronova_private.ap_invoices%rowtype;
  journal jsonb; result jsonb; item jsonb;
begin
  select role into role_ from public.employees where company_id=p_company and user_id=actor and active;
  if actor is null or role_ is null or role_ not in ('admin','manager') then raise exception 'access_denied'; end if;
  if p_action='ap_suppliers' then
    select coalesce(jsonb_agg(to_jsonb(t) order by t.profile->>'code'),'[]'::jsonb) into result
    from (select id,profile,version from agronova_private.ap_suppliers where company_id=p_company) t;
    return result;
  elsif p_action='ap_invoices' then
    select coalesce(jsonb_agg(to_jsonb(t) order by t.id desc),'[]'::jsonb) into result from (
      select i.id,i.supplier_id,i.supplier_version,i.body,i.accounting,i.state,i.journal_id,i.version,
        i.created_at,i.submitted_at,i.approved_at,j.status as journal_status
      from agronova_private.ap_invoices i left join agronova_private.finance_journals j on
        j.id=i.journal_id and j.company_id=p_company where i.company_id=p_company
        and (p_data->>'before' is null or i.id<(p_data->>'before')::bigint)
        order by i.id desc limit 100
    ) t;
    return result;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select config into cfg from agronova_private.finance_setup where company_id=p_company;
  if cfg is null then raise exception 'missing_setup'; end if;
  if p_action='ap_supplier_save' then
    if (jsonb_typeof(b)='object' and length(b::text)<=24000 and b->>'code' ~ '^[A-Za-z0-9_-]{1,30}$'
       and length(btrim(b->>'name')) between 1 and 160 and b->>'terms' ~ '^[0-9]{1,3}$'
       and b->>'method' in ('transfer','cheque','cash') and jsonb_typeof(b->'active')='boolean'
       and jsonb_typeof(b->'sites')='array' and jsonb_array_length(b->'sites') between 1 and 25
       and cfg#>>array['values','2',b->>'liability','1']='Liability'
       and not exists(select from unnest(array['code','name','liability','method','taxId','phone','email','bank']) a
         where jsonb_typeof(b->a) is distinct from 'string' or length(b->>a)>200)
       and jsonb_typeof(b->'terms')='number') is not true then raise exception 'invalid_supplier'; end if;
    for item in select value from jsonb_array_elements(b->'sites') loop
      if (jsonb_typeof(item->'name')='string' and length(btrim(item->>'name')) between 1 and 100
        and jsonb_typeof(item->'address')='string' and length(item->>'address')<=250) is not true
        then raise exception 'invalid_site'; end if;
    end loop;
    if (select count(distinct lower(btrim(site->>'name'))) from jsonb_array_elements(b->'sites') site)
      <>jsonb_array_length(b->'sites') then raise exception 'invalid_site'; end if;
    if p_data->>'id' is null then
      insert into agronova_private.ap_suppliers(company_id,profile,created_by,updated_by)
        values(p_company,b,actor,actor) returning * into s;
    else
      update agronova_private.ap_suppliers set profile=b,version=version+1,updated_by=actor,updated_at=now()
        where company_id=p_company and id=(p_data->>'id')::uuid and version=(p_data->>'version')::int
          and profile->>'code'=b->>'code' returning * into s;
      if not found then raise exception 'stale'; end if;
    end if;
    return jsonb_build_object('id',s.id,'version',s.version);
  end if;

  if p_data->>'id' is not null then
    select * into inv from agronova_private.ap_invoices where company_id=p_company
      and id=(p_data->>'id')::bigint and version=(p_data->>'version')::int;
    if not found then raise exception 'stale'; end if;
  end if;
  if p_action='ap_invoice_save' then
    if inv.id is not null and inv.state<>'draft' then raise exception 'invoice_locked'; end if;
    select * into s from agronova_private.ap_suppliers
      where company_id=p_company and id=(p_data->>'supplier_id')::uuid;
    if not found or s.profile->>'active'<>'true' or s.version is distinct from (p_data->>'supplier_version')::int
      then raise exception 'supplier_changed'; end if;
    journal:=agronova_private.ap_build_bill(cfg,s.profile,b);
    if inv.id is null then
      insert into agronova_private.ap_invoices(company_id,supplier_id,supplier_version,body,accounting,created_by,updated_by)
        values(p_company,s.id,s.version,b,journal,actor,actor) returning * into inv;
    else
      update agronova_private.ap_invoices set supplier_id=s.id,supplier_version=s.version,body=b,accounting=journal,
        version=version+1,updated_at=now(),updated_by=actor where id=inv.id returning * into inv;
    end if;
  elsif p_action in ('ap_submit','ap_return','ap_approve') then
    if p_action<>'ap_submit' and role_<>'admin' then raise exception 'access_denied'; end if;
    if inv.id is null or inv.state<>(case when p_action='ap_submit' then 'draft' else 'submitted' end)
      then raise exception 'invoice_locked'; end if;
    if p_action<>'ap_return' then
      select * into s from agronova_private.ap_suppliers where company_id=p_company and id=inv.supplier_id;
      if not found or s.version<>inv.supplier_version or s.profile->>'active'<>'true'
        then raise exception 'supplier_changed'; end if;
      if inv.accounting is distinct from agronova_private.ap_build_bill(cfg,s.profile,inv.body)
        then raise exception 'stale'; end if;
    end if;
    if p_action='ap_submit' then
      update agronova_private.ap_invoices set state='submitted',version=version+1,submitted_by=actor,
        submitted_at=now(),updated_at=now(),updated_by=actor where id=inv.id returning * into inv;
    elsif p_action='ap_return' then
      update agronova_private.ap_invoices set state='draft',version=version+1,submitted_by=null,
        submitted_at=null,updated_at=now(),updated_by=actor where id=inv.id returning * into inv;
    else
      update agronova_private.ap_invoices set state='creating' where id=inv.id;
      result:=public.finance_workspace(p_company,'save',jsonb_build_object('final',false,
        'document',inv.accounting||jsonb_build_object('ap_invoice_id',inv.id)));
      update agronova_private.ap_invoices set state='approved',version=version+1,approved_by=actor,
        approved_at=now(),updated_by=actor,updated_at=now(),journal_id=(result->>'id')::bigint
        where id=inv.id returning * into inv;
    end if;
  else raise exception 'unknown_action'; end if;
  return jsonb_build_object('id',inv.id,'version',inv.version,'state',inv.state,'journal_id',inv.journal_id);
exception when unique_violation then
  if p_action='ap_supplier_save' then raise exception 'duplicate_supplier';
  else raise exception 'duplicate_invoice'; end if;
end $$;
revoke all on function public.finance_ap(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_ap(uuid,text,jsonb) to authenticated;

notify pgrst,'reload schema';
commit;
