-- The catalog never posts stock, cost journals or depreciation. Keep prices and
-- file contents outside the flat, searchable operational payload.
begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;
alter table agronova_private.catalog_submissions
  add column purchases jsonb not null default '[]';
create table agronova_private.catalog_choices(
  company_id uuid not null, kind text not null, field text not null,
  scope text not null, label text not null, normalized text not null,
  primary key(company_id,kind,field,scope,normalized)
);
create table agronova_private.catalog_documents(
  id bigint generated always as identity primary key,
  submission bigint not null references agronova_private.catalog_submissions(id),
  category text not null check(category in ('photo','invoice','ownership','warranty')),
  extension text not null check(extension in ('pdf','png','jpg')),
  contents bytea not null check(octet_length(contents) between 8 and 2097152),
  actor uuid not null, saved_at timestamptz not null default now(),
  unique(submission,category)
);
alter table agronova_private.catalog_choices enable row level security;
alter table agronova_private.catalog_documents enable row level security;
revoke all on agronova_private.catalog_choices,agronova_private.catalog_documents from public,anon,authenticated,service_role;
revoke all on sequence agronova_private.catalog_documents_id_seq from public,anon,authenticated,service_role;

create function agronova_private.catalog_norm(t text) returns text language sql immutable strict set search_path='' as $$
 select lower(translate(regexp_replace(btrim(t),'\s+',' ','g'),'أإآى٠١٢٣٤٥٦٧٨٩ـ','اااي0123456789'))
$$;
create function agronova_private.catalog_mm(p jsonb,f text) returns numeric language sql immutable set search_path='' as $$
 select nullif(p->>f,'')::numeric * case p->>'measure' when 'm' then 1000 when 'mm' then 1 else 10 end
$$;
create function agronova_private.catalog_match(p jsonb, lines jsonb, f jsonb, missing boolean)
returns boolean language plpgsql stable set search_path='' as $$
declare field text; term text;
begin
 for field,term in select * from jsonb_each_text(f) loop
   if term='' or field in ('measure','supplier','from','to','lot','expiry','invoice') then continue; end if;
   if field='missing' then
     if not missing then return false; end if;
   elsif field='warrantyDue' then
     if coalesce(nullif(p->>'warrantyEnd','')::date,current_date+31)>current_date+30 then return false; end if;
   elsif field in ('length','width','height','diameter') then
     if agronova_private.catalog_mm(p,field) is distinct from agronova_private.catalog_mm(f,field) then return false; end if;
   elsif agronova_private.catalog_norm(p->>field) is distinct from agronova_private.catalog_norm(term) then return false;
   end if;
 end loop;
 if f ?| array['supplier','from','to','lot','expiry','invoice'] then
   return exists(select from jsonb_array_elements(lines) l
     where (not f?'supplier' or agronova_private.catalog_norm(l->>'supplier')=agronova_private.catalog_norm(f->>'supplier'))
       and (not f?'invoice' or lower(l->>'invoice')=lower(f->>'invoice'))
       and (not f?'lot' or lower(l->>'lot')=lower(f->>'lot'))
       and (not f?'from' or nullif(l->>'purchaseDate','')::date>=(f->>'from')::date)
       and (not f?'to' or nullif(l->>'purchaseDate','')::date<=(f->>'to')::date)
       and (not f?'expiry' or nullif(l->>'expiryDate','')::date<=current_date+30));
 end if;
 return true;
end $$;
revoke all on function agronova_private.catalog_norm(text), agronova_private.catalog_mm(jsonb,text),agronova_private.catalog_match(jsonb,jsonb,jsonb,boolean)
from public,anon,authenticated,service_role;

