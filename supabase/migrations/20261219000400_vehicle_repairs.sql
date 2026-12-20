begin;

-- The asset is only a reference. These tables never update book values.
create table agronova_private.repairs (
 id bigint generated always as identity primary key,
 company_id uuid not null, asset_id bigint not null, unit text not null,
 vehicle text not null, reported date not null, odometer bigint not null check(odometer>=0),
 maintenance text not null check(maintenance in ('scheduled','unscheduled')),
 fault text not null check(fault in ('engine','brakes','electrical','tyres','suspension','cooling','transmission','service','body','other')),
 description text not null check(length(btrim(description)) between 1 and 400),
 employee text not null check(length(btrim(employee)) between 1 and 160),
 stopped date, ready date, status text not null check(status in ('open','progress','ready','closed')),
 version int not null default 1, created_by uuid not null, updated_by uuid not null,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 check(ready is null or (ready>=reported and (stopped is null or ready>=stopped))),
 check((status in ('ready','closed'))=(ready is not null)),
 unique(company_id,id), foreign key(company_id,asset_id) references agronova_private.finance_items(company_id,id)
);
create table agronova_private.repair_requests (
 id bigint generated always as identity primary key, company_id uuid not null, repair_id bigint not null,
 ref text not null check(length(btrim(ref)) between 1 and 80),
 route text not null check(route in ('direct','procurement')),
 description text not null check(length(btrim(description)) between 1 and 250),
 cost_type text not null check(cost_type in ('parts','labor','rental','other')),
 rental_start date, rental_end date, approved_by text,
 pr_id bigint, supplier_id uuid, invoice_number text, invoice_date date, amount bigint,
 filename text, attachment bytea, created_by uuid not null, created_at timestamptz not null default now(),
 foreign key(company_id,repair_id) references agronova_private.repairs(company_id,id),
 foreign key(company_id,pr_id) references agronova_private.finance_items(company_id,id),
 foreign key(company_id,supplier_id) references agronova_private.ap_suppliers(company_id,id),
 check(amount is null or amount between 1 and 999999999999999),
 check(cost_type<>'rental' or (rental_start is not null and rental_end is not null and rental_end>=rental_start
   and approved_by is not null and length(btrim(approved_by)) between 1 and 160)),
 check((route='direct' and supplier_id is not null and attachment is not null and pr_id is null) or
       (route='procurement' and pr_id is not null and supplier_id is null and attachment is null))
);
-- The cost reference identifies one job within an incident, across both routes.
create unique index repair_job_once on agronova_private.repair_requests(company_id,repair_id,lower(btrim(ref)));
create table agronova_private.repair_lines (
 invoice_id bigint not null references agronova_private.ap_invoices(id),
 line_no int not null, request_id bigint not null references agronova_private.repair_requests(id),
 receipt_id bigint references agronova_private.finance_items(id), net bigint not null check(net>0),
 primary key(invoice_id,line_no)
);
create index repair_reserved on agronova_private.repair_lines(request_id,receipt_id);
create table agronova_private.repair_team (
 company_id uuid not null, unit text not null, employee_id uuid not null references public.employees(id),
 primary key(company_id,unit,employee_id)
);
create table agronova_private.vehicle_readings (
 company_id uuid not null, asset_id bigint not null, day date not null, km bigint not null check(km>=0),
 evidence text not null check(length(btrim(evidence)) between 1 and 200), verified_by uuid not null,
 primary key(company_id,asset_id,day),
 foreign key(company_id,asset_id) references agronova_private.finance_items(company_id,id)
);
create table agronova_private.vehicle_peers (
 company_id uuid not null, asset_id bigint not null, model text not null, model_year int not null,
 usage text not null, threshold numeric check(threshold>0), approved_by uuid not null,
 primary key(company_id,asset_id),
 foreign key(company_id,asset_id) references agronova_private.finance_items(company_id,id)
);
create table agronova_private.repair_credits (
 company_id uuid not null, origin text not null, journal_id bigint references agronova_private.finance_journals(id),
 line_no int not null, linked_by uuid not null, primary key(journal_id,line_no)
);
do $$ declare t text;
begin
 foreach t in array array['repairs','repair_requests','repair_lines','repair_team','vehicle_readings','vehicle_peers','repair_credits'] loop
   execute format('alter table agronova_private.%I enable row level security',t);
   execute format('revoke all on agronova_private.%I from public,anon,authenticated',t);
 end loop;
