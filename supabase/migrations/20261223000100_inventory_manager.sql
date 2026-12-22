begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;

-- This is a warehouse mandate only. A catalog login still has no workspace
-- membership, company role or permission to call the accounting APIs.
alter table agronova_private.catalog_access add column inventory_manager boolean not null default false;
alter table agronova_private.catalog_submissions add column direct boolean not null default false;
create index catalog_company_register on agronova_private.catalog_submissions(company_id,kind,id desc);

-- Keep a durable, company-bound actor for movement history even after revocation.
create table agronova_private.inv_actors (
  company_id uuid not null, id uuid not null, employee uuid, manager_name text,
  primary key(company_id,id),
  foreign key(company_id,employee) references public.employees(company_id,id) on delete cascade,
  check ((employee is not null and id=employee and manager_name is null)
      or (employee is null and manager_name is not null))
);
alter table agronova_private.inv_actors enable row level security;
revoke all on agronova_private.inv_actors from public,anon,authenticated,service_role;

create function agronova_private.inv_identity() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='employees' then
   insert into agronova_private.inv_actors(company_id,id,employee) values(new.company_id,new.id,new.id);
 elsif new.inventory_manager then
   insert into agronova_private.inv_actors(company_id,id,manager_name)
    values(new.company_id,new.user_id,new.display_name)
    on conflict (company_id,id) do update set manager_name=excluded.manager_name;
   -- Upgrade existing pending records in place. No stock or ledger entries.
   perform pg_advisory_xact_lock(hashtextextended(new.company_id::text,119));
   update agronova_private.inv_catalog i set state='active',catalog_version=catalog_version+1
    from agronova_private.catalog_submissions q
    where q.company_id=new.company_id and i.company_id=q.company_id and i.id=q.item
      and q.actor=new.user_id and not q.direct and i.state='pending';
   update agronova_private.catalog_submissions set direct=true,version=version+1
    where company_id=new.company_id and actor=new.user_id and not direct
      and asset is null and reviewed_at is null
      and (kind='asset' or exists(select from agronova_private.inv_catalog i
        where i.id=item and i.company_id=new.company_id and i.state='active'));
 end if;
 return new;
end $$;
revoke all on function agronova_private.inv_identity() from public,anon,authenticated,service_role;
create trigger inv_employee after insert on public.employees for each row execute function agronova_private.inv_identity();
create trigger inv_manager after insert or update of inventory_manager, display_name, company_id, user_id
 on agronova_private.catalog_access for each row execute function agronova_private.inv_identity();
insert into agronova_private.inv_actors(company_id,id,employee) select company_id,id,id from public.employees;
alter table agronova_private.inv_docs drop constraint inv_docs_company_id_actor_fkey,
 add foreign key(company_id,actor) references agronova_private.inv_actors(company_id,id);
alter table agronova_private.inv_steps drop constraint inv_steps_company_id_actor_fkey,
 add foreign key(company_id,actor) references agronova_private.inv_actors(company_id,id);

-- Guard each edit against unexpected database drift, including earlier patches.
create function pg_temp.inv_patch(src text,needle text,replacement text) returns text
language plpgsql as $$
begin
 -- Dashboard imports can use CRLF while repository migrations use LF.
 -- Continue requiring exactly one match for the complete SQL fragment.
 src:=replace(src,chr(13)||chr(10),chr(10));
 needle:=replace(needle,chr(13)||chr(10),chr(10));
 replacement:=replace(replacement,chr(13)||chr(10),chr(10));
 if strpos(src,needle)=0 or strpos(substr(src,strpos(src,needle)+length(needle)),needle)>0 then
  raise exception 'Inventory migration mismatch at %',left(needle,90);
 end if;
 return replace(src,needle,replacement);