-- Keep these validation rules server-side for imports and older clients too.
create function agronova_private.catalog_validate(p jsonb,lines jsonb,asset boolean)
returns void language plpgsql set search_path='' as $$
declare l jsonb; f text; v text;
begin
 if jsonb_typeof(lines) is distinct from 'array' or jsonb_array_length(lines)>(case when asset then 1 else 100 end)
   or coalesce(p->>'measure','cm') not in ('cm','mm','m') then raise exception 'invalid_fields' using errcode='22023'; end if;
 for f,v in select * from jsonb_each_text(p) loop
   if coalesce(v,'')='' then continue; end if;
   if (f in ('length','height','diameter','width') and (v!~'^[0-9]{1,8}(\.[0-9]{1,4})?$' or v::numeric<=0))
     or (f='warrantyMonths' and v!~'^[1-9][0-9]{0,3}$')
     or (f like 'extra:%' and (f!~'^extra:[^|]{1,48}\|(text|number|date)\|[^|]{0,14}$'
          or (split_part(f,'|',2)='number' and v!~'^-?[0-9]{1,12}(\.[0-9]{1,6})?$')))
     then raise exception 'invalid_fields' using errcode='22023'; end if;
   if (f in ('serviceDate','warrantyEnd','made','expiresOn') or (f like 'extra:%' and split_part(f,'|',2)='date'))
      and (v!~'^\d{4}-\d{2}-\d{2}$' or v::date is null) then raise exception 'invalid_date'; end if;
 end loop;
 if nullif(p->>'made','')>nullif(p->>'expiresOn','') then raise exception 'invalid_date'; end if;
 for l in select value from jsonb_array_elements(lines) loop
   if jsonb_typeof(l)<>'object' or l='{}' or l-array['supplier','invoice','purchaseDate','received','quantity','price','currency','lot','made','expiryDate','orderRef','bin','legacy']<>'{}'
      or exists(select from jsonb_each(l) e where jsonb_typeof(e.value)<>'string' or length(e.value#>>'{}')>120)
      or coalesce(l->>'quantity','') !~ '^[0-9]{1,8}(\.[0-9]{1,6})?$' or (l->>'quantity')::numeric<=0
      or (asset and (l->>'quantity')::numeric<>(p->>'units')::int)
      or coalesce(l->>'currency','') not in ('EGP','USD','EUR','SAR','AED')
      or (nullif(l->>'price','') is not null and (l->>'price' !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' or (l->>'price')::numeric<=0))
      or (coalesce(l->>'legacy','false')<>'true' and (nullif(btrim(l->>'supplier'),'') is null or nullif(btrim(l->>'invoice'),'') is null
        or nullif(l->>'purchaseDate','') is null or nullif(l->>'price','') is null
        or (not asset and p->>'tracking' in ('lot','serial') and nullif(btrim(l->>'lot'),'') is null)
        or (not asset and p->>'tracking'='serial' and (l->>'quantity')::numeric<>1)
        or (not asset and p->>'expires'='true' and nullif(l->>'expiryDate','') is null)))
      or nullif(l->>'made','')>nullif(l->>'expiryDate','')
      then raise exception 'invalid_purchase' using errcode='22023'; end if;
   foreach f in array array['purchaseDate','received','made','expiryDate'] loop
     v:=nullif(l->>f,'');
     if v is not null and (v!~'^\d{4}-\d{2}-\d{2}$' or v::date is null) then raise exception 'invalid_date'; end if;
   end loop;
 end loop;
end $$;
revoke all on function agronova_private.catalog_validate(jsonb,jsonb,boolean) from public,anon,authenticated,service_role;
insert into agronova_private.catalog_choices(company_id,kind,field,scope,label,normalized)
select q.company_id,q.kind,e.key,'',btrim(e.value),agronova_private.catalog_norm(e.value)
from agronova_private.catalog_submissions q cross join lateral jsonb_each_text(q.payload) e
where e.key in ('category','location','model','manufacturer','color','uom','employee') and btrim(e.value)<>''
on conflict do nothing;

-- Catalog API
create or replace function public.catalog_entry(p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 a agronova_private.catalog_access; s agronova_private.inv_stores;
 prior agronova_private.catalog_submissions; x jsonb:=p_data; op_token uuid; receipt jsonb;
 item_id bigint; sku text; bar text; num text; serial_ text; sid bigint; v int;
 term text; filter_ text; k text; n int; result jsonb;
 filters jsonb; lines jsonb; detail jsonb; bytes_ bytea; f text; val text; scope_ text;
 choice_keys constant text[]:=array['category','type','uom','color','material','shape','brand','model','manufacturer','condition',
  'location','building','department','room','employee','upholstery','processor','ram','storage','power','thread','supplier','bin'];
 detail_keys constant text[]:=array['type','material','shape','brand','model','manufacturer','color','measure','length','width','height',
  'diameter','upholstery','processor','ram','storage','power','thread','condition','building','department','room','serviceDate',
  'warrantyMonths','warrantyEnd','made','expiresOn','alias'];
begin
 select * into a from agronova_private.catalog_access where user_id=auth.uid() for share;
 if not found then
   if p_action='context' then return null; end if;
   raise exception 'access_denied' using errcode='42501';
 end if;
 if a.inventory_manager and left(p_action,4)='inv_' then
   return public.inventory_workspace(a.company_id,p_action,x);
 end if;
 if p_action is null or p_action not in ('context','item','asset','register','choices','option','document','attach','history','asset_batch') then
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
   return jsonb_build_object('name',a.display_name,'warehouse',s.name,'active',s.state='active','registers',true,'details',true)
     ||case when a.inventory_manager then jsonb_build_object('manager',true) else '{}'::jsonb end;
 end if;
 if s.state<>'active' and not (a.inventory_manager and p_action='register') then raise exception 'store_inactive' using errcode='42501'; end if;
 if jsonb_typeof(x) is distinct from 'object' or length(x::text)>(case when p_action='attach' then 2900000 else 180000 end) then
   raise exception 'invalid_fields' using errcode='22023'; end if;
 if p_action='asset_batch' then
   if not a.inventory_manager then raise exception 'access_denied' using errcode='42501'; end if;
   if jsonb_typeof(x->'labels') is distinct from 'array' or jsonb_array_length(x->'labels') not between 2 and 50
     or jsonb_array_length(x->'labels') is distinct from (x->>'units')::int
     or exists(select from jsonb_array_elements(x->'labels') l where jsonb_typeof(l)<>'object' or l-array['key','serial','number','serialOrigin']<>'{}'
       or nullif(btrim(l->>'serial'),'') is null or nullif(btrim(l->>'number'),'') is null)
     or (select count(distinct (l->>'key')::uuid) from jsonb_array_elements(x->'labels') l)<>jsonb_array_length(x->'labels')
     then raise exception 'invalid_fields' using errcode='22023'; end if;
   perform pg_advisory_xact_lock(hashtextextended(a.company_id::text,119));
   if x?'id' and not exists(select from agronova_private.catalog_versions where actor=a.user_id and token=(x#>>'{labels,0,key}')::uuid)
     and not exists(select from agronova_private.catalog_submissions q where q.company_id=a.company_id and q.kind='asset'
       and q.asset is null and q.id=(x->>'id')::bigint and q.version=(x->>'version')::int and q.payload->>'units'=x->>'units')
     then raise exception 'stale'; end if;
   perform agronova_private.catalog_validate(x,coalesce(x->'purchases','[]'),true);
   n:=0;
   for detail in select value from jsonb_array_elements(x->'labels') loop
     result:=(x-'labels')||detail||'{"units":"1"}'::jsonb;
     if n>0 then result:=result-array['id','version']; end if;
     if jsonb_array_length(result->'purchases')=1 then result:=jsonb_set(result,'{purchases,0,quantity}','"1"'); end if;
     perform public.catalog_entry('asset',result);
     n:=n+1;
   end loop;
   return jsonb_build_object('saved',true,'count',n);
 end if;
 if p_action in ('choices','option') then
   k:=x->>'kind'; f:=x->>'field'; val:=btrim(x->>'label'); scope_:=agronova_private.catalog_norm(coalesce(x->>'scope',''));
   if k is null or k not in ('item','asset') or length(scope_)>160 then raise exception 'invalid_fields'; end if;
   if p_action='option' then
     if not a.inventory_manager or f is null or not(f=any(choice_keys) or f='property' or f ~ '^extra:[^|]{1,48}\|text\|[^|]{0,14}$')
       or val is null or length(val) not between 1 and 160 or (f='property' and (scope_='' or val!~'^extra:[^|]{1,48}\|(text|number|date)\|[^|]{0,14}$')) then
       raise exception 'access_denied' using errcode='42501'; end if;
     insert into agronova_private.catalog_choices values(a.company_id,k,f,scope_,val,agronova_private.catalog_norm(val)) on conflict do nothing;
     return jsonb_build_object('saved',true);
   end if;
   return jsonb_build_object('rows',coalesce((select jsonb_agg(jsonb_build_object('field',field,'scope',scope,'label',label) order by field,label)
     from agronova_private.catalog_choices where company_id=a.company_id and kind=k
       and (a.inventory_manager or field not in ('supplier','employee','location','room','building','bin'))),'[]'));
 end if;
 if p_action in ('document','attach','history') then
   if not a.inventory_manager then raise exception 'access_denied' using errcode='42501'; end if;
   select * into prior from agronova_private.catalog_submissions where company_id=a.company_id and id=(x->>'id')::bigint for update;
   if not found then raise exception 'access_denied' using errcode='42501'; end if;
   if p_action='history' then
     return jsonb_build_object('rows',coalesce((select jsonb_agg(t order by t.saved_at desc) from (
       select v.saved_at,ca.display_name author, v.request->>'location' location,v.request->>'room' room,
         v.request->>'department' department,v.request->>'employee' employee,v.request->>'units' units,
         v.request->>'condition' condition,v.request->'purchases' purchases
       from agronova_private.catalog_versions v left join agronova_private.catalog_access ca on v.actor=ca.user_id and ca.company_id=a.company_id
       where v.submission=prior.id order by saved_at desc limit 100)t),'[]'));
   elsif p_action='document' then
     return (select jsonb_build_object('data',encode(contents,'base64'),'extension',extension)
       from agronova_private.catalog_documents where submission=prior.id and category=x->>'category');
   end if;
   if prior.version is distinct from (x->>'version')::int then raise exception 'stale'; end if;
   bytes_:=decode(x->>'data','base64');
   val:=case when substring(bytes_,1,5)=decode('255044462d','hex') then 'pdf'
     when substring(bytes_,1,8)=decode('89504e470d0a1a0a','hex') then 'png'
     when substring(bytes_,1,3)=decode('ffd8ff','hex') then 'jpg' end;
   if val is null or (val='pdf' and x->>'category'='photo') then raise exception 'invalid_file'; end if;
   insert into agronova_private.catalog_documents(submission,category,extension,contents,actor)
     values(prior.id,x->>'category',val,bytes_,a.user_id)
     on conflict(submission,category) do update set extension=excluded.extension,contents=excluded.contents,actor=excluded.actor,saved_at=now();
   update agronova_private.catalog_submissions set version=version+1,updated_at=now() where id=prior.id;
   return jsonb_build_object('saved',true);
 end if;
 if p_action='register' then
   k:=x->>'kind'; filter_:=coalesce(x->>'status',''); term:=agronova_private.catalog_norm(coalesce(x->>'search',''));
   filters:=coalesce(x->'filters','{}');
   if k is null or k not in ('item','asset') or (x-array['kind','search','status','before','limit','filters'])<>'{}'
      or filter_ not in ('','pending','active','rejected','disabled') or length(term)>160 or jsonb_typeof(filters)<>'object'
      then raise exception 'invalid_fields' using errcode='22023'; end if;
   n:=greatest(1,least(200,coalesce((x->>'limit')::int,25)));
   with positions as (
     select j.item,sum(j.qty) qty,sum(j.available) filter(where j.expiry is null or j.expiry>=current_date) available,
       sum(j.qty) filter(where j.expiry<current_date) expired,
       sum(j.qty) filter(where j.expiry between current_date and current_date+30) expiring,
       sum(j.reserved) reserved
     from agronova_private.inv_positions j where j.company_id=a.company_id and k='item' and (a.inventory_manager or j.store=s.id) group by j.item
   ), matches as materialized (
     select q.id,q.version,q.payload,q.submitted_at,q.updated_at,state.status,
       state.lines purchases,state.missing, q.asset is not null linked,
       case when k='asset' then (q.payload->>'units')::numeric else coalesce(pos.qty,0) end quantity,
       coalesce(pos.available,0) available,coalesce(pos.expired,0) expired,coalesce(pos.expiring,0) expiring,coalesce(pos.reserved,0) reserved,
       ((q.asset is null or q.direct) and state.status<>'disabled'
         and (a.inventory_manager or (not q.direct and state.status in ('pending','rejected')))) editable
     from agronova_private.catalog_submissions q
     left join agronova_private.inv_catalog i on i.company_id=q.company_id and i.id=q.item
     left join positions pos on pos.item=q.item
     cross join lateral (select case when q.kind='item' then i.state when q.asset is not null or q.direct then 'active'
       when q.reviewed_at is not null then 'rejected' else 'pending' end status,
       case when a.inventory_manager then q.purchases else '[]'::jsonb end lines,
       (nullif(q.payload->>'category','') is null or nullif(q.payload->>'type','') is null or
         (q.kind='asset' and nullif(q.payload->>'condition','') is null)
         or (a.inventory_manager and (nullif(q.purchases#>>'{0,price}','') is null or nullif(q.purchases#>>'{0,purchaseDate}','') is null
           or exists(select from jsonb_array_elements(q.purchases) l where nullif(l->>'supplier','') is null or nullif(l->>'invoice','') is null or nullif(l->>'price','') is null or nullif(l->>'purchaseDate','') is null)))) missing) state
     where q.company_id=a.company_id and (a.inventory_manager or (q.store=s.id and q.actor=a.user_id)) and q.kind=k
       and (filter_='' or state.status=filter_)
       and (term='' or exists(select from jsonb_each_text(q.payload) field where strpos(agronova_private.catalog_norm(field.value),term)>0)
         or (a.inventory_manager and strpos(agronova_private.catalog_norm(state.lines::text),term)>0))
       and agronova_private.catalog_match(q.payload,state.lines,filters-'stockDue',state.missing)
       and (not filters?'stockDue' or coalesce(pos.expired,0)+coalesce(pos.expiring,0)>0)
   ), page as (select * from matches where x->>'before' is null or id<(x->>'before')::bigint order by id desc limit n+1)
   select jsonb_build_object('more',(select count(*)>n from page),'count',(select count(*) from matches),
     'quantity',(select coalesce(sum(quantity),0) from matches),
     'rows',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('files',case when a.inventory_manager then
       (select coalesce(jsonb_agg(d.category),'[]') from agronova_private.catalog_documents d where d.submission=t.id) else '[]'::jsonb end)
       order by t.id desc) from (select * from page order by id desc limit n)t),'[]'::jsonb))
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
     and q.version=v and (q.asset is null or (a.inventory_manager and q.direct)) for update;
   if not found then raise exception 'stale'; end if;
 end if;
 if x?'purchases' and not a.inventory_manager then raise exception 'access_denied' using errcode='42501'; end if;
 lines:=coalesce(x->'purchases',prior.purchases,'[]');
 x:=x-array['key','id','version','purchases'];
 if prior.asset is not null and (x->>'number',x->>'units',x->>'serial') is distinct from
    (prior.payload->>'number',prior.payload->>'units',prior.payload->>'serial') then raise exception 'op_locked'; end if;
 perform agronova_private.catalog_validate(x,lines,p_action='asset');
 select coalesce(jsonb_object_agg(key,value),'{}') into detail from jsonb_each(x)
   where (key=any(detail_keys) and not (key='color' and p_action='item')) or key like 'extra:%';
 if exists(select from jsonb_each(detail) d where length(d.key)>80 or jsonb_typeof(d.value)<>'string' or length(d.value#>>'{}')>160)
   or length(detail::text)>24000 or exists(select from jsonb_object_keys(detail) as fields(id_key) where id_key like 'extra:%' and id_key!~'^extra:[^|]{1,48}\|(text|number|date)\|[^|]{0,14}$') then raise exception 'invalid_fields' using errcode='22023'; end if;
 x:=x-array(select jsonb_object_keys(detail));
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
   if exists(select from agronova_private.finance_items f where f.company_id=a.company_id and f.kind='asset' and f.id is distinct from prior.asset
       and lower(f.body->>'number')=lower(num)) then raise exception 'duplicate' using errcode='23505'; end if;
   if serial_ is not null and (
     exists(select from agronova_private.catalog_submissions q where q.company_id=a.company_id and q.kind='asset'
       and q.id is distinct from sid and upper(btrim(q.payload->>'serial'))=serial_) or
     exists(select from agronova_private.finance_items f where f.company_id=a.company_id and f.kind='asset' and f.id is distinct from prior.asset
       and upper(btrim(f.body->>'serial'))=serial_) or
     exists(select from agronova_private.inv_catalog i where i.company_id=a.company_id and serial_ in (i.code,i.barcode))
   ) then raise exception 'duplicate_serial' using errcode='23505'; end if;
 end if;
 if sid is not null and not x?'category' and p_action='asset' then x:=x||jsonb_build_object('category',coalesce(prior.payload->>'category','')); end if;
 if sid is not null and not detail?'measure' then
   select coalesce(jsonb_object_agg(key,value),'{}')||detail into detail from jsonb_each(prior.payload)
     where (key=any(detail_keys) and not (key='color' and p_action='item')) or key like 'extra:%';
 end if;
 x:=x||detail;
 if sid is null then
   insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,item,direct)
    values(a.company_id,s.id,a.user_id,op_token,p_action,x,item_id,a.inventory_manager) returning id into sid;
 else
   update agronova_private.catalog_submissions set payload=x,direct=a.inventory_manager,version=version+1,updated_at=now(),reviewed_at=case when asset is not null then reviewed_at end,reviewed_by=case when asset is not null then reviewed_by end
     where id=sid;
 end if;
 update agronova_private.catalog_submissions set purchases=lines where id=sid;
 if a.inventory_manager then
   insert into agronova_private.catalog_choices(company_id,kind,field,scope,label,normalized)
   select a.company_id,p_action,j.key,
      case when j.key='type' then agronova_private.catalog_norm(coalesce(x->>'category',''))
        when j.key like 'extra:%' then agronova_private.catalog_norm(coalesce(x->>'type','')) else '' end,
      btrim(j.value),agronova_private.catalog_norm(j.value)
   from (select * from jsonb_each_text(x) union all select 'supplier',l->>'supplier' from jsonb_array_elements(lines) l) j
   where (j.key=any(choice_keys) or j.key like 'extra:%|text|%') and btrim(j.value)<>''
   on conflict do nothing;
 end if;
 insert into agronova_private.catalog_versions(actor,token,submission,request) values(a.user_id,op_token,sid,p_data);
 return jsonb_build_object('saved',true)||case when a.inventory_manager and p_action='item'
   then jsonb_build_object('item',item_id) else '{}'::jsonb end;
end $$;

create or replace function public.asset_inbox(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare r agronova_private.catalog_submissions; result jsonb;
begin
  if not exists(select from public.employees e where e.company_id=p_company and e.user_id=auth.uid()
    and e.active and e.role='admin') then raise exception 'access_denied' using errcode='42501'; end if;
  if p_action in ('list','unlinked') then
    return coalesce((select jsonb_agg(t order by t.id desc) from (
      select q.id,q.version,q.payload,q.purchases,q.direct,q.submitted_at,s.name warehouse,a.display_name author
      from agronova_private.catalog_submissions q join agronova_private.inv_stores s on s.id=q.store
      left join agronova_private.catalog_access a on a.user_id=q.actor and a.company_id=q.company_id
      where q.company_id=p_company and q.kind='asset' and q.reviewed_at is null and q.direct=(p_action='unlinked')
        and (p_data->>'before' is null or q.id<(p_data->>'before')::bigint)
      order by q.id desc limit 21) t),'[]'::jsonb);
  end if;
  if p_action is null or p_action not in ('accept','dismiss','link') then raise exception 'access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select * into r from agronova_private.catalog_submissions where company_id=p_company and kind='asset'
    and id=(p_data->>'id')::bigint and direct=(p_action='link') and reviewed_at is null and version=coalesce((p_data->>'version')::int,1) for update;
  if not found then raise exception 'stale'; end if;
  if p_action in ('accept','link') then
    result:=public.finance_operations(p_company,'op_add',jsonb_build_object('body',
      r.payload||jsonb_build_object('supplier',r.purchases#>>'{0,supplier}','invoice',r.purchases#>>'{0,invoice}',
        'day',r.payload->>'serviceDate','cost',case when r.purchases#>>'{0,currency}'='EGP' and
        exists(select from agronova_private.finance_setup cfg where cfg.company_id=p_company and cfg.config#>>'{ledger,currency}'='EGP' and cfg.config#>>'{ledger,scale}'='2')
        then round(nullif(r.purchases#>>'{0,price}','')::numeric*100*(r.payload->>'units')::numeric)::text end,'book',p_data->>'book','queue','new')));
    if result->>'id' is null then raise exception 'op_book'; end if;
  end if;
  update agronova_private.catalog_submissions set reviewed_by=auth.uid(), reviewed_at=now(), asset=(result->>'id')::bigint where id=r.id;
  return jsonb_build_object('saved',true);
end $$;
revoke all on function public.catalog_entry(text,jsonb),public.asset_inbox(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.catalog_entry(text,jsonb),public.asset_inbox(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