end $$;

create function agronova_private.repair_ap_allowed(c uuid,u text) returns boolean
language sql stable set search_path='' as $$
 select exists(select 1 from public.employees e where e.active and e.user_id=auth.uid() and e.company_id=c
   and (e.role='admin' or (e.role='manager' and exists(select 1 from agronova_private.repair_team t
      where t.company_id=c and t.unit=u and t.employee_id=e.id))))
$$;

-- Orders and partial receipts are built from their parent line by finance_operations.
-- Resolve the confirmed supplier once. A later name change cannot reassign a receipt.
create function agronova_private.repair_order() returns trigger language plpgsql set search_path='' as $$
declare sid uuid;
begin
 if new.body ? 'repair' then
   if new.body->>'type' is distinct from 'service' then raise exception 'repair_service'; end if;
   if new.kind='order' then
     select (array_agg(id))[1] into sid from agronova_private.ap_suppliers
       where company_id=new.company_id and profile->>'active'='true'
       and lower(btrim(profile->>'name'))=lower(btrim(new.body->>'supplier')) having count(*)=1;
     if sid is null then raise exception 'repair_supplier'; end if;
     new.body:=new.body||jsonb_build_object('repairSupplier',sid);
   end if;
 end if;
 return new;
end $$;
create trigger repair_order before insert on agronova_private.finance_items
 for each row when(new.kind in ('order','receipt')) execute function agronova_private.repair_order();

-- finance_ap takes the same company lock before every write. Reserve on draft
-- save, including multiple lines on the same invoice, and release on edit.
create function agronova_private.repair_validate_invoice() returns trigger language plpgsql set search_path='' as $$
declare
 l jsonb; tag jsonb; n int:=0; cfg jsonb; used_ numeric; rid bigint; net_ bigint;
 req agronova_private.repair_requests%rowtype; rep agronova_private.repairs%rowtype;
 rc agronova_private.finance_items%rowtype; repair_po bigint; matched_po boolean:=false;
begin
 if nullif(btrim(new.body->>'po'),'') is not null then
   select p.id into repair_po from agronova_private.finance_items p
    where p.company_id=new.company_id and p.kind='order' and p.body ? 'repair'
     and p.body->>'unit'=new.body->>'unit' and lower(p.code)=lower(btrim(new.body->>'po'));
 end if;
 if tg_op='UPDATE' and exists(select from agronova_private.repair_lines where invoice_id=old.id)
     and not agronova_private.repair_ap_allowed(old.company_id,old.body->>'unit')
     then raise exception 'repair_access'; end if;
 if not exists(select from jsonb_array_elements(new.body->'lines') x where x ? 'repair')
    and not exists(select from agronova_private.repair_lines where invoice_id=new.id) then
   if repair_po is not null then raise exception 'repair_match'; end if;
   return new;
 end if;
 if new.state<>'draft' or not agronova_private.repair_ap_allowed(new.company_id,new.body->>'unit')
    then raise exception 'repair_access'; end if;
 perform pg_advisory_xact_lock(hashtextextended(new.company_id::text,119));
 select config into cfg from agronova_private.finance_setup where company_id=new.company_id;
 delete from agronova_private.repair_lines where invoice_id=new.id;
 for l in select value from jsonb_array_elements(new.body->'lines') loop
   n:=n+1;
   if not l ? 'repair' then continue; end if;
   tag:=l->'repair'; rid:=(tag->>'receiptId')::bigint; net_:=(l->>'net')::bigint;
   select * into req from agronova_private.repair_requests
     where company_id=new.company_id and id=(tag->>'requestId')::bigint;
   select * into rep from agronova_private.repairs where company_id=new.company_id and id=req.repair_id;
   if rep.id is null or rep.unit is distinct from new.body->>'unit'
     or tag is distinct from jsonb_strip_nulls(jsonb_build_object('repairId',rep.id,'assetId',rep.asset_id,
      'vehicle',rep.vehicle,'requestId',req.id,'receiptId',rid,'costType',req.cost_type,
      'rentalStart',req.rental_start,'rentalEnd',req.rental_end,'approvedBy',req.approved_by))
     then raise exception 'repair_link'; end if;
   if req.route='direct' then
     if rid is not null or req.supplier_id<>new.supplier_id
        or (req.invoice_number is not null and lower(req.invoice_number)<>lower(btrim(new.body->>'number')))
        or (req.invoice_date is not null and req.invoice_date<>(new.body->>'invoiceDay')::date)
        or (req.amount is not null and req.amount<>net_)
        then raise exception 'repair_direct'; end if;
     if exists(select from agronova_private.repair_lines where request_id=req.id) then raise exception 'repair_reserved'; end if;
     perform agronova_private.ar_account(cfg,rep.unit,l->'codes','Expense');
   else
     select f.* into rc from agronova_private.finance_items f
       join agronova_private.finance_items po on po.id=f.parent_id and po.company_id=f.company_id
       join agronova_private.finance_journals j on j.company_id=f.company_id and j.id=f.journal_id
       where f.company_id=new.company_id and f.kind='receipt' and f.id=rid and f.state='received'
         and po.kind='order' and po.parent_id=req.pr_id and f.body#>>'{repair,requestId}'=req.id::text
         and f.body->>'repairSupplier'=new.supplier_id::text and j.status='final'
         and j.document->>'operation_id'=f.id::text and f.body->>'type'='service';
     if not found or l->'codes' is distinct from rc.body->'offset'
       or new.body->>'day'<rc.body->>'day' then raise exception 'repair_match'; end if;
     if rc.parent_id=repair_po then matched_po:=true; end if;
     select coalesce(sum(net),0) into used_ from agronova_private.repair_lines where receipt_id=rid;
     if used_+net_>(rc.body->>'cost')::bigint then raise exception 'repair_reserved'; end if;
   end if;
   insert into agronova_private.repair_lines values(new.id,n,req.id,rid,net_);
 end loop;
 if repair_po is not null and not matched_po then raise exception 'repair_match'; end if;
 return new;
