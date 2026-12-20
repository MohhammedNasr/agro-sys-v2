begin;
set local lock_timeout='5s';
-- Keep object resolution independent of the caller's search path and of DDL hooks.
set local search_path=pg_catalog,pg_temp;

-- Stock PRs/receipts use the inventory controls, never the asset book.
drop trigger asset_book_guard on agronova_private.finance_items;
create trigger asset_book_guard before insert or update on agronova_private.finance_items for each row
 when (new.kind in ('pr','receipt','asset','event') and
    (new.kind not in ('pr','receipt') or new.body->>'type' is distinct from 'stock'))
 execute function agronova_private.asset_book_guard();

-- Inventory shares the company transaction lock used by procurement and finance.
-- Extend the existing first-period checks. INV opening rows must come through stock.
alter table agronova_private.finance_periods drop constraint finance_periods_module_check,
 add column inv_close jsonb,
 add constraint finance_periods_module_check check(module in ('GL','AR','AP','FA','CM','INV'));
do $extend$
declare f text:=pg_get_functiondef('public.finance_periods(uuid,text,jsonb)'::regprocedure);
begin
 if position('selected_module not in (''GL'',''AR'',''AP'',''FA'',''CM'')' in f)=0 or position('''first'',p.is_first)' in f)=0
  then raise exception 'Check period API before migration'; end if;
 f:=replace(f,'''first'',p.is_first)', '''first'',p.is_first,''closed'',p.inv_close is not null)');
 execute replace(f,'selected_module not in (''GL'',''AR'',''AP'',''FA'',''CM'')',
 '(selected_module not in (''GL'',''AR'',''AP'',''FA'',''CM'',''INV'') or (selected_module=''INV'' and p_action=''period_import''))');
end $extend$;

create table agronova_private.inv_stores(
 id bigint generated always as identity primary key,
 company_id uuid not null references agronova_private.finance_setup(company_id),
 code text not null check(code ~ '^[A-Z0-9_-]{1,24}$'), name text not null check(length(btrim(name)) between 1 and 100),
 site text not null check(length(btrim(site)) between 1 and 120), unit text not null, entity text not null,
 state text not null default 'draft' check(state in ('draft','active','suspended','closed')),
 bins text[] not null default array['MAIN','RECEIVING','DISPATCH'],
 version int not null default 1, unique(company_id,code),unique(company_id,id));
create table agronova_private.inv_access(
 company_id uuid not null, store bigint not null, employee uuid not null,
 role text not null check(role in ('view','operator','supervisor')),
 valid_from date, valid_to date, approval_units numeric check(approval_units>0 and approval_units<1e9),
 check(valid_from<=valid_to),
 primary key(store,employee),foreign key(company_id,store) references agronova_private.inv_stores(company_id,id),
 foreign key(company_id,employee) references public.employees(company_id,id));
create table agronova_private.inv_catalog(
 id bigint generated always as identity primary key, company_id uuid not null references agronova_private.finance_setup(company_id),
 entity text not null, code text not null check(code ~ '^[A-Z0-9._/-]{1,48}$'), name text not null check(length(btrim(name)) between 1 and 140),
 arabic text, barcode text check(length(barcode) between 1 and 80), category text not null check(length(btrim(category)) between 1 and 70),
 kind text not null check(kind in ('stock','consumable','tool','customer')),
 uom text not null check(length(btrim(uom)) between 1 and 16), pack int not null check(pack between 1 and 999999),
 tracking text not null check(tracking in ('none','lot','serial')), expires boolean not null,
 state text not null default 'pending' check(state in ('pending','active','rejected','disabled')),
 account jsonb, expense jsonb, accrual jsonb, variance jsonb,
 check(not expires or tracking<>'none'),
 unique(company_id,id),unique(company_id,code),unique(company_id,barcode));
create table agronova_private.inv_stocking(
 company_id uuid not null, store bigint not null, item bigint not null,
 minimum numeric not null default 0, maximum numeric not null default 0,
 check(minimum>=0 and maximum>=minimum and maximum<1e9),
 primary key(store,item),foreign key(company_id,store) references agronova_private.inv_stores(company_id,id),
 foreign key(company_id,item) references agronova_private.inv_catalog(company_id,id));
create table agronova_private.inv_docs(
 id bigint generated always as identity primary key, company_id uuid not null, ref text not null check(length(btrim(ref)) between 1 and 50),
 kind text not null check(kind in ('opening','receive','issue','project','repair','return','supplier_return','loan','move',
  'hold','release','count','adjust','transfer','delivery','loss','pr','capitalize')),
 store bigint not null, dest bigint, item bigint not null, bin text not null, target text,
 lot text not null default '' check(length(lot)<=80), expiry date, day date not null,
 qty numeric not null check(qty>=0 and qty<1e9 and scale(qty)<=6), amount bigint check(abs(amount)<1e15),
 state text not null check(state in ('review','reserved','picked','transit','posted','cancelled','counting','closed')),
 version int not null default 1, actor uuid not null, reviewer uuid, shipper uuid, created_at timestamptz not null default clock_timestamp(),
 split_from bigint, handover text check(length(handover)<=120),
 foreign key(company_id,split_from) references agronova_private.inv_docs(company_id,id),
 body jsonb not null, original bigint, journal_id bigint unique references agronova_private.finance_journals(id),
 event_id uuid, operation_id bigint, repair_id bigint,
 unique(company_id,id),foreign key(company_id,store) references agronova_private.inv_stores(company_id,id),
 foreign key(company_id,dest) references agronova_private.inv_stores(company_id,id),
 foreign key(company_id,item) references agronova_private.inv_catalog(company_id,id),
 foreign key(company_id,original) references agronova_private.inv_docs(company_id,id),
 foreign key(company_id,actor) references public.employees(company_id,id),
 foreign key(company_id,event_id) references agronova_private.ppm_events(company_id,id),
 foreign key(company_id,operation_id) references agronova_private.finance_items(company_id,id),
 foreign key(company_id,repair_id) references agronova_private.repairs(company_id,id));
create unique index inv_reference on agronova_private.inv_docs(company_id,lower(ref));
create index inv_sources on agronova_private.inv_docs(company_id,original);
create index inv_queue on agronova_private.inv_docs(company_id,store,item,state);
create unique index inv_freeze on agronova_private.inv_docs(store,bin) where kind='count' and state in ('counting','review');
create table agronova_private.inv_steps(
 company_id uuid not null, actor uuid not null, token uuid not null, action text not null, payload jsonb not null, result jsonb not null,
 created_at timestamptz not null default clock_timestamp(), primary key(company_id,actor,token),
 foreign key(company_id,actor) references public.employees(company_id,id));
-- Signed legs. Transit and quarantine are physically owned stock, never free stock.
create table agronova_private.inv_legs(
 id bigint generated always as identity primary key, company_id uuid not null, doc bigint not null,
 store bigint not null, item bigint not null, bin text not null, lot text not null, expiry date,
 bucket text not null check(bucket in ('free','hold','transit')), qty numeric not null check(qty<>0),
 value_minor bigint not null, created_at timestamptz not null default clock_timestamp(),
 foreign key(company_id,doc) references agronova_private.inv_docs(company_id,id),
 foreign key(company_id,store) references agronova_private.inv_stores(company_id,id),
 foreign key(company_id,item) references agronova_private.inv_catalog(company_id,id));
create index inv_position on agronova_private.inv_legs(company_id,item,store,bin,lot,bucket);
create index inv_history on agronova_private.inv_legs(doc);
create table agronova_private.inv_matches(
 company_id uuid not null, receipt bigint not null, invoice bigint unique not null references agronova_private.ap_invoices(id),
 qty numeric not null check(qty>0), net bigint not null check(net>0), primary key(receipt,invoice),
 foreign key(company_id,receipt) references agronova_private.inv_docs(company_id,id));

do $secure$
declare n text;
begin
 foreach n in array array['inv_stores','inv_access','inv_catalog','inv_stocking','inv_docs','inv_steps','inv_legs','inv_matches'] loop
  execute format('alter table agronova_private.%I enable row level security',n);
  execute format('revoke all on agronova_private.%I from public,anon,authenticated,service_role',n);
 end loop;
end $secure$;

