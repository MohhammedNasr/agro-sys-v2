begin;

-- An entry login has no employee membership, including pending invitations.
-- Only database administrators provision or revoke these bindings.
create table agronova_private.catalog_access (
  user_id uuid primary key references auth.users(id) on delete cascade,
  company_id uuid not null,
  store bigint not null,
  display_name text not null check (length(btrim(display_name)) between 1 and 100),
  foreign key(company_id,store) references agronova_private.inv_stores(company_id,id)
);
create index catalog_access_store on agronova_private.catalog_access(company_id,store);
create table agronova_private.catalog_submissions (
  id bigint generated always as identity primary key,
  company_id uuid not null, store bigint not null,
  actor uuid not null, request_id uuid not null, submitted_at timestamptz not null default now(),
  kind text not null check (kind in ('asset','item')), payload jsonb not null,
  item bigint, asset bigint, reviewed_by uuid, reviewed_at timestamptz,
  unique(actor,request_id),
  foreign key(company_id,store) references agronova_private.inv_stores(company_id,id),
  foreign key(company_id,item) references agronova_private.inv_catalog(company_id,id),
  foreign key(company_id,asset) references agronova_private.finance_items(company_id,id),
  check ((kind='item' and item is not null and asset is null) or (kind='asset' and item is null))
);
create index catalog_inbox on agronova_private.catalog_submissions(company_id,id desc)
  where kind='asset' and reviewed_at is null;
create unique index catalog_pending_asset on agronova_private.catalog_submissions(company_id,lower(payload->>'number'))
  where kind='asset' and reviewed_at is null;
alter table agronova_private.catalog_access enable row level security;
alter table agronova_private.catalog_submissions enable row level security;
revoke all on agronova_private.catalog_access,agronova_private.catalog_submissions from public,anon,authenticated;

create function agronova_private.catalog_exclusive() returns trigger
language plpgsql security definer set search_path='' as $$
declare addr text;
begin
  if tg_table_name='catalog_access' then
    select lower(btrim(email)) into strict addr from auth.users
      where id=new.user_id and email_confirmed_at is not null and email is not null;
    perform pg_advisory_xact_lock(hashtextextended(addr,221));
    if exists(select from public.employees e where e.user_id=new.user_id or lower(btrim(e.email))=addr)
      then raise exception 'membership_conflict' using errcode='42501'; end if;
  else
    addr:=lower(btrim(new.email));
    perform pg_advisory_xact_lock(hashtextextended(addr,221));
    if exists(select from agronova_private.catalog_access a join auth.users u on u.id=a.user_id
      where a.user_id=new.user_id or lower(btrim(u.email))=addr)
      then raise exception 'membership_conflict' using errcode='42501'; end if;
  end if;
  return new;
end $$;
revoke all on function agronova_private.catalog_exclusive() from public,anon,authenticated;
create trigger catalog_identity before insert or update of user_id on agronova_private.catalog_access
 for each row execute function agronova_private.catalog_exclusive();
create trigger employee_identity before insert or update of email,user_id on public.employees
 for each row execute function agronova_private.catalog_exclusive();