end $$;
create trigger repair_invoice after insert or update of body,supplier_id on agronova_private.ap_invoices
 for each row execute function agronova_private.repair_validate_invoice();

-- Only a receipt or a direct invoice is a charge. Matched AP lines settle
-- the liability and are shown separately, never as another expense.
create view agronova_private.repair_movements as
 select q.company_id,q.id request_id,'R'||r.id as origin,r.id receipt_id,null::bigint invoice_id,
   r.code ref,r.body->>'po' po,(r.body->>'repairSupplier')::uuid supplier_id,
   r.body->'expense' codes,r.body->'offset' accrual,(r.body->>'cost')::bigint net,
   r.journal_id,j.status,j.document->>'day' as day,'receipt'::text as source
 from agronova_private.repair_requests q join agronova_private.finance_items r
   on r.company_id=q.company_id and r.kind='receipt' and r.body#>>'{repair,requestId}'=q.id::text
 join agronova_private.finance_journals j on j.company_id=r.company_id and j.id=r.journal_id
 union all
 select i.company_id,l.request_id,'I'||i.id||'/'||l.line_no,l.receipt_id,i.id,i.body->>'number',r.body->>'po',
   i.supplier_id,i.body->'lines'->(l.line_no-1)->'codes',null,l.net,i.journal_id,coalesce(j.status,i.state),
   i.body->>'day',case when l.receipt_id is null then 'invoice' else 'settlement' end
 from agronova_private.repair_lines l join agronova_private.ap_invoices i on i.id=l.invoice_id
 left join agronova_private.finance_journals j on j.id=i.journal_id and j.company_id=i.company_id
 left join agronova_private.finance_items r on r.id=l.receipt_id;
revoke all on agronova_private.repair_movements from public,anon,authenticated;