create view agronova_private.inv_positions as
 with stock as (
 select company_id,store,item,bin,lot,expiry,bucket,sum(qty) qty
 from agronova_private.inv_legs group by company_id,store,item,bin,lot,expiry,bucket having sum(qty)<>0)
 select s.*,coalesce(r.reserved,0) reserved,
 case when bucket='free' then qty-coalesce(r.reserved,0) else 0 end available
 from stock s left join lateral (select sum(qty) reserved from agronova_private.inv_docs d
 where d.company_id=s.company_id and d.store=s.store and d.item=s.item and d.bin=s.bin and d.lot=s.lot
 and d.kind='transfer' and d.state in ('reserved','picked') and s.bucket='free') r on true;
revoke all on agronova_private.inv_positions from public,anon,authenticated,service_role;

create function agronova_private.inv_immutable() returns trigger language plpgsql set search_path='' as $$
begin raise exception 'inv_immutable'; end $$;
create trigger inv_history_lock before update or delete on agronova_private.inv_legs for each row execute function agronova_private.inv_immutable();
create trigger inv_audit_lock before update or delete on agronova_private.inv_steps for each row execute function agronova_private.inv_immutable();
create trigger inv_match_lock before update or delete on agronova_private.inv_matches for each row execute function agronova_private.inv_immutable();

-- A GL draft can be posted, never re-keyed or detached from its stock movement.
create function agronova_private.inv_guard() returns trigger language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if tg_table_name='finance_journals' then
  if tg_op<>'DELETE' and new.status='final' and exists(select from agronova_private.finance_periods p where p.company_id=new.company_id
    and p.module='INV' and p.inv_close is not null and p.month_start>=date_trunc('month',(new.document->>'day')::date))
    and exists(select from agronova_private.inv_catalog i join jsonb_array_elements(new.document->'lines') part on part->'codes'=i.account
      where i.company_id=new.company_id) then raise exception 'inv_closed'; end if;
  if tg_op<>'INSERT' and old.document ? 'inventory_id' then
   if tg_op='DELETE' or new.document<>old.document or old.status<>'draft' or new.status<>'final' then raise exception 'inv_immutable'; end if;
  elsif new.document ? 'inventory_id' and (tg_op<>'INSERT' or not exists(select from agronova_private.inv_docs d where
    d.company_id=new.company_id and d.id::text=new.document->>'inventory_id' and d.state='review' and d.journal_id is null
    and current_setting('agronova.inv_doc',true)=d.id::text)) then raise exception 'inv_immutable'; end if;
 elsif tg_table_name='finance_items' then
  if tg_op='UPDATE' and old.kind='asset' and old.body->>'origin'='Inventory' then
   if old.body->>'cost'<>new.body->>'cost' or old.body->>'units'<>new.body->>'units' or old.body->>'book'<>new.body->>'book'
      or old.body->'clearing' is distinct from new.body->'clearing' then raise exception 'inv_immutable'; end if;
   new.body:=new.body||jsonb_build_object('stockDoc',old.body->'stockDoc','origin','Inventory');
  end if;
  if tg_op='INSERT' and new.kind='order' and new.body->>'type'='stock' then
   if not exists(select from agronova_private.inv_catalog i where i.company_id=new.company_id and i.id::text=new.body->>'stockItem'
     and i.accrual=new.body->'offset') then raise exception 'inv_order'; end if;
   if new.body->>'stockSupplier' is not null and not exists(select from agronova_private.ap_suppliers a where a.company_id=new.company_id
     and a.id::text=new.body->>'stockSupplier' and a.profile->>'name'=new.body->>'supplier')
    then raise exception 'supplier_changed'; end if;
  end if;
  if new.body->>'type'='stock' and new.kind in ('receipt','pr') and tg_op='INSERT'
    and not exists(select from agronova_private.inv_docs d where d.company_id=new.company_id and d.id::text=current_setting('agronova.inv_doc',true)
    and d.item::text=new.body->>'stockItem' and d.state='review' and
    ((new.kind='receipt' and d.kind='receive') or (new.kind='pr' and d.kind='pr'))) then raise exception 'inv_receiving'; end if;
 elsif tg_table_name='ap_invoices' then
  if tg_op='UPDATE' and old.body ? 'stockReceipt' and (old.body<>new.body or old.supplier_id<>new.supplier_id) then raise exception 'inv_match'; end if;
  if new.body ? 'stockReceipt' and (tg_op='INSERT' or not old.body ? 'stockReceipt')
    and (new.body->>'stockReceipt' is distinct from current_setting('agronova.inv_doc',true) or current_setting('agronova.inv_doc',true) is null)
    then raise exception 'inv_match'; end if;
  if not new.body ? 'stockReceipt' and exists(select from agronova_private.finance_items f where f.company_id=new.company_id and f.kind='order'
    and f.body->>'type'='stock' and lower(f.code)=lower(btrim(new.body->>'po'))) then raise exception 'inv_match'; end if;
 elsif tg_table_name='ppm_events' then
  if new.kind='ap' and exists(select from agronova_private.inv_matches m where m.company_id=new.company_id
    and m.invoice::text=new.body->>'invoice') then raise exception 'inv_match'; end if;
  if new.kind='material' and not new.body ? 'stockDoc' and exists(select from agronova_private.inv_docs d
    where d.company_id=new.company_id and lower(d.ref)=lower(btrim(new.body->>'inventory')))
    then raise exception 'inv_immutable'; end if;
  if new.kind in ('reverse','transfer','material_return') and exists(select from agronova_private.inv_docs d
    where d.company_id=new.company_id and d.event_id::text=new.body->>'original')
    and not exists(select from agronova_private.inv_docs d join agronova_private.inv_docs src on src.id=d.original where d.company_id=new.company_id
     and d.id::text=current_setting('agronova.inv_doc',true) and d.kind='return' and new.kind='material_return'
     and src.event_id::text=new.body->>'original' and d.state='review') then raise exception 'inv_return'; end if;
  if new.kind='material' and new.body ? 'stockDoc' and (new.body->>'stockDoc' is distinct from current_setting('agronova.inv_doc',true)
    or current_setting('agronova.inv_doc',true) is null) then raise exception 'inv_immutable'; end if;
 end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create trigger inv_gl_lock before insert or update or delete on agronova_private.finance_journals for each row execute function agronova_private.inv_guard();
create trigger inv_po_lock before insert or update on agronova_private.finance_items for each row execute function agronova_private.inv_guard();
create trigger inv_ap_lock before insert or update on agronova_private.ap_invoices for each row execute function agronova_private.inv_guard();
create trigger inv_ppm_lock before insert or update of stage,body on agronova_private.ppm_events for each row execute function agronova_private.inv_guard();

-- Retain PPM budget, WIP and burden controls while passing exact extended
-- moving-average value. A rounded unit rate alone can lose minor units.
do $ppm$
declare f text:=pg_get_functiondef('agronova_private.ppm_field(agronova_private.ppm_events)'::regprocedure);
 old_rate text:='rate_:=ppm_positive(b->>''rate''); cost:=round(rate_*qty);';
begin
 if position(old_rate in f)=0 then raise exception 'Check PPM material API before migration'; end if;
 execute replace(f,old_rate,$body$
   if k='material' and b ? 'stockDoc' then
    select amount into cost from agronova_private.inv_docs d where d.id::text=b->>'stockDoc' and d.company_id=c and d.kind='project'
     and d.id::text=current_setting('agronova.inv_doc',true) and d.state='review' and d.qty=(b->>'quantity')::numeric;
    if cost is null or cost<=0 then raise exception 'inv_immutable'; end if;
    rate_:=cost::numeric/qty;
   else rate_:=agronova_private.ppm_positive(b->>'rate'); cost:=round(rate_*qty); end if;
 $body$);
end $ppm$;

create function agronova_private.inv_leg(d agronova_private.inv_docs, warehouse bigint, location text, bucket_ text, units numeric, cost bigint)
returns void language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare free numeric;
begin
 if bucket_<>'transit' then
  if not exists(select from agronova_private.inv_stores w join agronova_private.inv_stocking z on z.store=w.id and z.item=d.item
   where w.id=warehouse and w.company_id=d.company_id and w.state='active' and location=any(w.bins))
   then raise exception 'inv_bin'; end if;
  if exists(select from agronova_private.inv_docs f where f.store=warehouse and f.bin=location and f.kind='count'
    and f.state in ('review','counting') and f.id<>d.id) then raise exception 'inv_frozen'; end if;
 end if;
 if units<0 then
  select case when bucket_='free' then available else qty end into free from agronova_private.inv_positions p where p.company_id=d.company_id
    and p.store=warehouse and p.item=d.item and p.bin=location and p.lot=d.lot and p.bucket=bucket_;
  if coalesce(free,0)<-units then raise exception 'inv_short'; end if;
 end if;
 insert into agronova_private.inv_legs(company_id,doc,store,item,bin,lot,expiry,bucket,qty,value_minor)
 values(d.company_id,d.id,warehouse,d.item,location,d.lot,d.expiry,bucket_,units,cost);