end $$;
-- Only the inventory routines can invoke this private journal writer.
-- Reuse the exact validation, accounting-period and posting code at migration time.
-- The public finance API and its membership check remain unchanged.
do $upgrade$
declare f text:=pg_get_functiondef('public.finance_workspace(uuid,text,jsonb)'::regprocedure);
begin
 f:=pg_temp.inv_patch(f,$old$FUNCTION public.finance_workspace($old$,$new$FUNCTION agronova_private.inv_journal($new$);
 f:=pg_temp.inv_patch(f,$old$if actor is null or access_role is null$old$,$new$if p_action not in ('save','post') or not exists(
      select from agronova_private.inv_docs stock
      where stock.company_id=p_company and
       ((p_action='save' and stock.id::text=current_setting('agronova.inv_doc',true)
           and stock.id::text=p_data#>>'{document,inventory_id}' and stock.state='review' and stock.journal_id is null)
        or (p_action='post' and stock.journal_id=(p_data->>'id')::bigint and stock.state='posted'))
    ) then raise exception 'access_denied'; end if;
  if access_role is null and exists(select from agronova_private.catalog_access ca
      where ca.user_id=actor and ca.company_id=p_company and ca.inventory_manager) then
    access_role:='admin'; -- Limited to this server-constructed inventory journal.
  end if;
  if actor is null or access_role is null$new$);
 execute f;
end $upgrade$;

revoke all on function agronova_private.inv_journal(uuid,text,jsonb) from public,anon,authenticated,service_role;

do $upgrade$
declare f text:=pg_get_functiondef('agronova_private.inv_apply(agronova_private.inv_docs,public.employees,boolean)'::regprocedure);
begin
 f:=pg_temp.inv_patch(f,$old$and d.actor=who.id then raise exception 'inv_independent'$old$,$new$and d.actor=who.id and who.role<>'inventory_manager' then raise exception 'inv_independent'$new$);
 f:=pg_temp.inv_patch(f,$old$valued:=i.kind in ('stock','consumable');$old$,$new$valued:=i.kind in ('stock','consumable');
 if valued and i.account is null then raise exception 'inv_accounts_required'; end if;$new$);
 f:=pg_temp.inv_patch(f,$old$public.finance_workspace(c,'save'$old$,$new$agronova_private.inv_journal(c,'save'$new$);
 execute f;
end $upgrade$;

do $upgrade$
declare f text:=pg_get_functiondef('agronova_private.inv_snapshot(public.employees)'::regprocedure);
begin
 f:=pg_temp.inv_patch(f,$old$admin_ boolean:=who.role='admin'$old$,$new$admin_ boolean:=who.role in ('admin','inventory_manager')$new$);
 f:=pg_temp.inv_patch(f,$old$'actorName',e.name$old$,$new$'actorName',coalesce(e.name,ia.manager_name)$new$);
 f:=pg_temp.inv_patch(f,$old$join public.employees e on e.id=d.actor$old$,$new$join agronova_private.inv_actors ia on ia.company_id=d.company_id and ia.id=d.actor
    left join public.employees e on e.id=ia.employee$new$);
 f:=pg_temp.inv_patch(f,$old$return r;$old$,$new$if who.role='inventory_manager' then
   r:=r||jsonb_build_object('stockSetup',(select jsonb_object_agg(key,value) from jsonb_each(cfg)
     where key in ('units','values','ledger','hierarchy','widths')));
 end if;
 return r;$new$);
 execute f;
end $upgrade$;

do $upgrade$
declare f text:=pg_get_functiondef('public.inventory_workspace(uuid,text,jsonb)'::regprocedure);
begin
 -- Earlier installations resolved these names via the private search path.
 -- Qualify only these SQL expressions, preserving action names and all guards.
 f:=replace(f,'insert into inv_access values(', 'insert into agronova_private.inv_access values(');
 f:=replace(f,'select from inv_access a1 ', 'select from agronova_private.inv_access a1 ');
 f:=replace(f,'perform inv_apply(d,who,', 'perform agronova_private.inv_apply(d,who,');
 f:=pg_temp.inv_patch(f,$old$if not found then raise exception 'access_denied'; end if;
 admin_:=who.role='admin';$old$,$new$if not found then
   select ca.user_id,ca.company_id,ca.display_name,'inventory_manager'
     into who.id,who.company_id,who.name,who.role from agronova_private.catalog_access ca
     where ca.user_id=auth.uid() and ca.company_id=c and ca.inventory_manager for share;
   if not found or a in ('inv_order','inv_match','inv_repair_costs') then raise exception 'access_denied'; end if;
 end if;
 admin_:=who.role in ('admin','inventory_manager');$new$);
 f:=pg_temp.inv_patch(f,$old$insert into agronova_private.inv_access values(c,s.id,who.id,'supervisor');$old$,$new$if who.role<>'inventory_manager' then
   insert into agronova_private.inv_access values(c,s.id,who.id,'supervisor');
  end if;$new$);
 f:=pg_temp.inv_patch(f,$old$or not exists(select from agronova_private.inv_access a1$old$,$new$or who.role<>'inventory_manager' and not exists(select from agronova_private.inv_access a1$new$);
 f:=pg_temp.inv_patch(f,$old$if s.state='active' and not exists(select from agronova_private.inv_access a1$old$,$new$if s.state='active' and who.role<>'inventory_manager' and not exists(select from agronova_private.inv_access a1$new$);
 f:=pg_temp.inv_patch(f,$old$elsif a='inv_item' then$old$,$new$elsif a='inv_item' and who.role='inventory_manager' then
  -- Both item-entry surfaces share validation, barcodes and the editable register.
  res:=public.catalog_entry('item',jsonb_build_object('key',token_,'store',s.id,'code',code_,'name',x->>'name',
   'arabic',coalesce(x->>'arabic',''),'barcode',coalesce(bar,''),'category',x->>'category','kind',k,
   'uom',x->>'uom','pack',coalesce(x->>'pack','1'),'tracking',x->>'tracking','expires',coalesce(x->>'expires','false')));
 elsif a='inv_item' then$new$);
 f:=pg_temp.inv_patch(f,$old$if i.state<>'pending' or i.catalog_version$old$,$new$if (i.state<>'pending' and not (a='inv_activate' and i.state='active'
      and i.kind in ('stock','consumable') and i.account is null))
     or i.catalog_version$new$);
 f:=pg_temp.inv_patch(f,$old$public.finance_workspace(c,'post'$old$,$new$agronova_private.inv_journal(c,'post'$new$);
 f:=pg_temp.inv_patch(f,$old$if k='delivery' and src.shipper=who.id$old$,$new$if k='delivery' and src.shipper=who.id and who.role<>'inventory_manager'$new$);
 f:=pg_temp.inv_patch(f,$old$if k in ('move','hold','delivery','loan') or$old$,$new$if (who.role='inventory_manager' and k<>'count') or k in ('move','hold','delivery','loan') or$new$);
 f:=pg_temp.inv_patch(f,$old$where id=d.id;
 elsif a='inv_cancel'$old$,$new$where id=d.id returning * into d;
  if who.role='inventory_manager' then perform agronova_private.inv_apply(d,who,true); end if;
 elsif a='inv_cancel'$new$);
 f:=pg_temp.inv_patch(f,$old$perform agronova_private.inv_apply(d,who,coalesce((x->>'final')::boolean,false));
  end if;$old$,$new$perform agronova_private.inv_apply(d,who,who.role='inventory_manager' or coalesce((x->>'final')::boolean,false));
  end if;$new$);
 execute f;
end $upgrade$;

create or replace function public.catalog_entry(p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 a agronova_private.catalog_access; s agronova_private.inv_stores;
 prior agronova_private.catalog_submissions; x jsonb:=p_data; op_token uuid; receipt jsonb;
 item_id bigint; sku text; bar text; num text; serial_ text; sid bigint; v int;
 term text; filter_ text; k text; n int; result jsonb;
begin
 select * into a from agronova_private.catalog_access where user_id=auth.uid() for share;
 if not found then
   if p_action='context' then return null; end if;
   raise exception 'access_denied' using errcode='42501';
 end if;
 if a.inventory_manager and left(p_action,4)='inv_' then
   return public.inventory_workspace(a.company_id,p_action,x);
 end if;
 if p_action is null or p_action not in ('context','item','asset','register') then
   raise exception 'access_denied' using errcode='42501';
 end if;
 if p_action in ('item','asset') then perform pg_advisory_xact_lock(hashtextextended(a.company_id::text,119)); end if;
 if a.inventory_manager and p_action in ('item','asset') then
   if x?'id' then
     select store into a.store from agronova_private.catalog_submissions
       where id=(x->>'id')::bigint and company_id=a.company_id and kind=p_action;
     if not found then raise exception 'stale'; end if;
   elsif x?'store' then
     a.store:=(x->>'store')::bigint;
   end if;
   x:=x-'store';
 end if;
 select * into strict s from agronova_private.inv_stores where company_id=a.company_id and id=a.store for share;
 if p_action='context' then
   return jsonb_build_object('name',a.display_name,'warehouse',s.name,'active',s.state='active','registers',true)
     ||case when a.inventory_manager then jsonb_build_object('manager',true) else '{}'::jsonb end;
 end if;
 if s.state<>'active' and not (a.inventory_manager and p_action='register') then raise exception 'store_inactive' using errcode='42501'; end if;
 if jsonb_typeof(x) is distinct from 'object' or length(x::text)>6000 then
   raise exception 'invalid_fields' using errcode='22023'; end if;
 if p_action='register' then
   k:=x->>'kind'; filter_:=coalesce(x->>'status',''); term:=lower(btrim(coalesce(x->>'search','')));
   if k is null or k not in ('item','asset') or (x-array['kind','search','status','before','limit'])<>'{}' or
      filter_ not in ('','pending','active','rejected','disabled') or length(term)>160 then
      raise exception 'invalid_fields' using errcode='22023'; end if;
   n:=greatest(1,least(200,coalesce((x->>'limit')::int,25)));
   with page as (
     select q.id,q.version,q.payload,q.submitted_at,q.updated_at,state.status,
       (q.asset is null and state.status<>'disabled'
         and (a.inventory_manager or (not q.direct and state.status in ('pending','rejected')))) editable
     from agronova_private.catalog_submissions q
     left join agronova_private.inv_catalog i on i.company_id=q.company_id and i.id=q.item
     cross join lateral (select case when q.kind='item' then i.state when q.asset is not null or q.direct then 'active'
       when q.reviewed_at is not null then 'rejected' else 'pending' end status) state
     where q.company_id=a.company_id and (a.inventory_manager or (q.store=s.id and q.actor=a.user_id)) and q.kind=k
       and (x->>'before' is null or q.id<(x->>'before')::bigint)
       and (filter_='' or state.status=filter_)
       and (term='' or exists(select from jsonb_each_text(q.payload) field where strpos(lower(field.value),term)>0))
     order by q.id desc limit n+1
   )
   select jsonb_build_object('more',(select count(*)>n from page),
     'rows',coalesce((select jsonb_agg(t order by t.id desc) from (select * from page order by id desc limit n)t),'[]'::jsonb))
     into result;
   return result;
 end if;
 op_token:=(x->>'key')::uuid;
 if op_token is null then raise exception 'invalid_fields' using errcode='22023'; end if;
 select r.request into receipt from agronova_private.catalog_versions r
   join agronova_private.catalog_submissions q on q.id=r.submission
   where r.actor=a.user_id and r.token=op_token and q.company_id=a.company_id and q.store=s.id and q.kind=p_action;
 if found then
   if receipt<>p_data then raise exception 'stale'; end if;
   return jsonb_build_object('saved',true);
 end if;
 sid:=(x->>'id')::bigint; v:=(x->>'version')::int;
 if x?'id' or x?'version' then
   select * into prior from agronova_private.catalog_submissions q
   where q.id=sid and (a.inventory_manager or (q.actor=a.user_id and not q.direct)) and q.company_id=a.company_id and q.store=s.id and q.kind=p_action
     and q.version=v and q.asset is null for update;
   if not found then raise exception 'stale'; end if;
 end if;
 x:=x-array['key','id','version'];
 if exists(select from jsonb_each(x) f where jsonb_typeof(f.value)<>'string' or length(f.value#>>'{}')>160) then
   raise exception 'invalid_fields' using errcode='22023';
 end if;
 if p_action='item' then
   if (x-array['code','name','arabic','barcode','category','kind','uom','pack','tracking','expires','color','specification'])<>'{}'
     or coalesce(x->>'expires','false') not in ('true','false')
     then raise exception 'invalid_fields' using errcode='22023'; end if;
   sku:=upper(btrim(x->>'code')); bar:=nullif(upper(btrim(x->>'barcode')),'');
   if sku=bar or exists(select from agronova_private.inv_catalog i where i.company_id=a.company_id
       and i.id is distinct from prior.item and (i.code=bar or i.barcode=sku))
     or exists(select from agronova_private.catalog_submissions q where q.company_id=a.company_id and q.kind='asset'
       and upper(btrim(q.payload->>'serial')) in (bar,sku)) then raise exception 'duplicate' using errcode='23505'; end if;
   if sid is null then
     insert into agronova_private.inv_catalog(company_id,entity,code,name,arabic,barcode,category,kind,uom,pack,tracking,expires,color,specification,state)
       values(a.company_id,s.entity,sku,btrim(x->>'name'),nullif(btrim(x->>'arabic'),''),bar,btrim(x->>'category'),
       x->>'kind',btrim(x->>'uom'),coalesce((x->>'pack')::integer,1),x->>'tracking',coalesce((x->>'expires')::boolean,false),
       btrim(x->>'color'),btrim(x->>'specification'),case when a.inventory_manager then 'active' else 'pending' end) returning id into item_id;
     insert into agronova_private.inv_stocking(company_id,store,item) values(a.company_id,s.id,item_id);
   else
     -- Stock history cannot be reinterpreted by changing tracking or units.
     if exists(select from agronova_private.inv_catalog i where i.id=prior.item and
       (i.account is not null or exists(select from agronova_private.inv_docs d where d.item=i.id))
       and (i.kind,i.uom,i.pack,i.tracking,i.expires) is distinct from
         (x->>'kind',btrim(x->>'uom'),coalesce((x->>'pack')::int,1),x->>'tracking',coalesce((x->>'expires')::boolean,false)))
       then raise exception 'stock_definition_locked'; end if;
     update agronova_private.inv_catalog set code=sku,name=btrim(x->>'name'),arabic=nullif(btrim(x->>'arabic'),''),
       barcode=bar,category=btrim(x->>'category'),kind=x->>'kind',uom=btrim(x->>'uom'),pack=coalesce((x->>'pack')::integer,1),
       tracking=x->>'tracking',expires=coalesce((x->>'expires')::boolean,false),color=btrim(x->>'color'),
       specification=btrim(x->>'specification'),state=case when a.inventory_manager then 'active' else 'pending' end,catalog_version=catalog_version+1
       where company_id=a.company_id and id=prior.item and (state in ('pending','rejected') or (a.inventory_manager and state='active')) returning id into item_id;
     if not found then raise exception 'stale'; end if;
   end if;
 else
   num:=x->>'number'; serial_:=nullif(upper(btrim(x->>'serial')),'');
   if (x-array['number','description','category','location','serial','tag','manufacturer','model','employee','comments','units','serialOrigin'])<>'{}'
      or (length(num) between 1 and 50 and num=btrim(num) and length(btrim(x->>'description')) between 1 and 140
        and length(btrim(x->>'location')) between 1 and 120 and x->>'units' ~ '^[1-9][0-9]{0,5}$') is not true
      or (serial_ is not null and x->>'units'<>'1')
      or coalesce(x->>'serialOrigin','manual') not in ('manual','internal')
      then raise exception 'invalid_fields' using errcode='22023'; end if;
   if exists(select from agronova_private.finance_items f where f.company_id=a.company_id and f.kind='asset'
       and lower(f.body->>'number')=lower(num)) then raise exception 'duplicate' using errcode='23505'; end if;
   if serial_ is not null and (
     exists(select from agronova_private.catalog_submissions q where q.company_id=a.company_id and q.kind='asset'
       and q.id is distinct from sid and upper(btrim(q.payload->>'serial'))=serial_) or
     exists(select from agronova_private.finance_items f where f.company_id=a.company_id and f.kind='asset'
       and upper(btrim(f.body->>'serial'))=serial_) or
     exists(select from agronova_private.inv_catalog i where i.company_id=a.company_id and serial_ in (i.code,i.barcode))
   ) then raise exception 'duplicate_serial' using errcode='23505'; end if;
 end if;
 if sid is null then
   insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,item,direct)
    values(a.company_id,s.id,a.user_id,op_token,p_action,x,item_id,a.inventory_manager) returning id into sid;
 else
   update agronova_private.catalog_submissions set payload=x,direct=a.inventory_manager,version=version+1,updated_at=now(),reviewed_at=null,reviewed_by=null
     where id=sid;
 end if;
 insert into agronova_private.catalog_versions(actor,token,submission,request) values(a.user_id,op_token,sid,p_data);
 return jsonb_build_object('saved',true)||case when a.inventory_manager and p_action='item'
   then jsonb_build_object('item',item_id) else '{}'::jsonb end;
end $$;

do $upgrade$
declare f text:=pg_get_functiondef('public.asset_inbox(uuid,text,jsonb)'::regprocedure);
begin
 f:=pg_temp.inv_patch(f,$old$and q.reviewed_at is null$old$,$new$and not q.direct and q.reviewed_at is null$new$);
 f:=pg_temp.inv_patch(f,$old$and reviewed_at is null and version$old$,$new$and not direct and reviewed_at is null and version$new$);
 execute f;
end $upgrade$;

commit;