create function public.finance_repairs(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 c uuid:=p_company; actor uuid:=auth.uid(); role_ text; x jsonb:=p_data; cfg jsonb;
 rep agronova_private.repairs%rowtype; r agronova_private.finance_items%rowtype;
 q agronova_private.repair_requests%rowtype; m agronova_private.repair_movements%rowtype;
 res jsonb; b jsonb; attachment_ bytea; sub uuid; u text; tag jsonb; jr jsonb; net_ bigint; total numeric;
begin
 select role into role_ from public.employees where company_id=c and user_id=actor and active;
 if actor is null or role_ is null or role_ not in ('admin','manager') then raise exception 'access_denied'; end if;
 perform pg_advisory_xact_lock(hashtextextended(c::text,119));
 select config into cfg from agronova_private.finance_setup where company_id=c;
 if cfg is null then raise exception 'missing_setup'; end if;

 if p_action='repair_load' then
   return jsonb_build_object(
    'repairs',coalesce((select jsonb_agg(to_jsonb(t)-'company_id'-'updated_by'-'created_by' order by id desc)
      from agronova_private.repairs t where company_id=c),'[]'),
    'requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id desc) from (
      select a.id,a.repair_id,a.ref,a.route,a.cost_type,a.description,a.rental_start,a.rental_end,a.approved_by,
       a.pr_id,pr.code pr,po.code po,coalesce(a.supplier_id,(po.body->>'repairSupplier')::uuid) supplier_id,
       a.invoice_number,a.invoice_date,a.amount::text,a.filename,
       agronova_private.repair_ap_allowed(c,f.unit) can_bill,
       (select l.invoice_id from agronova_private.repair_lines l where l.request_id=a.id and l.receipt_id is null limit 1) linked
       from agronova_private.repair_requests a join agronova_private.repairs f on f.id=a.repair_id
       left join agronova_private.finance_items pr on pr.id=a.pr_id
       left join agronova_private.finance_items po on po.parent_id=pr.id and po.kind='order'
       where a.company_id=c and (x->>'inbox' is distinct from 'true' or agronova_private.repair_ap_allowed(c,f.unit))
     ) t),'[]'),
    'movements',coalesce((select jsonb_agg(to_jsonb(z)) from (
      select m1.request_id,m1.origin,m1.receipt_id,m1.invoice_id,m1.ref,m1.po,m1.supplier_id,
        m1.accrual,m1.net::text,m1.journal_id,m1.status,m1.day,m1.source,
        (m1.net-coalesce((select sum(l.net) from agronova_private.repair_lines l where l.receipt_id=m1.receipt_id),0))::text remaining
      from agronova_private.repair_movements m1 where m1.company_id=c
      union all
      select m1.request_id,m1.origin,null,null,j.document->>'ref',null,m1.supplier_id,
        null,(-((j.document->'lines'->(k.line_no-1)->>'cr')::bigint))::text,j.id,j.status,j.document->>'day','credit',null
      from agronova_private.repair_credits k join agronova_private.repair_movements m1 on m1.company_id=k.company_id and k.origin=m1.origin
      join agronova_private.finance_journals j on j.id=k.journal_id where k.company_id=c
    ) z),'[]'),
    'team',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'name',e.name,'role',e.role,
       'units',coalesce((select jsonb_agg(t.unit) from agronova_private.repair_team t where t.employee_id=e.id and t.company_id=c),'[]')))
       from public.employees e where e.company_id=c and e.active and e.role in ('admin','manager')),'[]'),
    'peers',coalesce((select jsonb_agg((to_jsonb(v)-'approved_by'-'company_id')||jsonb_build_object('vehicle',f.body->>'number'))
      from agronova_private.vehicle_peers v join agronova_private.finance_items f on f.company_id=v.company_id and f.id=v.asset_id
      where v.company_id=c),'[]'),
    'readings',coalesce((select jsonb_agg(to_jsonb(v)-'verified_by'-'company_id') from agronova_private.vehicle_readings v where company_id=c),'[]'));
 elsif p_action='repair_attachment' then
   select * into q from agronova_private.repair_requests where company_id=c and id=(x->>'id')::bigint and route='direct';
   select unit into u from agronova_private.repairs where company_id=c and id=q.repair_id;
   if q.id is null or (q.created_by<>actor and not agronova_private.repair_ap_allowed(c,u)) then raise exception 'repair_access'; end if;
   return jsonb_build_object('file',replace(encode(q.attachment,'base64'),chr(10),''));
 end if;

 if p_action='repair_team' then
   u:=x->>'unit'; sub:=(x->>'employee')::uuid;
   if role_<>'admin' or (cfg->'units' ? u) is not true or not exists(
     select from public.employees where id=sub and company_id=c and active and role='manager')
     then raise exception 'repair_access'; end if;
   if (x->>'enabled')::bool then insert into agronova_private.repair_team values(c,u,sub) on conflict do nothing;
   else delete from agronova_private.repair_team where company_id=c and unit=u and employee_id=sub; end if;
   return '{}';
 end if;
 if p_action in ('repair_create','repair_reading','repair_peer') then
   select f.* into r from agronova_private.finance_items f
     join agronova_private.finance_journals j on j.company_id=f.company_id and j.id=f.journal_id and j.status='final'
     where f.company_id=c and f.kind='asset'
     and f.id=(x->>'asset')::bigint and (f.state='posted' or (p_action<>'repair_create' and f.state='retired'));
   if not found then raise exception 'repair_asset'; end if;
   if p_action='repair_create' then
     insert into agronova_private.repairs(company_id,asset_id,unit,vehicle,reported,odometer,maintenance,
        fault,description,employee,stopped,ready,status,created_by,updated_by)
     values(c,r.id,r.body->>'unit',r.body->>'number',(x->>'reported')::date,(x->>'odometer')::bigint,
        x->>'maintenance',x->>'fault',btrim(x->>'description'),btrim(x->>'employee'),
        nullif(x->>'stopped','')::date,nullif(x->>'ready','')::date,x->>'status',actor,actor)
     returning * into rep;
     return jsonb_build_object('id',rep.id);
   end if;
   if role_<>'admin' then raise exception 'repair_access'; end if;
   if p_action='repair_peer' then
     if (length(btrim(x->>'model')) between 1 and 100 and length(btrim(x->>'usage')) between 1 and 100
        and (x->>'year')::int between 1900 and 2200) is not true then raise exception 'repair_invalid'; end if;
     insert into agronova_private.vehicle_peers values(c,r.id,btrim(x->>'model'),(x->>'year')::int,
        btrim(x->>'usage'),nullif(x->>'threshold','')::numeric,actor)
     on conflict(company_id,asset_id) do update set model=excluded.model,model_year=excluded.model_year,
       usage=excluded.usage,threshold=excluded.threshold,approved_by=actor;
   else
     if exists(select from agronova_private.vehicle_readings v where company_id=c and asset_id=r.id and
         ((v.day<(x->>'day')::date and v.km>(x->>'km')::bigint) or (v.day>(x->>'day')::date and v.km<(x->>'km')::bigint)))
       then raise exception 'repair_distance'; end if;
     insert into agronova_private.vehicle_readings values(c,r.id,(x->>'day')::date,(x->>'km')::bigint,btrim(x->>'evidence'),actor);
   end if;
   return '{}';
 end if;
 select * into rep from agronova_private.repairs where company_id=c and id=(x->>'repairId')::bigint;
 if not found then raise exception 'repair_link'; end if;
 if p_action='repair_status' then
   if rep.version is distinct from (x->>'version')::int then raise exception 'stale'; end if;
   if rep.status='closed' or array_position(array['open','progress','ready','closed'],x->>'status')
      <array_position(array['open','progress','ready','closed'],rep.status) then raise exception 'repair_status'; end if;
   update agronova_private.repairs set status=x->>'status',stopped=nullif(x->>'stopped','')::date,
     ready=nullif(x->>'ready','')::date,updated_by=actor,updated_at=now(),version=version+1 where id=rep.id;
   return '{}';
 elsif p_action='repair_credit' then
   if role_<>'admin' then raise exception 'repair_access'; end if;
   select mv.* into m from agronova_private.repair_movements mv join agronova_private.repair_requests rq on rq.id=mv.request_id
      where mv.company_id=c and rq.repair_id=rep.id and mv.origin=x->>'origin' and mv.status='final' and mv.source<>'settlement';
   select document into jr from agronova_private.finance_journals where company_id=c and id=(x->>'journal')::bigint and status='final';
   b:=jr->'lines'->((x->>'line')::int-1);
   if (m.origin is not null and jr->>'unit'=rep.unit and jr->>'day'>=m.day and (x->>'line')::int>0
       and ((jr->>'source'='AP' and jr->>'kind'='credit' and exists(select from agronova_private.ap_suppliers s
         where s.id=m.supplier_id and lower(btrim(jr->>'party'))=lower(btrim(s.profile->>'name'))))
        or (jr->>'source'='GL' and jr->>'kind'='manual' and not jr ? 'operation_id'))
       and b->'codes'=m.codes and (b->>'cr')::bigint>0 and (b->>'dr')::bigint=0) is not true then raise exception 'repair_credit'; end if;
   select coalesce(sum((j.document->'lines'->(k.line_no-1)->>'cr')::bigint),0) into total
      from agronova_private.repair_credits k join agronova_private.finance_journals j on j.id=k.journal_id
      where k.company_id=c and k.origin=m.origin;
   if total+(b->>'cr')::bigint>m.net then raise exception 'repair_credit'; end if;
   insert into agronova_private.repair_credits values(c,m.origin,(x->>'journal')::bigint,(x->>'line')::int,actor);
   return '{}';
 end if;

 if p_action='repair_pr' then
   b:=x->'body';
   if b->>'type' is distinct from 'service' or b->>'unit' is distinct from rep.unit then raise exception 'repair_service'; end if;
   res:=public.procurement_requisition(c,jsonb_build_object('body',b));
 elsif p_action='repair_send' then
   sub:=(x->>'supplier')::uuid;
   if not exists(select from agronova_private.ap_suppliers where company_id=c and id=sub and profile->>'active'='true')
     then raise exception 'repair_supplier'; end if;
   if length(x->>'file')>4194304 or length(x->>'filename')>180 then raise exception 'repair_attachment'; end if;
   attachment_:=decode(x->>'file','base64');
   if ((x->>'filename') ~* '^[^/\\]+[.](pdf|png|jpe?g)$' and length(attachment_) between 4 and 3145728 and
       ((x->>'filename' ~* '[.]pdf$' and substring(attachment_ from 1 for 4)=decode('25504446','hex'))
        or (x->>'filename' ~* '[.]png$' and substring(attachment_ from 1 for 8)=decode('89504e470d0a1a0a','hex'))
        or (x->>'filename' ~* '[.]jpe?g$' and substring(attachment_ from 1 for 3)=decode('ffd8ff','hex')))) is not true
     then raise exception 'repair_attachment'; end if;
   if length(btrim(x->>'number'))>60 then raise exception 'repair_invalid'; end if;
   net_:=nullif(x->>'amount','')::bigint;
 else raise exception 'unknown_action'; end if;
 insert into agronova_private.repair_requests(company_id,repair_id,ref,route,description,cost_type,
    rental_start,rental_end,approved_by,pr_id,supplier_id,invoice_number,invoice_date,amount,filename,attachment,created_by)
 values(c,rep.id,btrim(x->>'ref'),case when res is null then 'direct' else 'procurement' end,
   coalesce(b->>'description',btrim(x->>'description')),x->>'costType',
   case when x->>'costType'='rental' then (x->>'rentalStart')::date end,
   case when x->>'costType'='rental' then (x->>'rentalEnd')::date end,
   case when x->>'costType'='rental' then btrim(x->>'approvedBy') end,
   (res->>'id')::bigint,sub,nullif(btrim(x->>'number'),''),nullif(x->>'date','')::date,net_,x->>'filename',attachment_,actor)
 returning * into q;
 if res is not null then
    tag:=jsonb_strip_nulls(jsonb_build_object('repairId',rep.id,'assetId',rep.asset_id,'vehicle',rep.vehicle,
      'requestId',q.id,'costType',q.cost_type,'rentalStart',q.rental_start,'rentalEnd',q.rental_end,'approvedBy',q.approved_by));
    update agronova_private.finance_items set body=jsonb_set(body,'{repair}',tag)
      where company_id=c and id=q.pr_id and kind='pr';
    return res;
 end if;
 return jsonb_build_object('id',q.id);
exception when unique_violation then raise exception 'repair_duplicate';
 when check_violation or not_null_violation or invalid_datetime_format or datetime_field_overflow
  or invalid_text_representation or numeric_value_out_of_range then raise exception 'repair_invalid';
end $$;
revoke all on function agronova_private.repair_order(),agronova_private.repair_validate_invoice(),
 agronova_private.repair_ap_allowed(uuid,text),public.finance_repairs(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_repairs(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