end $$;

create function agronova_private.inv_apply(d agronova_private.inv_docs,who public.employees,finalise boolean)
returns void language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare
 c uuid:=d.company_id; k text:=d.kind; b jsonb:=d.body; q numeric:=d.qty; src agronova_private.inv_docs; s agronova_private.inv_stores; i agronova_private.inv_catalog;
 po agronova_private.finance_items; book agronova_private.finance_items; op bigint; jr bigint; ev uuid; body_ jsonb; dr jsonb; cr jsonb; z jsonb;
 incoming boolean:=k in ('opening','receive','return','delivery'); valued boolean; stock numeric; total numeric; price bigint;
 delta numeric; prev numeric; amount_ bigint:=0; h text:='free'; supplier agronova_private.ap_suppliers;
begin
 select * into strict s from agronova_private.inv_stores where company_id=c and id=d.store and state='active';
 select * into strict i from agronova_private.inv_catalog where company_id=c and id=d.item and state='active' and entity=s.entity;
 valued:=i.kind in ('stock','consumable');
 if d.state<>'review' or q<0 or (q=0 and k<>'count') then raise exception 'inv_qty'; end if;
 perform set_config('agronova.inv_doc',d.id::text,true);
 if d.original is not null then
  select * into src from agronova_private.inv_docs where company_id=c and id=d.original and item=d.item and day<=d.day and lot=d.lot;
  if not found then raise exception 'inv_return'; end if;
 end if;
 if k='pr' then
  if not valued or q<>trunc(q) or q>999999 then raise exception 'inv_qty'; end if;
  price:=agronova_private.ppm_positive(b->>'price');
  if q*price>=1e15 then raise exception 'inv_qty'; end if;
  select * into supplier from agronova_private.ap_suppliers where company_id=c and id=nullif(b->>'supplier','')::uuid and profile->>'active'='true';
  if nullif(b->>'supplier','') is not null and supplier.id is null then raise exception 'supplier_changed'; end if;
  body_:=jsonb_strip_nulls(jsonb_build_object('type','stock','pr',d.ref,'unit',s.unit,'price',price::text,'units',trunc(q)::text,
    'description',i.code||' · '||i.name,'stockItem',i.id,'warehouse',s.id,'stockRef',d.id,'expense',i.account,
    'supplier',supplier.profile->>'name','stockSupplier',supplier.id,'offset',i.accrual));
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
  values(c,'pr',d.ref,'open',body_,auth.uid(),auth.uid()) returning id into op;
  update agronova_private.inv_docs set state='posted',operation_id=op,version=version+1,reviewer=who.id where id=d.id;
  return;
 end if;

 if not exists(select from agronova_private.finance_periods where company_id=c and module='INV' and inv_close is null and month_start=date_trunc('month',d.day)
     and (k<>'opening' or is_first)) then raise exception 'inv_period'; end if;
 if exists(select from agronova_private.inv_legs l join agronova_private.inv_docs a on a.id=l.doc where l.company_id=c and l.item=i.id and a.day>d.day)
 then raise exception 'inv_date'; end if;
 if k not in ('delivery','pr') and i.tracking='serial' and q<>1 and k<>'count' then raise exception 'inv_serial'; end if;
 if (i.tracking='none')<>(d.lot='') or i.expires<>(d.expiry is not null) or exists(select from agronova_private.inv_legs l
  where l.item=i.id and l.lot=d.lot and l.expiry is distinct from d.expiry) then raise exception 'inv_lot'; end if;
 if k in ('issue','loan','project','repair','release','capitalize') and d.expiry<d.day then raise exception 'inv_expired'; end if;
 if k in ('issue','project','repair','loan','capitalize') and exists(select from agronova_private.inv_positions p
   where p.store=s.id and p.item=i.id and p.available>0 and p.expiry>=d.day and p.expiry<d.expiry) then raise exception 'inv_fefo'; end if;

 if k='transfer' then
  if not exists(select from agronova_private.inv_positions p where p.store=s.id and p.item=i.id and p.bin=d.bin and p.lot=d.lot
    and p.available>=q and p.expiry is not distinct from d.expiry) or exists(select from agronova_private.inv_docs f
    where f.store=s.id and f.bin=d.bin and f.kind='count' and f.state in ('counting','review')) then raise exception 'inv_short'; end if;
  if not exists(select from agronova_private.inv_stores w join agronova_private.inv_stocking st on st.store=w.id and st.item=i.id
   where w.id=d.dest and w.id<>s.id and w.company_id=c and w.entity=s.entity and w.state='active' and d.target=any(w.bins))
   or d.expiry<d.day then raise exception 'inv_dest'; end if;
  update agronova_private.inv_docs set state='reserved',reviewer=who.id,version=version+1 where id=d.id;
  return;
 end if;
 if k in ('move','hold','release') then
  if k='move' and d.bin=d.target then raise exception 'inv_bin'; end if;
  perform agronova_private.inv_leg(d,s.id,d.bin,case when k='release' then 'hold' else 'free' end,-q,0);
  perform agronova_private.inv_leg(d,s.id,case when k='move' then d.target else d.bin end,case when k='hold' then 'hold' else 'free' end,q,0);
 elsif k='delivery' then
  if (src.kind='transfer' and src.state='transit' and src.dest=s.id and d.expiry is not distinct from src.expiry) is not true
   then raise exception 'inv_dest'; end if;
  perform agronova_private.inv_leg(d,s.id,'@'||src.id,'transit',-q,0);
  perform agronova_private.inv_leg(d,s.id,d.bin,case when b->>'hold'='true' or d.expiry<d.day then 'hold' else 'free' end,q,0);
  update agronova_private.inv_docs set state=case when exists(select from agronova_private.inv_positions p where p.store=s.id and p.bin='@'||src.id
    and p.bucket='transit') then 'transit' else 'closed' end,version=version+1 where id=src.id;
 else
  if k in ('count','adjust','loss') and d.actor=who.id then raise exception 'inv_independent'; end if;
  if k='count' then
   select q-coalesce(sum(p.qty),0) into delta from agronova_private.inv_positions p where p.store=s.id and p.item=i.id and p.bin=d.bin
    and p.lot=d.lot and p.bucket='free';
   incoming:=delta>0; q:=abs(delta);
  elsif k='adjust' then if coalesce(b->>'direction','') not in ('in','out') then raise exception 'inv_qty'; end if; incoming:=b->>'direction'='in'; end if;
  if not valued and k not in ('receive','opening','loan','return','count','adjust','loss') then raise exception 'inv_kind'; end if;
  if k='loan' and (valued or not exists(select from public.employees where company_id=c and active and id=(b->>'employee')::uuid))
    then raise exception 'inv_kind'; end if;
  select coalesce(sum(l.qty),0),coalesce(sum(l.value_minor),0) into stock,total from agronova_private.inv_legs l
    where l.company_id=c and l.item=i.id and (i.tracking<>'serial' or l.lot=d.lot);
  if i.tracking='serial' and ((incoming and stock+q>1) or q>1 or
    (incoming and k<>'return' and exists(select from agronova_private.inv_docs a where a.item=i.id and a.lot=d.lot and a.state='posted' and a.kind='loan'
     and not exists(select from agronova_private.inv_docs t where t.original=a.id and t.kind='return' and t.state='posted'))))
    then raise exception 'inv_serial'; end if;
  if k in ('return','supplier_return','loss') then
   if (src.kind in ('issue','project','repair','loan') and k='return' and src.state='posted' and src.store=s.id or
       k='supplier_return' and src.kind='receive' and src.state='posted' and src.store=s.id or
       k='loss' and src.kind='transfer' and src.state='transit' and src.dest=s.id) is not true then raise exception 'inv_return'; end if;
   select coalesce(sum(a.qty),0) into prev from agronova_private.inv_docs a where a.original=src.id and a.state='posted';
   if k='supplier_return' then prev:=prev+coalesce((select sum(m.qty) from agronova_private.inv_matches m where m.receipt=src.id),0); end if;
   if prev+q>src.qty or src.expiry is distinct from d.expiry then raise exception 'inv_return'; end if;
   if k<>'loss' then amount_:=round(src.amount*(prev+q)/src.qty)-round(src.amount*prev/src.qty); end if;
  end if;
  if k='receive' and valued then
   select * into po from agronova_private.finance_items where company_id=c and kind='order' and state='open'
    and id=(b->>'order')::bigint and body->>'type'='stock' and body->>'warehouse'=s.id::text and body->>'stockItem'=i.id::text;
   if not found or q<>trunc(q) or q+(po.body->>'receivedUnits')::int>(po.body->>'units')::int or po.body->'offset'<>i.accrual
     then raise exception 'inv_order'; end if;
   amount_:=q*(po.body->>'price')::bigint;
   update agronova_private.finance_items set state=case when q+(body->>'receivedUnits')::int=(body->>'units')::int then 'received' else 'open' end,
    body=body||jsonb_build_object('receivedUnits',(q::int+(body->>'receivedUnits')::int)::text),version=version+1,
    updated_by=auth.uid(),updated_at=now() where id=po.id;
  elsif k='opening' then
   if exists(select from agronova_private.inv_legs l where l.store=s.id and l.item=i.id and l.bin=d.bin and l.lot=d.lot) then raise exception 'inv_opening'; end if;
   if valued then amount_:=agronova_private.ppm_positive(b->>'amount'); end if;
  elsif valued and q>0 and k not in ('return','supplier_return') then
   if stock<=0 and incoming then amount_:=agronova_private.ppm_positive(b->>'amount');
   elsif stock<=0 then raise exception 'inv_short';
   else amount_:=round(total*q/stock); end if;
  end if;
  if valued and q>0 and (amount_<=0 or (not incoming and (total<amount_ or (stock=q and total<>amount_)
     or (stock>q and total=amount_)))) then raise exception 'inv_value'; end if;
  if k='loss' then
   perform agronova_private.inv_leg(d,s.id,'@'||src.id,'transit',-q,-amount_);
   update agronova_private.inv_docs set state=case when exists(select from agronova_private.inv_positions p where p.store=s.id and p.bin='@'||src.id
    and p.bucket='transit') then 'transit' else 'closed' end,version=version+1 where id=src.id;
  elsif q>0 then
   if (incoming and (b->>'hold'='true' or d.expiry<d.day) and k<>'count') or (k='supplier_return' and b->>'hold'='true') then h:='hold'; end if;
   perform agronova_private.inv_leg(d,s.id,d.bin,h,case when incoming then q else -q end,case when incoming then amount_ else -amount_ end);
  end if;

  if valued and q>0 then
   if k='project' or (k='return' and src.kind='project') then
    if k='project' then
     select e.body into z from agronova_private.ppm_events e join agronova_private.wbs_nodes w on w.id=(b->>'task')::uuid
       join agronova_private.projects p on p.id=w.project_id and p.unit=s.unit and p.company_id=c
      where e.company_id=c and e.stage='approved' and e.kind='type' and e.body->>'task'=w.id::text and e.day<=d.day
       and e.body->>'type'='material' order by e.day desc limit 1;
     if z is null or z->'offset' is distinct from i.account or z->>'capital'='true' or lower(z->>'uom') is distinct from lower(i.uom)
        then raise exception 'inv_ppm'; end if;
     update agronova_private.inv_docs set amount=amount_ where id=d.id;
     body_:=jsonb_build_object('kind','material','task',b->>'task','stockDoc',d.id,'inventory',d.ref,'resource',i.code,
       'valuation',case when i.tracking='serial' then 'serial' else 'moving average' end,'device',nullif(b->>'device',''));
    else body_:=jsonb_build_object('kind','material_return','original',src.event_id); end if;
    z:=public.projects_ppm(c,'ppm_apply',jsonb_build_object('request_key','INV/'||d.id,
     'rows',jsonb_build_array(body_||jsonb_build_object('quantity',q,'ref','INV/'||d.ref,'day',d.day,'reason',b->>'note'))))#>'{rows,0}';
    ev:=(z->>'id')::uuid; jr:=(z#>>'{result,journal}')::bigint;
    if jr is null or abs((z#>>'{result,amount}')::bigint) is distinct from amount_ then raise exception 'inv_ppm'; end if;
   elsif k='opening' and b->>'existingGL'='true' then
    if coalesce(length(btrim(b->>'note')),0)<3 then raise exception 'inv_reason'; end if;
   else
    if k='repair' or (k='return' and src.kind='repair') then
     if not exists(select from agronova_private.repairs where company_id=c and id=d.repair_id and unit=s.unit and status in ('open','progress') and reported<=d.day)
       then raise exception 'inv_repair'; end if;
    end if;
    dr:=case when incoming then i.account when k='supplier_return' then i.accrual when k in ('count','adjust','loss') then i.variance else i.expense end;
    cr:=case when not incoming then i.account when k='receive' then i.accrual when k='return' then i.expense else i.variance end;
    if k='capitalize' then
     select * into book from agronova_private.finance_items where company_id=c and code=b->>'book' and kind='book' and state='active' and body->>'unit'=s.unit;
     if not found or q<>trunc(q) or book.body->'clearing'=i.account then raise exception 'op_book'; end if;
     dr:=book.body->'clearing'; finalise:=true;
    end if;
    if k='opening' then
     cr:=b->'offset';
     perform agronova_private.ar_account((select config from agronova_private.finance_setup where company_id=c),s.unit,cr,'Equity');
    end if;
    jr:=(public.finance_workspace(c,'save',jsonb_build_object('final',finalise,'document',
      jsonb_build_object('inventory_id',d.id,'source','GL','kind','manual','unit',s.unit,'ref','INV/'||d.ref,
      'party','','day',d.day,'description',k||' · '||i.code||' · '||s.code,
      'lines',jsonb_build_array(agronova_private.op_line(dr,amount_),agronova_private.op_line(cr,-amount_)))))->>'id')::bigint;
    if k='receive' then
     insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,journal_id,created_by,updated_by)
     values(c,'receipt',d.ref,'received',po.body||jsonb_build_object('receipt',d.ref,'received',d.day,'day',d.day,
      'units',q::int::text,'cost',amount_::text,'stockReceipt',d.id),po.id,jr,auth.uid(),auth.uid()) returning id into op;
    elsif k='capitalize' then
     insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
     values(c,'asset','INV/'||d.ref,'new',jsonb_build_object('origin','Inventory','book',book.code,'unit',s.unit,'description',i.name,
       'stockDoc',d.id,'day',d.day,'cost',amount_::text,'units',q::int::text,'serial',d.lot,'expense',book.body->'expense',
       'life',book.body->>'life','residual','0','clearing',dr),null,auth.uid(),auth.uid()) returning id into op;
    end if;
   end if;
  end if;
 end if;
 update agronova_private.inv_docs set state='posted',version=version+1,amount=amount_,journal_id=jr,event_id=ev,operation_id=op,reviewer=who.id where id=d.id;
end $$;


-- Reconcile all warehouses in one company by complete seven-segment account.
-- A shipment crosses the cutoff at its owned value, without a second GL entry.
create function agronova_private.inv_control(c uuid,m date) returns jsonb language sql stable
set search_path=pg_catalog,agronova_private,pg_temp as $$
 with cutoff as (select (m+interval '1 month')::date stop),
 accounts as (select distinct account codes from agronova_private.inv_catalog where company_id=c and account is not null and kind in ('stock','consumable')),
 stock as (select i.account codes,sum(l.value_minor) amount from agronova_private.inv_legs l join agronova_private.inv_docs d on d.id=l.doc join agronova_private.inv_catalog i on i.id=l.item
  where l.company_id=c and d.day<(select stop from cutoff) group by i.account),
 ledger as (select part->'codes' codes,sum((part->>'dr')::numeric-(part->>'cr')::numeric) amount
   from agronova_private.finance_journals j cross join lateral jsonb_array_elements(j.document->'lines') part
   where j.company_id=c and j.status='final' and (j.document->>'day')::date<(select stop from cutoff) group by part->'codes'),
 lines as (select a.codes,coalesce(s.amount,0) physical,coalesce(g.amount,0) gl,coalesce(s.amount,0)-coalesce(g.amount,0) difference
   from accounts a left join stock s using(codes) left join ledger g using(codes))
 select jsonb_build_object('month',to_char(m,'YYYY-MM'),'lines',(select jsonb_agg(jsonb_build_object(
   'codes',codes,'physical',physical::text,'gl',gl::text,'difference',difference::text) order by codes) from lines),
  'differences',(select count(*) from lines where difference<>0),
  'transit',(select coalesce(sum(l.qty),0) from agronova_private.inv_legs l join agronova_private.inv_docs d on d.id=l.doc where l.company_id=c and bucket='transit' and d.day<(select stop from cutoff)),
  'pending',(select count(*) from agronova_private.inv_docs d left join agronova_private.finance_journals j on j.id=d.journal_id where d.company_id=c
   and d.day<(select stop from cutoff) and (j.status='draft' or d.state in ('review','counting','reserved','picked'))),
  'unbilled',(select coalesce(sum(d.amount-coalesce((select sum(m1.net) from agronova_private.inv_matches m1 join agronova_private.ap_invoices a on a.id=m1.invoice
     join agronova_private.finance_journals j on j.id=a.journal_id where m1.receipt=d.id and j.status='final' and
     (j.document->>'day')::date<(select stop from cutoff)),0)-coalesce((select sum(t.amount) from agronova_private.inv_docs t
     where t.original=d.id and t.kind='supplier_return' and t.state='posted' and t.day<(select stop from cutoff)),0)),0)::text
     from agronova_private.inv_docs d where d.company_id=c and d.kind='receive' and d.state='posted' and d.day<(select stop from cutoff)))
$$;

create function agronova_private.inv_setup_guard() returns trigger language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if tg_table_name='finance_periods' then
  if new.module='INV' and exists(select from agronova_private.finance_periods p where p.company_id=new.company_id and p.module='INV'
    and p.inv_close is not null and p.month_start>=new.month_start) then raise exception 'inv_closed'; end if;
 elsif exists(select from agronova_private.inv_stores w where w.company_id=new.company_id and new.config#>>array['units',w.unit,'1'] is distinct from w.entity)
  or exists(select from agronova_private.inv_catalog i cross join lateral (values(i.account),(i.expense),(i.accrual),(i.variance)) a(codes)
    cross join lateral jsonb_array_elements_text(a.codes) with ordinality s(code,pos)
    where i.company_id=new.company_id and i.kind in ('stock','consumable') and i.state='active' and
      ((new.config->'values'->((s.pos-1)::text) ? s.code) is not true or
       (new.config->'disabled') ? ((s.pos-1)::text||':'||s.code))) then raise exception 'segment_in_use'; end if;
 return new;
end $$;
create trigger inv_setup_guard before update of config on agronova_private.finance_setup for each row execute function agronova_private.inv_setup_guard();
create trigger inv_period_guard before insert on agronova_private.finance_periods for each row execute function agronova_private.inv_setup_guard();
revoke all on function agronova_private.inv_control(uuid,date),agronova_private.inv_setup_guard() from public,anon,authenticated,service_role;

create function agronova_private.inv_snapshot(who public.employees) returns jsonb language plpgsql stable
set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=who.company_id; admin_ boolean:=who.role='admin'; ids bigint[]; cfg jsonb; r jsonb;
begin
 select config into cfg from agronova_private.finance_setup where company_id=c;
 if cfg is null then raise exception 'missing_setup'; end if;
 select array_agg(w.id) into ids from agronova_private.inv_stores w where w.company_id=c and
  (admin_ or exists(select from agronova_private.inv_access a where a.store=w.id and a.employee=who.id
    and current_date between coalesce(a.valid_from,'-infinity') and coalesce(a.valid_to,'infinity')));
 r:=jsonb_build_object('admin',admin_,'employee',who.id,'currency',cfg#>>'{ledger,currency}','scale',cfg#>'{ledger,scale}',
  'months',(select jsonb_agg(to_char(month_start,'YYYY-MM') order by month_start) from agronova_private.finance_periods where company_id=c and module='INV' and inv_close is null),
  'closed',(select jsonb_agg(inv_close order by month_start desc) from agronova_private.finance_periods where company_id=c and module='INV' and inv_close is not null and admin_),
  'stores',(select jsonb_agg((to_jsonb(w)-'company_id')||jsonb_build_object('role',case when admin_ then 'admin' else a.role end)
   ||jsonb_build_object('approval_units',case when not admin_ then a.approval_units end)
   order by w.code) from agronova_private.inv_stores w left join agronova_private.inv_access a on a.store=w.id and a.employee=who.id where w.id=any(ids)),
  'access',(select jsonb_agg(to_jsonb(a)-'company_id') from agronova_private.inv_access a where admin_ and a.company_id=c),
  'destinations',(select jsonb_agg(jsonb_build_object('id',w.id,'code',w.code,'entity',w.entity,'bins',w.bins,
    'items',(select jsonb_agg(t.item) from agronova_private.inv_stocking t where t.store=w.id)))
    from agronova_private.inv_stores w where w.company_id=c and w.state='active' and exists(
     select from agronova_private.inv_stores s where s.id=any(ids) and s.entity=w.entity)),
  'items',(select jsonb_agg((to_jsonb(i)-'company_id'-'account'-'expense'-'variance'-'accrual')||
    case when admin_ then jsonb_build_object('account',i.account,'accrual',i.accrual,'expense',i.expense,'variance',i.variance,
       'value',(select coalesce(sum(l.value_minor),0)::text from agronova_private.inv_legs l where l.item=i.id),
       'owned',(select coalesce(sum(l.qty),0)::text from agronova_private.inv_legs l where l.item=i.id)) else '{}'::jsonb end order by i.code)
    from agronova_private.inv_catalog i where i.company_id=c and (admin_ or exists(select from agronova_private.inv_stores w where w.id=any(ids) and w.entity=i.entity))),
  'links',(select jsonb_agg(to_jsonb(z)-'company_id') from agronova_private.inv_stocking z where z.store=any(ids)),
  'positions',(select jsonb_agg((to_jsonb(t)-'company_id') ||
    case when t.expiry<current_date then '{"available":0}'::jsonb else '{}'::jsonb end
    order by t.expiry,t.bin,t.lot) from agronova_private.inv_positions t where t.store=any(ids)),
  'staff',(select jsonb_agg(jsonb_build_object('id',e.id,'name',e.name) order by e.name)
    from public.employees e where e.company_id=c and e.active and (admin_ or ids is not null)),
  'tasks',(select jsonb_agg(jsonb_build_object('id',w.id,'label',p.code||' · '||w.name,'unit',p.unit,'segment',p.segment))
    from agronova_private.projects p join agronova_private.wbs_nodes w on w.project_id=p.id and w.kind='task' where p.company_id=c and p.state='active'
    and (admin_ or exists(select from agronova_private.inv_stores s where s.id=any(ids) and s.unit=p.unit))),
  'devices',(select jsonb_agg(jsonb_build_object('id',v.id,'task',w.id,'label',v.code)) from agronova_private.wbs_nodes w join agronova_private.contract_lines l
   on l.id=coalesce(w.line_id,w.stage_line_id) join agronova_private.install_pivots v on v.contract_id=l.contract_id
   join agronova_private.projects p on p.id=w.project_id where p.company_id=c and p.state='active' and w.kind='task'
    and (admin_ or exists(select from agronova_private.inv_stores s where s.id=any(ids) and s.unit=p.unit))),
  'repairs',(select jsonb_agg(jsonb_build_object('id',v.id,'label',v.vehicle||' · '||v.description,'unit',v.unit))
    from agronova_private.repairs v where v.company_id=c and v.status in ('open','progress') and
     (admin_ or exists(select from agronova_private.inv_stores s where s.id=any(ids) and s.unit=v.unit))),
  'suppliers',(select jsonb_agg(jsonb_build_object('id',v.id,'name',v.profile->>'name','sites',v.profile->'sites'))
   from agronova_private.ap_suppliers v where admin_ and v.company_id=c and v.profile->>'active'='true'),
  'books',(select jsonb_agg(jsonb_build_object('code',f.code,'unit',f.body->>'unit')) from agronova_private.finance_items f where
   f.company_id=c and f.kind='book' and f.state='active' and admin_),
  'purchases',(select jsonb_agg(jsonb_build_object('id',f.id,'version',f.version,'code',f.code,'kind',f.kind,
    'store',f.body->'warehouse','item',f.body->'stockItem','supplier',f.body->>'supplier','supplierId',f.body->>'stockSupplier',
    'balance',(f.body->>'units')::int-coalesce((f.body->>'receivedUnits')::int,0),
    'price',case when admin_ then f.body->>'price' end)) from agronova_private.finance_items f
   where f.company_id=c and f.kind in ('pr','order') and f.body->>'type'='stock' and f.state='open'
    and (f.body->>'warehouse')::bigint=any(ids)),
  'docs',(select jsonb_agg((to_jsonb(d)-'company_id'-'body'-'amount')||jsonb_build_object(
    'actorName',e.name,'note',d.body->>'note','direction',d.body->>'direction','hold',d.body->>'hold','employee',d.body->>'employee',
    'task',d.body->>'task','book',d.body->>'book','device',d.body->>'device','order',d.body->>'order','due',d.body->>'due',
    'remaining',d.qty-coalesce((select sum(x.qty) from agronova_private.inv_docs x where x.original=d.id and x.state='posted'),0)
      -coalesce((select sum(m.qty) from agronova_private.inv_matches m where m.receipt=d.id),0))||
    case when admin_ then jsonb_build_object('amount',coalesce(d.amount::text,d.body->>'amount'),'price',coalesce(d.body->>'price',f.body->>'price'),
     'existingGL',d.body->>'existingGL','offset',d.body->'offset','status',j.status,'journalVersion',j.version,
     'supplier',f.body->>'supplier','po',f.body->>'po','supplierId',f.body->'stockSupplier','assetState',f.state,
     'matches',(select jsonb_agg(jsonb_build_object('invoice',a.body->>'number','qty',m.qty,'state',a.state,'journal',a.journal_id))
       from agronova_private.inv_matches m join agronova_private.ap_invoices a on a.id=m.invoice where m.receipt=d.id)) else '{}'::jsonb end order by d.id desc)
    from agronova_private.inv_docs d join public.employees e on e.id=d.actor left join agronova_private.finance_journals j on j.id=d.journal_id
    left join agronova_private.finance_items f on f.id=d.operation_id where d.company_id=c and (d.store=any(ids) or d.dest=any(ids))),
  'movements',(select jsonb_agg((to_jsonb(l)-'company_id'-'value_minor')||jsonb_build_object('value',case when admin_ then l.value_minor::text end)
    order by l.id desc) from agronova_private.inv_legs l where l.store=any(ids)));
 return r;
end $$;

create function agronova_private.inv_match(d agronova_private.inv_docs,x jsonb) returns jsonb language plpgsql
set search_path=pg_catalog,agronova_private,pg_temp as $$
declare r agronova_private.finance_items; supp agronova_private.ap_suppliers; c uuid:=d.company_id; q numeric:=(x->>'qty')::numeric;
 invoice_day date:=(x->>'day')::date; net bigint; res jsonb; b jsonb;
begin
 select * into r from agronova_private.finance_items f where f.company_id=c and f.id=d.operation_id and f.kind='receipt' and f.body->>'type'='stock';
 if r.id is null or not exists(select from agronova_private.finance_journals where id=d.journal_id and status='final') or
   (q>0 and q=trunc(q) and invoice_day>=d.day and q+coalesce((select sum(qty) from agronova_private.inv_matches where receipt=d.id),0)+
    coalesce((select sum(qty) from agronova_private.inv_docs where original=d.id and state='posted'),0)<=d.qty) is not true then raise exception 'inv_match'; end if;
 select * into supp from agronova_private.ap_suppliers where company_id=c and id=(x->>'supplier')::uuid and profile->>'active'='true'
  and profile->>'name'=r.body->>'supplier' and (r.body->>'stockSupplier' is null or id::text=r.body->>'stockSupplier');
 if not found then raise exception 'supplier_changed'; end if;
 net:=q*(r.body->>'price')::bigint;
 if net is distinct from (x->>'amount')::bigint then raise exception 'inv_match'; end if;
 b:=jsonb_build_object('stockReceipt',d.id,'number',btrim(x->>'number'),'site',x->>'site','unit',r.body->>'unit',
   'po',r.body->>'po','description','Inventory · '||d.ref,'day',invoice_day,'invoiceDay',invoice_day,
   'due',invoice_day+(supp.profile->>'terms')::int,'taxAccount','','total',net::text,'lines',
   jsonb_build_array(jsonb_build_object('codes',r.body->'offset','net',net::text,'rate',0,'note',d.ref||' · '||q)));
 perform set_config('agronova.inv_doc',d.id::text,true);
 res:=public.finance_ap(c,'ap_invoice_save',jsonb_build_object('supplier_id',supp.id,'supplier_version',supp.version,'body',b));
 insert into agronova_private.inv_matches values(c,d.id,(res->>'id')::bigint,q,net);
 return res;
end $$;


create function public.inventory_workspace(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=p_company; a text:=p_action; x jsonb:=p_data; who public.employees; admin_ boolean; role_ text; prev agronova_private.inv_steps;
 cfg jsonb; s agronova_private.inv_stores; i agronova_private.inv_catalog; d agronova_private.inv_docs; src agronova_private.inv_docs; dest_ agronova_private.inv_stores; k text:=x->>'kind';
 rid bigint:=(x->>'id')::bigint; item_ bigint:=(x->>'item')::bigint; sid bigint:=(x->>'store')::bigint;
 q numeric:=(x->>'qty')::numeric; h text:=coalesce(nullif(btrim(x->>'bin'),''),'MAIN');
 lot_ text:=upper(btrim(coalesce(x->>'lot',''))); exp date:=nullif(x->>'expiry','')::date;
 code_ text:=upper(btrim(x->>'code')); bar text:=nullif(upper(btrim(x->>'barcode')),'');
 token_ uuid:=(x->>'key')::uuid; res jsonb:='{}'; line jsonb; supp agronova_private.ap_suppliers; f agronova_private.finance_items; day_ date:=(x->>'day')::date;
begin
 if a is null or jsonb_typeof(x) is distinct from 'object' or length(x::text)>500000 or auth.uid() is null then raise exception 'inv_fields'; end if;
 if a<>'inv_load' then perform pg_advisory_xact_lock(hashtextextended(c::text,119)); end if;
 select * into who from public.employees where company_id=c and active and user_id=auth.uid();
 if not found then raise exception 'access_denied'; end if;
 admin_:=who.role='admin';
 if a='inv_load' then return agronova_private.inv_snapshot(who); end if;
 if a='inv_control' and admin_ then return agronova_private.inv_control(c,((x->>'month')||'-01')::date); end if;
 if a='inv_repair_costs' and who.role in ('admin','manager') then
  return jsonb_build_object('requests',(select jsonb_agg(jsonb_build_object('id',-v.id,'repair_id',v.repair_id,
   'route','inventory','cost_type','parts','description',m.code||' · '||m.name,'ref',v.ref,'can_bill',false))
   from agronova_private.inv_docs v join agronova_private.inv_catalog m on m.id=v.item where v.company_id=c and v.kind='repair' and v.state='posted'),
   'movements',(select jsonb_agg(jsonb_build_object('request_id',-coalesce(v.original,v.id),'origin','INV/'||v.id,
     'source','inventory','ref',v.ref,'status',j.status,'day',v.day,'journal_id',j.id,'net',
     (case when v.kind='return' then -v.amount else v.amount end)::text))
     from agronova_private.inv_docs v join agronova_private.finance_journals j on j.id=v.journal_id where v.company_id=c and v.repair_id is not null and v.state='posted'));
 end if;
 if token_ is null or who.role='viewer' then raise exception 'access_denied'; end if;
 select * into prev from agronova_private.inv_steps where company_id=c and actor=who.id and token=token_;
 if found then
  if prev.action<>a or prev.payload<>x then raise exception 'stale'; end if;
  return prev.result;
 end if;
 select config into cfg from agronova_private.finance_setup where company_id=c;
 if cfg is null then raise exception 'missing_setup'; end if;
 if a in ('inv_store','inv_access','inv_state','inv_bin','inv_activate','inv_order','inv_match','inv_final','inv_import','inv_reject_item') and not admin_
   then raise exception 'access_denied'; end if;
 if a in ('inv_approve','inv_cancel','inv_pick','inv_ship','inv_match','inv_final','inv_counted') then
  select * into d from agronova_private.inv_docs where company_id=c and id=rid and version=(x->>'version')::int;
  if not found then raise exception 'stale'; end if;
  sid:=d.store;
 end if;
 if a not in ('inv_store','inv_import','inv_close') then
  select * into s from agronova_private.inv_stores where company_id=c and id=sid;
  if not found then raise exception 'inv_store'; end if;
  select role into role_ from agronova_private.inv_access where company_id=c and store=s.id and employee=who.id
    and current_date between coalesce(valid_from,'-infinity') and coalesce(valid_to,'infinity');
  if not admin_ and coalesce(role_,'') not in ('operator','supervisor') then raise exception 'access_denied'; end if;
  if s.state<>'active' and a not in ('inv_state','inv_access','inv_bin','inv_cancel','inv_final','inv_match') then raise exception 'inv_store'; end if;
 end if;
 if a='inv_close' then
  if not admin_ then raise exception 'access_denied'; end if;
  select min(month_start) into day_ from agronova_private.finance_periods where company_id=c and module='INV' and inv_close is null;
  if day_ is null or to_char(day_,'YYYY-MM') is distinct from x->>'month' then raise exception 'inv_period'; end if;
  res:=agronova_private.inv_control(c,day_);
  if res is distinct from x->'review' or (res->>'pending')::int<>0 or (res->>'differences')::int<>0 then raise exception 'inv_busy'; end if;
  update agronova_private.finance_periods set inv_close=res||jsonb_build_object('actor',who.id,'closedAt',now())
    where company_id=c and module='INV' and month_start=day_;
 elsif a='inv_store' then
  if (cfg->'units' ? (x->>'unit')) is not true then raise exception 'inv_store'; end if;
  insert into agronova_private.inv_stores(company_id,code,name,site,unit,entity) values(c,code_,btrim(x->>'name'),btrim(x->>'site'),x->>'unit',
    cfg#>>array['units',x->>'unit','1']) returning * into s;
  insert into agronova_private.inv_access values(c,s.id,who.id,'supervisor');
  res:=jsonb_build_object('store',s.id);
 elsif a='inv_import' then
  if coalesce(jsonb_array_length(x->'rows'),0) not between 1 and 200 then raise exception 'inv_fields'; end if;
  for line in select value from jsonb_array_elements(x->'rows') loop
   perform public.inventory_workspace(c,'inv_new',line||jsonb_build_object('kind','opening','key',gen_random_uuid(),'submit',true));
  end loop;
  res:=jsonb_build_object('count',jsonb_array_length(x->'rows'));
 elsif a='inv_state' then
  if s.version is distinct from (x->>'version')::int or s.state='closed' or x->>'state'='draft' then raise exception 'stale'; end if;
  if x->>'state'='active' and (not exists(select from agronova_private.finance_periods where company_id=c and module='INV')
   or not exists(select from agronova_private.inv_access a1 join public.employees e on e.id=a1.employee where a1.store=s.id and e.active and a1.role<>'view'
    and current_date between coalesce(a1.valid_from,'-infinity') and coalesce(a1.valid_to,'infinity')))
   then raise exception 'inv_period'; end if;
  if x->>'state'='closed' and (exists(select from agronova_private.inv_positions p where p.store=s.id) or exists(select from agronova_private.inv_docs z
    left join agronova_private.finance_journals j on j.id=z.journal_id where (z.store=s.id or z.dest=s.id) and
     (z.state not in ('closed','posted','cancelled') or j.status='draft' or (z.kind='loan' and z.state='posted' and
      z.qty>(select coalesce(sum(t.qty),0) from agronova_private.inv_docs t where t.original=z.id and t.state='posted'))))
    or exists(select from agronova_private.finance_items where company_id=c and kind in ('pr','order') and state='open' and body->>'warehouse'=s.id::text))
   then raise exception 'inv_busy'; end if;
  update agronova_private.inv_stores set state=x->>'state',version=version+1 where id=s.id;
 elsif a='inv_bin' then
  if code_ !~ '^[A-Z0-9._/-]{1,32}$' or code_=any(s.bins) then raise exception 'inv_bin'; end if;
  update agronova_private.inv_stores set bins=array_append(bins,code_),version=version+1 where id=s.id;
 elsif a='inv_access' then
  if not exists(select from public.employees where company_id=c and id=(x->>'employee')::uuid and active)
   then raise exception 'access_denied'; end if;
  delete from agronova_private.inv_access where store=s.id and employee=(x->>'employee')::uuid;
  if x->>'role'<>'remove' then insert into agronova_private.inv_access values(c,s.id,(x->>'employee')::uuid,x->>'role',
    (x->>'from')::date,(x->>'until')::date,case when x->>'role'='supervisor' then nullif(x->>'limit','')::numeric end); end if;
  if s.state='active' and not exists(select from agronova_private.inv_access a1 join public.employees e on e.id=a1.employee where a1.store=s.id
    and e.active and a1.role<>'view' and current_date between coalesce(a1.valid_from,'-infinity') and coalesce(a1.valid_to,'infinity'))
    then raise exception 'inv_busy'; end if;
 elsif a='inv_item' then
  if exists(select from agronova_private.inv_catalog v where v.company_id=c and (v.code=bar or v.barcode=code_)) then raise exception 'inv_duplicate'; end if;
  insert into agronova_private.inv_catalog(company_id,entity,code,name,arabic,barcode,category,kind,uom,pack,tracking,expires)
  values(c,s.entity,code_,btrim(x->>'name'),btrim(x->>'arabic'),bar,x->>'category',k,btrim(x->>'uom'),
    coalesce((x->>'pack')::int,1),x->>'tracking',coalesce((x->>'expires')::boolean,false)) returning * into i;
  insert into agronova_private.inv_stocking(company_id,store,item) values(c,s.id,i.id);
  res:=jsonb_build_object('item',i.id);
 elsif a in ('inv_activate','inv_reject_item','inv_link') then
  select * into i from agronova_private.inv_catalog where id=item_ and company_id=c and entity=s.entity;
  if not found then raise exception 'inv_kind'; end if;
  if a='inv_link' then
   if i.state<>'active' then raise exception 'inv_kind'; end if;
   if not admin_ and role_<>'supervisor' and exists(select from agronova_private.inv_stocking where store=s.id and item=i.id)
    then raise exception 'access_denied'; end if;
   insert into agronova_private.inv_stocking values(c,s.id,i.id,coalesce((x->>'minimum')::numeric,0),coalesce((x->>'maximum')::numeric,0))
    on conflict(store,item) do update set minimum=excluded.minimum,maximum=excluded.maximum;
  else
   if i.state<>'pending' then raise exception 'stale'; end if;
   if a='inv_activate' and i.kind in ('stock','consumable') then
    perform agronova_private.ar_account(cfg,s.unit,x->'account','Asset');
    perform agronova_private.ar_account(cfg,s.unit,x->'expense','Expense');
    perform agronova_private.ar_account(cfg,s.unit,x->'accrual','Liability');
    perform agronova_private.ar_account(cfg,s.unit,x->'variance','Expense');
   end if;
   update agronova_private.inv_catalog set state=case when a='inv_activate' then 'active' else 'rejected' end,
    account=x->'account',expense=x->'expense',accrual=x->'accrual',variance=x->'variance' where id=i.id;
  end if;
 elsif a='inv_order' then
  select * into f from agronova_private.finance_items where company_id=c and id=rid and kind='pr' and body->>'warehouse'=s.id::text and body->>'type'='stock';
  select * into supp from agronova_private.ap_suppliers where company_id=c and id=(x->>'supplier')::uuid and profile->>'active'='true';
  if f.id is null or supp.id is null then raise exception 'inv_order'; end if;
  res:=public.finance_operations(c,'op_order',jsonb_build_object('id',rid,'version',x->'version','body',
   jsonb_build_object('code',code_,'supplier',supp.profile->>'name','offset',f.body->'offset')));
  update agronova_private.finance_items set body=body||jsonb_build_object('stockSupplier',supp.id) where company_id=c and kind='order' and parent_id=f.id;
 elsif a='inv_match' then
  res:=agronova_private.inv_match(d,x);
 elsif a='inv_final' then
  res:=public.finance_workspace(c,'post',jsonb_build_object('id',d.journal_id,'version',x->'journalVersion'));
 elsif a='inv_new' then
  if k<>'pr' and not exists(select from agronova_private.finance_periods where company_id=c and module='INV' and inv_close is null
    and month_start=date_trunc('month',day_)) then raise exception 'inv_period'; end if;
  select v.* into i from agronova_private.inv_catalog v join agronova_private.inv_stocking st on st.item=v.id and st.store=s.id
   where v.id=item_ and v.company_id=c and v.state='active' and v.entity=s.entity;
  if not found then raise exception 'inv_kind'; end if;
  if x->>'packs'='true' then
   if k not in ('pr','receive') or i.tracking='serial' or q<>trunc(q) then raise exception 'inv_qty'; end if;
   q:=q*i.pack;
  end if;
  if k='count' then q:=0; end if;
  if (q>=0 and (q>0 or k='count') and day_ is not null and h=any(s.bins) and length(btrim(x->>'ref')) between 1 and 50) is not true
   then raise exception 'inv_qty'; end if;
  if k in ('adjust','loss','supplier_return','loan','project','repair','issue') and coalesce(length(btrim(x->>'note')),0)<3
    then raise exception 'inv_reason'; end if;
  if k='opening' then
   if not admin_ then raise exception 'access_denied'; end if;
   if not exists(select from agronova_private.finance_periods where company_id=c and module='INV' and is_first and month_start=date_trunc('month',day_))
      then raise exception 'inv_period'; end if;
   if (i.tracking='none')<>(lot_='') or i.expires<>(exp is not null) or (i.tracking='serial' and q<>1) then raise exception 'inv_lot'; end if;
   if exists(select from agronova_private.inv_docs z where z.company_id=c and z.item=i.id and z.lot=lot_ and z.state='review' and z.kind='opening'
     and (i.tracking='serial' or (z.store=s.id and z.bin=h))) or exists(select from agronova_private.inv_legs l where l.item=i.id and l.lot=lot_
     and (i.tracking='serial' or (l.store=s.id and l.bin=h))) then raise exception 'inv_opening'; end if;
   if i.kind in ('stock','consumable') then
    perform agronova_private.ppm_positive(x->>'amount');
    if x->>'existingGL'='true' then
     if coalesce(length(btrim(x->>'note')),0)<3 then raise exception 'inv_reason'; end if;
    else perform agronova_private.ar_account(cfg,s.unit,x->'offset','Equity'); end if;
   end if;
  end if;
  if k='loan' and ((x->>'due')::date>=day_) is not true then raise exception 'inv_fields'; end if;
  if k in ('return','supplier_return','delivery','loss') then
   select * into src from agronova_private.inv_docs where company_id=c and id=(x->>'original')::bigint and item=i.id and
    (case when k in ('delivery','loss') then dest else store end)=s.id;
   if not found then raise exception 'inv_return'; end if;
   if k='delivery' and src.shipper=who.id then raise exception 'inv_independent'; end if;
   lot_:=src.lot; exp:=src.expiry;
  elsif k='transfer' then
   select * into dest_ from agronova_private.inv_stores where company_id=c and id=(x->>'dest')::bigint and entity=s.entity and state='active' and id<>s.id;
   if not found then raise exception 'inv_dest'; end if;
  end if;
  if k='count' and exists(select from agronova_private.inv_docs where store=s.id and bin=h and state in ('reserved','picked')) then raise exception 'inv_busy'; end if;
  insert into agronova_private.inv_docs(company_id,ref,kind,store,dest,item,bin,target,lot,expiry,day,qty,state,actor,body,original,repair_id)
    values(c,btrim(x->>'ref'),k,s.id,dest_.id,i.id,h,x->>'target',lot_,exp,day_,q,
     case when k='count' then 'counting' else 'review' end,who.id,x,src.id,
     case when k='repair' then (x->>'repair')::bigint when k='return' then src.repair_id end) returning * into d;
  if k in ('move','hold','delivery','loan') or (k='return' and src.kind='loan') or
    (admin_ and k not in ('transfer','count','adjust','loss') and (x->>'submit') is distinct from 'true') then
    perform agronova_private.inv_apply(d,who,coalesce((x->>'final')::boolean,false));
  end if;
 elsif a='inv_counted' and d.state='counting' and d.actor=who.id and q>=0 then
  update agronova_private.inv_docs set qty=q,state='review',version=version+1,body=body||jsonb_build_object('note',x->>'note','amount',x->>'amount')
   where id=d.id;
 elsif a='inv_cancel' and d.state in ('review','reserved','picked','counting') then
  if not admin_ and role_<>'supervisor' and d.actor<>who.id then raise exception 'access_denied'; end if;
  update agronova_private.inv_docs set state='cancelled',reviewer=who.id,version=version+1 where id=d.id;
 elsif a='inv_approve' and d.state='review' then
  if not admin_ and (role_<>'supervisor' or d.kind not in ('transfer','release') or exists(
    select from agronova_private.inv_access where store=s.id and employee=who.id and d.qty>approval_units)) then raise exception 'access_denied'; end if;
  perform agronova_private.inv_apply(d,who,coalesce((x->>'final')::boolean,false));
 elsif a='inv_pick' and d.kind='transfer' and d.state='reserved' then
  update agronova_private.inv_docs set state='picked',version=version+1 where id=d.id;
 elsif a='inv_ship' and d.kind='transfer' and d.state='picked' then
  if not exists(select from agronova_private.inv_stores where id=d.dest and state='active') then raise exception 'inv_dest'; end if;
  if day_ is null or day_<d.day or d.expiry<day_ or exists(select from agronova_private.inv_legs l join agronova_private.inv_docs z on z.id=l.doc where l.item=d.item and z.day>day_)
   then raise exception 'inv_date'; end if;
  if not exists(select from agronova_private.finance_periods where company_id=c and module='INV' and inv_close is null and month_start=date_trunc('month',day_))
    then raise exception 'inv_period'; end if;
  q:=coalesce(q,d.qty);
  if q<=0 or q>d.qty or (q<d.qty and exists(select from agronova_private.inv_catalog where id=d.item and tracking='serial'))
    then raise exception 'inv_qty'; end if;
  -- Preserve the allocation for a later dispatch without moving those units twice.
  if q<d.qty then
   insert into agronova_private.inv_docs(company_id,ref,kind,store,dest,item,bin,target,lot,expiry,day,qty,state,actor,reviewer,body,split_from)
    values(c,left(d.ref,27)||'-R'||d.id,'transfer',d.store,d.dest,d.item,d.bin,d.target,d.lot,d.expiry,day_,d.qty-q,
     'reserved',d.actor,d.reviewer,d.body,d.id);
  end if;
  update agronova_private.inv_docs set state='transit',shipper=who.id,version=version+1,day=day_,qty=q,handover=nullif(btrim(x->>'handover'),'')
    where id=d.id returning * into d;
  perform agronova_private.inv_leg(d,s.id,d.bin,'free',-d.qty,0);
  perform agronova_private.inv_leg(d,d.dest,'@'||d.id,'transit',d.qty,0);
 else raise exception 'stale';
 end if;
 if d.id is not null then
  select res||jsonb_build_object('doc',v.id,'ref',v.ref,'state',v.state,'journal',v.journal_id) into res from agronova_private.inv_docs v where v.id=d.id;
 end if;
 perform set_config('agronova.inv_doc','',true);
 insert into agronova_private.inv_steps(company_id,actor,token,action,payload,result) values(c,who.id,token_,a,x,res);
 return res;
exception when unique_violation then raise exception 'inv_duplicate';
 when check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range or datetime_field_overflow or invalid_datetime_format then raise exception 'inv_fields';
end $$;

revoke all on function agronova_private.inv_leg(agronova_private.inv_docs,bigint,text,text,numeric,bigint), agronova_private.inv_apply(agronova_private.inv_docs,public.employees,boolean),
 agronova_private.inv_match(agronova_private.inv_docs,jsonb),agronova_private.inv_snapshot(public.employees),agronova_private.inv_guard(),agronova_private.inv_immutable(),
 public.inventory_workspace(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.inventory_workspace(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
