begin;
alter table agronova_private.catalog_submissions
  add column version integer not null default 1,
  add column updated_at timestamptz;
alter table agronova_private.inv_catalog
  add column color text, add column specification text,
  add column catalog_version integer not null default 1;

-- One write receipt per actor and idempotency key. Retain past revisions for review.
create table agronova_private.catalog_versions(
  actor uuid not null, token uuid not null, submission bigint not null references agronova_private.catalog_submissions(id),
  request jsonb not null, saved_at timestamptz not null default now(),
  primary key(actor,token));
alter table agronova_private.catalog_versions enable row level security;
revoke all on agronova_private.catalog_versions from public, anon, authenticated;
create index catalog_versions_record on agronova_private.catalog_versions(submission,saved_at);
insert into agronova_private.catalog_versions(actor,token,submission,request,saved_at)
  select actor,request_id,id,payload||jsonb_build_object('key',request_id),submitted_at
  from agronova_private.catalog_submissions;
create index catalog_register_scope on agronova_private.catalog_submissions(company_id,store,actor,kind,id desc);
create index catalog_serial_lookup on agronova_private.catalog_submissions(company_id,upper(btrim(payload->>'serial')))
  where kind='asset';
create index finance_serial_lookup on agronova_private.finance_items(company_id,upper(btrim(body->>'serial')))
  where kind='asset';

-- Only the submitted physical fields leave this function. No balances, costs or staff directory.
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
 if p_action is null or p_action not in ('context','item','asset','register') then
   raise exception 'access_denied' using errcode='42501';
 end if;
 if p_action in ('item','asset') then perform pg_advisory_xact_lock(hashtextextended(a.company_id::text,119)); end if;
 select * into strict s from agronova_private.inv_stores where company_id=a.company_id and id=a.store for share;
 if p_action='context' then
   return jsonb_build_object('name',a.display_name,'warehouse',s.name,'active',s.state='active','registers',true);
 end if;
 if s.state<>'active' then raise exception 'store_inactive' using errcode='42501'; end if;
 if jsonb_typeof(x) is distinct from 'object' or length(x::text)>6000 then
   raise exception 'invalid_fields' using errcode='22023'; end if;
 if p_action='register' then
   k:=x->>'kind'; filter_:=coalesce(x->>'status',''); term:=lower(btrim(coalesce(x->>'search','')));
   if k is null or k not in ('item','asset') or (x-array['kind','search','status','before','limit'])<>'{}' or
      filter_ not in ('','pending','active','rejected','disabled') or length(term)>160 then
      raise exception 'invalid_fields' using errcode='22023'; end if;
   n:=greatest(1,least(200,coalesce((x->>'limit')::int,25)));
   with page as (
     select q.id,q.version,q.payload,q.submitted_at,q.updated_at,state.status
     from agronova_private.catalog_submissions q
     left join agronova_private.inv_catalog i on i.company_id=q.company_id and i.id=q.item
     cross join lateral (select case when q.kind='item' then i.state when q.asset is not null then 'active'
       when q.reviewed_at is not null then 'rejected' else 'pending' end status) state
     where q.company_id=a.company_id and q.store=s.id and q.actor=a.user_id and q.kind=k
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
   where q.id=sid and q.actor=a.user_id and q.company_id=a.company_id and q.store=s.id and q.kind=p_action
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
     insert into agronova_private.inv_catalog(company_id,entity,code,name,arabic,barcode,category,kind,uom,pack,tracking,expires,color,specification)
       values(a.company_id,s.entity,sku,btrim(x->>'name'),nullif(btrim(x->>'arabic'),''),bar,btrim(x->>'category'),
       x->>'kind',btrim(x->>'uom'),coalesce((x->>'pack')::integer,1),x->>'tracking',coalesce((x->>'expires')::boolean,false),
       btrim(x->>'color'),btrim(x->>'specification')) returning id into item_id;
     insert into agronova_private.inv_stocking(company_id,store,item) values(a.company_id,s.id,item_id);
   else
     update agronova_private.inv_catalog set code=sku,name=btrim(x->>'name'),arabic=nullif(btrim(x->>'arabic'),''),
       barcode=bar,category=btrim(x->>'category'),kind=x->>'kind',uom=btrim(x->>'uom'),pack=coalesce((x->>'pack')::integer,1),
       tracking=x->>'tracking',expires=coalesce((x->>'expires')::boolean,false),color=btrim(x->>'color'),
       specification=btrim(x->>'specification'),state='pending',catalog_version=catalog_version+1
       where company_id=a.company_id and id=prior.item and state in ('pending','rejected') returning id into item_id;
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
   insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,item)
    values(a.company_id,s.id,a.user_id,op_token,p_action,x,item_id) returning id into sid;
 else
   update agronova_private.catalog_submissions set payload=x,version=version+1,updated_at=now(),reviewed_at=null,reviewed_by=null
     where id=sid;
 end if;
 insert into agronova_private.catalog_versions(actor,token,submission,request) values(a.user_id,op_token,sid,p_data);
 return jsonb_build_object('saved',true);
end $$;

-- Reject an approval from a screen opened before the last correction.
do $guard$
declare f text:=pg_get_functiondef('public.inventory_workspace(uuid,text,jsonb)'::regprocedure);
begin
 if strpos(f,'if i.state<>''pending'' then raise exception ''stale''; end if;')=0 then raise exception 'inventory_guard_not_found'; end if;
 execute replace(f,'if i.state<>''pending'' then raise exception ''stale''; end if;',
   'if i.state<>''pending'' or i.catalog_version<>coalesce((x->>''catalog_version'')::int,1) then raise exception ''stale''; end if;');
end $guard$;

-- Book assignment uses the normal finance validation, never posts an asset.
create or replace function public.asset_inbox(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare r agronova_private.catalog_submissions; result jsonb;
begin
  if not exists(select from public.employees e where e.company_id=p_company and e.user_id=auth.uid()
    and e.active and e.role='admin') then raise exception 'access_denied' using errcode='42501'; end if;
  if p_action='list' then
    return coalesce((select jsonb_agg(t order by t.id desc) from (
      select q.id,q.version,q.payload,q.submitted_at,s.name warehouse,a.display_name author
      from agronova_private.catalog_submissions q join agronova_private.inv_stores s on s.id=q.store
      left join agronova_private.catalog_access a on a.user_id=q.actor and a.company_id=q.company_id
      where q.company_id=p_company and q.kind='asset' and q.reviewed_at is null
        and (p_data->>'before' is null or q.id<(p_data->>'before')::bigint)
      order by q.id desc limit 21) t),'[]'::jsonb);
  end if;
  if p_action is null or p_action not in ('accept','dismiss') then raise exception 'access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select * into r from agronova_private.catalog_submissions where company_id=p_company and kind='asset'
    and id=(p_data->>'id')::bigint and reviewed_at is null and version=coalesce((p_data->>'version')::int,1) for update;
  if not found then raise exception 'stale'; end if;
  if p_action='accept' then
    result:=public.finance_operations(p_company,'op_add',jsonb_build_object('body',
      r.payload||jsonb_build_object('book',p_data->>'book','queue','new')));
    if result->>'id' is null then raise exception 'op_book'; end if;
  end if;
  update agronova_private.catalog_submissions set reviewed_by=auth.uid(), reviewed_at=now(), asset=(result->>'id')::bigint where id=r.id;
  return jsonb_build_object('saved',true);
end $$;
revoke all on function public.catalog_entry(text,jsonb),public.asset_inbox(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.catalog_entry(text,jsonb),public.asset_inbox(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