-- Never accept a company, store, state, balance, price or accounting fields from the entrant.
create function public.catalog_entry(p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  a agronova_private.catalog_access; s agronova_private.inv_stores;
  prior agronova_private.catalog_submissions; x jsonb:=p_data; token uuid;
  item_id bigint; sku text; bar text; num text;
begin
  select * into a from agronova_private.catalog_access where user_id=auth.uid() for share;
  if not found then
    if p_action='context' then return null; end if;
    raise exception 'access_denied' using errcode='42501';
  end if;
  if p_action is null or p_action not in ('context','item','asset') then
    raise exception 'access_denied' using errcode='42501';
  end if;
  if p_action<>'context' then perform pg_advisory_xact_lock(hashtextextended(a.company_id::text,119)); end if;
  select * into strict s from agronova_private.inv_stores where company_id=a.company_id and id=a.store for share;
  if p_action='context' then
    return jsonb_build_object('name',a.display_name,'warehouse',s.name,'active',s.state='active');
  end if;
  if jsonb_typeof(x) is distinct from 'object' or length(x::text)>6000 or x->>'key' is null
    then raise exception 'invalid_fields' using errcode='22023'; end if;
  token:=(x->>'key')::uuid;
  x:=x-'key';
  select * into prior from agronova_private.catalog_submissions where actor=a.user_id and request_id=token;
  if found then
    if prior.company_id<>a.company_id or prior.store<>s.id or prior.kind<>p_action or prior.payload<>x
      then raise exception 'stale'; end if;
    return jsonb_build_object('saved',true);
  end if;
  if s.state<>'active' then raise exception 'store_inactive' using errcode='42501'; end if;
  if exists(select from jsonb_each(x) f where jsonb_typeof(f.value)<>'string' or length(f.value#>>'{}')>160) then
    raise exception 'invalid_fields' using errcode='22023';
  end if;
  if p_action='item' then
    if (x-array['code','name','arabic','barcode','category','kind','uom','pack','tracking','expires'])<>'{}'
      or coalesce(x->>'expires','false') not in ('true','false')
      then raise exception 'invalid_fields' using errcode='22023'; end if;
    sku:=upper(btrim(x->>'code')); bar:=nullif(upper(btrim(x->>'barcode')),'');
    if sku=bar or exists(select from agronova_private.inv_catalog i where i.company_id=a.company_id
      and (i.code=bar or i.barcode=sku)) then raise exception 'duplicate' using errcode='23505'; end if;
    insert into agronova_private.inv_catalog(company_id,entity,code,name,arabic,barcode,category,kind,uom,pack,tracking,expires)
      values(a.company_id,s.entity,sku,btrim(x->>'name'),nullif(btrim(x->>'arabic'),''),bar,btrim(x->>'category'),
        x->>'kind',btrim(x->>'uom'),coalesce((x->>'pack')::integer,1),x->>'tracking',coalesce((x->>'expires')::boolean,false))
      returning id into item_id;
    insert into agronova_private.inv_stocking(company_id,store,item) values(a.company_id,s.id,item_id);
  else
    num:=x->>'number';
    if (x-array['number','description','category','location','serial','tag','manufacturer','model','employee','comments','units'])<>'{}'
      or (length(num) between 1 and 50 and num=btrim(num) and length(btrim(x->>'description')) between 1 and 140
        and length(btrim(x->>'location')) between 1 and 120 and x->>'units' ~ '^[1-9][0-9]{0,5}$') is not true
      then raise exception 'invalid_fields' using errcode='22023'; end if;
    if exists(select from agronova_private.finance_items f where f.company_id=a.company_id and f.kind='asset'
      and lower(f.body->>'number')=lower(num)) then raise exception 'duplicate' using errcode='23505'; end if;
  end if;
  insert into agronova_private.catalog_submissions(company_id,store,actor,request_id,kind,payload,item)
    values(a.company_id,s.id,a.user_id,token,p_action,x,item_id);
  return jsonb_build_object('saved',true);
end $$;

-- Book assignment uses the normal finance validation, never posts an asset.
create function public.asset_inbox(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare r agronova_private.catalog_submissions; result jsonb;
begin
  if not exists(select from public.employees e where e.company_id=p_company and e.user_id=auth.uid()
    and e.active and e.role='admin') then raise exception 'access_denied' using errcode='42501'; end if;
  if p_action='list' then
    return coalesce((select jsonb_agg(t order by t.id desc) from (
      select q.id,q.payload,q.submitted_at,s.name warehouse,a.display_name author
      from agronova_private.catalog_submissions q join agronova_private.inv_stores s on s.id=q.store
      left join agronova_private.catalog_access a on a.user_id=q.actor and a.company_id=q.company_id
      where q.company_id=p_company and q.kind='asset' and q.reviewed_at is null
        and (p_data->>'before' is null or q.id<(p_data->>'before')::bigint)
      order by q.id desc limit 21) t),'[]'::jsonb);
  end if;
  if p_action is null or p_action not in ('accept','dismiss') then raise exception 'access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select * into r from agronova_private.catalog_submissions where company_id=p_company and kind='asset'
    and id=(p_data->>'id')::bigint and reviewed_at is null for update;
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
