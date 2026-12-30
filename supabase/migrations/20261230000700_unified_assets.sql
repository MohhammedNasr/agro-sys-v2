-- A catalog submission is the physical master. Its existing company-bound
-- asset FK identifies the optional accounting extension. Never infer links
-- from text or rewrite historical records during deployment.
begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;

create index catalog_asset_accounting on agronova_private.catalog_submissions(company_id,asset)
  where asset is not null;
create index catalog_asset_label on agronova_private.catalog_submissions(company_id,upper(payload->>'number'))
  where kind='asset';
create index catalog_asset_shared_barcode on agronova_private.catalog_submissions(company_id,upper(btrim(payload->>'sharedBarcode')))
  where kind='asset' and payload?'sharedBarcode';

-- Explicit numbers and serials in a manual addition or import cannot
-- bypass the physical master. A deleted label also stays reserved.
create function agronova_private.asset_label_taken(c uuid,label_ text,except_id bigint default null)
returns boolean language sql stable set search_path='' as $$
  select nullif(btrim(label_),'') is not null and exists(
    select from agronova_private.catalog_submissions q
    where q.company_id=c and q.kind='asset' and q.id is distinct from except_id and (
      upper(q.payload->>'number')=upper(btrim(label_))
      or upper(btrim(q.payload->>'serial'))=upper(btrim(label_))
      or (q.payload?'sharedBarcode' and upper(btrim(q.payload->>'sharedBarcode'))=upper(btrim(label_)))))
$$;

-- Only these descriptive fields are shared with editable accounting drafts.
-- Neither catalog notes nor untrusted JSON keys can set accounts or balances.
create function agronova_private.asset_description(p jsonb) returns jsonb
language sql immutable strict set search_path='' as $$
  select jsonb_object_agg(k,coalesce(btrim(p->>k),''))
  from unnest(array['description','location','employee','tag','manufacturer','model','comments']) k
$$;

-- This read has a separate employee mandate from the warehouse catalog.
-- Apply the projection before filters/search/counts, including for managers.
create function agronova_private.asset_register(x jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare
  c uuid:=(x->>'_company')::uuid;
  admin_ boolean;
  term text:=agronova_private.catalog_norm(coalesce(x->>'search',''));
  status_ text:=coalesce(x->>'status','');
  filters jsonb:=coalesce(x->'filters','{}');
  trash boolean:=coalesce((x->>'trash')::boolean,false);
  totals boolean:=not (x?'paged' and x?'before');
  n int:=greatest(1,least(20,coalesce((x->>'limit')::int,20)));
  result jsonb;
begin
  select e.role='admin' into admin_ from public.employees e
    where e.company_id=c and e.user_id=auth.uid() and e.active and e.role in ('admin','manager')
    for share;
  if not found or (trash and not admin_) then raise exception 'access_denied' using errcode='42501'; end if;
  if (x->>'kind'='asset' and x->'unified'='true'::jsonb and length(x::text)<=180000
      and x-array['_company','_store','unified','kind','before','limit','paged','filters','search','status','trash']='{}'
      and (not x?'trash' or jsonb_typeof(x->'trash')='boolean') and jsonb_typeof(filters)='object'
      and status_ in ('','active','pending','rejected','disabled') and length(term)<=160) is not true
    then raise exception 'invalid_fields' using errcode='22023'; end if;

  -- Positive IDs are warehouse rows. Negative cursors are projections of
  -- pre-existing FA-only records, never valid catalog edit/document targets.
  with sources as not materialized (
    select q.id,q.version,q.submitted_at,q.updated_at,q.direct,q.store,q.asset,
      case when q.asset is not null or q.direct then 'active'
        when q.reviewed_at is not null then 'rejected' else 'pending' end status,
      case when admin_ then q.payload else
        (select jsonb_object_agg(key,value) from jsonb_each(q.payload)
          where key in ('number','serial','sharedBarcode','assetTracking','description','category','type','units',
            'location','employee','tag','manufacturer','model','comments','serviceDate','condition')) end payload,
      case when admin_ then q.purchases else
        coalesce((select jsonb_agg((select jsonb_object_agg(key,value) from jsonb_each(l)
          where key in ('price','currency','quantity','supplier','invoice','purchaseDate')))
          from jsonb_array_elements(q.purchases) l),'[]') end purchases,
      admin_ and not trash and (q.direct or q.asset is null) editable
    from agronova_private.catalog_submissions q
    where q.company_id=c and q.kind='asset' and (q.deleted_at is not null)=trash
      and (admin_ or q.direct or q.asset is not null)
    union all
    select -f.id,f.version,f.created_at,f.updated_at,false,null,f.id,'active',
      agronova_private.asset_description(f.body)||jsonb_strip_nulls(jsonb_build_object(
        'number',f.body->>'number','serial',f.body->>'serial','units',f.body->>'units',
        'category',f.body->>'category','serviceDate',f.body->>'day')),
      '[]'::jsonb,false
    from agronova_private.finance_items f
    where not trash and f.company_id=c and f.kind='asset' and not exists(
      select from agronova_private.catalog_submissions q where q.company_id=c and q.asset=f.id)
  ), matches as not materialized (
    select s.*,s.asset is not null linked,s.id<0 "financeOnly",
      f.id "financeId",f.version "financeVersion",f.body->>'number' "financeNumber",
      f.body->>'book' "financeBookCode",b.id "financeBook",f.state "financeState",
      case when s.payload->>'units' ~ '^[1-9][0-9]{0,5}$' then (s.payload->>'units')::int else 0 end quantity,v.missing
    from sources s
    left join agronova_private.finance_items f on f.company_id=c and f.kind='asset' and f.id=s.asset
    left join agronova_private.finance_items b on b.company_id=c and b.kind='book' and b.code=f.body->>'book'
    cross join lateral (select nullif(s.payload->>'category','') is null or nullif(s.payload->>'type','') is null
      or nullif(s.payload->>'condition','') is null or nullif(s.purchases#>>'{0,price}','') is null
      or nullif(s.purchases#>>'{0,purchaseDate}','') is null or nullif(s.purchases#>>'{0,supplier}','') is null
      or nullif(s.purchases#>>'{0,invoice}','') is null as missing) v
    where (status_='' or s.status=status_)
      and (term='' or exists(select from jsonb_each_text(s.payload) a
          where strpos(agronova_private.catalog_norm(a.value),term)>0)
        or strpos(agronova_private.catalog_norm(s.purchases::text),term)>0
        or strpos(agronova_private.catalog_norm(f.body->>'number'),term)>0
        or strpos(agronova_private.catalog_norm(f.body->>'serial'),term)>0)
      and (filters='{}' or agronova_private.catalog_match(s.payload,s.purchases,filters,v.missing))
  ), page as (
    select * from matches where x->>'before' is null or id<(x->>'before')::bigint order by id desc limit n+1
  ), summary as (select count(*) records,coalesce(sum(quantity),0) qty from matches where totals)
  select jsonb_build_object('count',case when totals then records end,'quantity',case when totals then qty end,
    'more',(select count(*)>n from page),
    'rows',coalesce((select jsonb_agg((to_jsonb(t)-'asset')||jsonb_build_object('files',
      case when admin_ and t.id>0 then coalesce((select jsonb_agg(d.category)
        from agronova_private.catalog_documents d where d.submission=t.id),'[]') else '[]'::jsonb end)
      order by t.id desc) from (select * from page order by id desc limit n)t),'[]'))
    into result from summary;
  return result;
end $$;
revoke all on function agronova_private.asset_description(jsonb),agronova_private.asset_register(jsonb),
  agronova_private.asset_label_taken(uuid,text,bigint)
  from public,anon,authenticated,service_role;

-- First accounting save, not a separate review or posting step. Hold the
-- same company lock as catalog edits, purchases and FA numbering. The
-- initial row, FK assignment and normal op_prepare are one transaction.
create or replace function public.asset_inbox(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  r agronova_private.catalog_submissions;
  f agronova_private.finance_items;
  actor uuid:=auth.uid();
  completing boolean:=p_action='complete';
  b jsonb; ledger jsonb; amount numeric; label text; serial_ text; identifiers text[];
begin
  perform from public.employees e where e.company_id=p_company and e.user_id=actor
    and e.active and (e.role='admin' or (e.role='manager' and completing)) for share;
  if not found then raise exception 'access_denied' using errcode='42501'; end if;
  if p_action in ('list','unlinked') then
    return coalesce((select jsonb_agg(t order by t.id desc) from (
      select q.id,q.version,q.payload,q.purchases,q.direct,q.submitted_at,s.name warehouse,a.display_name author
      from agronova_private.catalog_submissions q join agronova_private.inv_stores s on s.id=q.store
      left join agronova_private.catalog_access a on a.user_id=q.actor and a.company_id=q.company_id
      where q.company_id=p_company and q.kind='asset' and q.deleted_at is null
        and q.reviewed_at is null and q.direct=(p_action='unlinked')
        and (p_data->>'before' is null or q.id<(p_data->>'before')::bigint)
      order by q.id desc limit 21) t),'[]'::jsonb);
  end if;
  if p_action is null or p_action not in ('accept','dismiss','link','complete') then
    raise exception 'access_denied' using errcode='42501'; end if;
  if completing and (jsonb_typeof(p_data->'body')='object' and length(p_data::text)<=18000
      and p_data-array['id','version','body']='{}') is not true then raise exception 'op_invalid'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select * into r from agronova_private.catalog_submissions
    where company_id=p_company and kind='asset' and id=(p_data->>'id')::bigint
      and direct=(p_action in ('link','complete')) and asset is null and deleted_at is null and reviewed_at is null
      and version=coalesce((p_data->>'version')::int,case when not completing then 1 end) for update;
  if not found then raise exception 'stale'; end if;
  if p_action='dismiss' then
    update agronova_private.catalog_submissions set reviewed_by=auth.uid(),reviewed_at=now() where id=r.id;
    return jsonb_build_object('saved',true);
  end if;

  -- A pre-existing accounting record may predate barcode enforcement.
  -- Stop on an exact collision, never infer ownership or silently merge.
  identifiers:=array[upper(r.payload->>'number'),nullif(upper(btrim(r.payload->>'serial')),''),
    nullif(upper(btrim(r.payload->>'sharedBarcode')),'')];
  if exists(select from agronova_private.finance_items i where i.company_id=p_company and i.kind='asset'
      and (upper(btrim(i.body->>'serial'))=any(identifiers)
        or upper(btrim(i.body->>'number'))=any(identifiers))) then
    raise exception 'fa_serial_conflict'; end if;

  -- An existing price is a per-unit amount. Never assume an exchange rate,
  -- silently round a fractional minor unit, or treat purchase as service date.
  select config->'ledger' into ledger from agronova_private.finance_setup where company_id=p_company;
  if jsonb_array_length(r.purchases)=1 and r.purchases#>>'{0,currency}'=ledger->>'currency'
      and r.purchases#>>'{0,price}' ~ '^[0-9]{1,10}(\.[0-9]{1,2})?$'
      and (r.purchases#>>'{0,quantity}')::numeric=(r.payload->>'units')::int then
    amount:=(r.purchases#>>'{0,price}')::numeric*(r.payload->>'units')::int*power(10::numeric,(ledger->>'scale')::int);
    if amount<>trunc(amount) or amount<=0 or amount>=1e15 then amount:=null; end if;
  end if;
  -- Old clients kept the warehouse label as the book number. New saves use
  -- the existing sequential allocator and retain the physical barcode.
  label:=case when completing then '' else r.payload->>'number' end;
  serial_:=case when completing then coalesce(nullif(btrim(r.payload->>'sharedBarcode'),''),
    nullif(btrim(r.payload->>'serial'),''),r.payload->>'number') else coalesce(btrim(r.payload->>'serial'),'') end;
  b:=jsonb_build_object('queue','new','category',r.payload->>'category','supplier',r.purchases#>>'{0,supplier}',
      'invoice',r.purchases#>>'{0,invoice}','day',r.payload->>'serviceDate','cost',amount::bigint::text)
    ||case when completing then p_data->'body' else jsonb_build_object('book',p_data->>'book') end
    ||agronova_private.asset_description(r.payload)
    ||jsonb_build_object('number',label,'serial',serial_,'units',r.payload->>'units');
  insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
    values(p_company,'asset',gen_random_uuid()::text,'new',agronova_private.asset_description(r.payload)||
      jsonb_build_object('origin','Warehouse','book',b->>'book','number',label,'serial',serial_,
        'units',r.payload->>'units','sourceSubmission',r.id,'stagedBy',actor),actor,actor)
    returning * into f;
  update agronova_private.catalog_submissions
    set asset=f.id,reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now(),version=version+1 where id=r.id;
  perform public.finance_operations(p_company,'op_prepare',
    jsonb_build_object('id',f.id,'version',f.version,'body',b));
  select * into strict f from agronova_private.finance_items i where i.company_id=p_company and i.id=f.id;
  return jsonb_build_object('saved',true,'id',f.id,'version',f.version,'assetNumber',f.body->>'number');
end $$;
revoke all on function public.asset_inbox(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.asset_inbox(uuid,text,jsonb) to authenticated;

-- Guarded edits preserve the existing inventory, procurement and depreciation
-- paths. Abort the whole migration if an upstream routine has drifted.
create function pg_temp.unified_patch(src text,needle text,replacement text) returns text
language plpgsql as $$
begin
  src:=replace(src,chr(13),'');
  if cardinality(string_to_array(src,needle))<>2 then
    raise exception 'Unexpected asset API at %',left(needle,80); end if;
  return replace(src,needle,replacement);
end $$;

do $migration$
declare f text:=pg_get_functiondef('public.catalog_entry(text,jsonb)'::regprocedure);
begin
  f:=pg_temp.unified_patch(f,$a$if x?'_company' then$a$,$b$if p_action='register' and x?'unified' then
   return agronova_private.asset_register(x);
 end if;
 if x?'_company' then$b$);
  -- The warehouse manager already sees the company-wide physical register.
  -- Include only physical labels for assets not backed by a submission. Use
  -- anonymous negative page positions instead of exposing internal FA IDs.
  -- The original catalog branch still owns all edits, documents and trash.
  f:=pg_temp.unified_patch(f,$a$), page as (select * from matches where x->>'before' is null$a$,$b$
     union all
     select h.cursor_,null::int,h.label,null::timestamptz,null::timestamptz,'active',
       '[]'::jsonb,false,false,
       case when h.label->>'units' ~ '^[1-9][0-9]{0,5}$' then (h.label->>'units')::numeric else 0 end,
       0,0,0,0,false
     from (
       select -row_number() over(order by fi.id) cursor_,
         jsonb_strip_nulls(jsonb_build_object('description',fi.body->>'description','number',fi.body->>'number',
           'serial',fi.body->>'serial','units',fi.body->>'units','location',fi.body->>'location',
           'manufacturer',fi.body->>'manufacturer','model',fi.body->>'model')) label
       from agronova_private.finance_items fi
       where a.inventory_manager and not p_data?'_company' and k='asset'
         and not coalesce((x->>'trash')::boolean,false) and filter_ in ('','active')
         and fi.company_id=a.company_id and fi.kind='asset'
         and not exists(select from agronova_private.catalog_submissions q
           where q.company_id=a.company_id and q.asset=fi.id)
     ) h
     where (term='' or exists(select from jsonb_each_text(h.label) j
       where strpos(agronova_private.catalog_norm(j.value),term)>0))
       and (filters='{}' or agronova_private.catalog_match(h.label,'[]',filters,false))
   ), page as (select * from matches where x->>'before' is null$b$);
  f:=pg_temp.unified_patch(f,$a$case when term='' and filters='{}' and filter_='' then$a$,
    $b$case when term='' and filters='{}' and filter_=''
          and not (a.inventory_manager and not p_data?'_company' and k='asset') then$b$);
  f:=pg_temp.unified_patch(f,$a$to_jsonb(t)||jsonb_build_object('files',case when a.inventory_manager then$a$,
    $b$case when t.id<0 then jsonb_build_object('id',t.id,'payload',t.payload,'quantity',t.quantity,
         'status','active','readOnly',true,'editable',false,'purchases','[]'::jsonb) else to_jsonb(t) end
       ||jsonb_build_object('files',case when a.inventory_manager and t.id>0 then$b$);
  -- The original partial index reserves unreviewed numbers only. A saved
  -- extension has a separate FA number, so keep its physical number reserved.
  f:=pg_temp.unified_patch(f,$a$and lower(f.body->>'number')=lower(num))$a$,
    $b$and (lower(f.body->>'number')=lower(num) or upper(btrim(f.body->>'serial'))=upper(num)))
     or (num is distinct from prior.payload->>'number' and agronova_private.asset_label_taken(a.company_id,num,sid))$b$);
  f:=pg_temp.unified_patch(f,$a$and upper(btrim(f.body->>'serial'))=serial_)$a$,
    $b$and (upper(btrim(f.body->>'serial'))=serial_ or upper(btrim(f.body->>'number'))=serial_))$b$);
  -- Update only changed physical attributes while a draft is editable. Do
  -- not copy purchases to book cost, or modify a posted acquisition/event.
  f:=pg_temp.unified_patch(f,$a$update agronova_private.catalog_submissions set purchases=lines where id=sid;$a$,
    $b$update agronova_private.catalog_submissions set purchases=lines where id=sid;
 if prior.asset is not null then
   update agronova_private.finance_items i set body=i.body||coalesce((
       select jsonb_object_agg(d.key,d.value) from jsonb_each(agronova_private.asset_description(x)) d
       where d.value is distinct from agronova_private.asset_description(prior.payload)->d.key),'{}'),
     version=i.version+1,updated_at=now(),updated_by=a.user_id
   where i.company_id=a.company_id and i.id=prior.asset and i.kind='asset'
     and i.state in ('new','hold','ready') and i.journal_id is null;
 end if;$b$);
  execute f;

  f:=pg_get_functiondef('agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure);
  f:=pg_temp.unified_patch(f,$a$select f.id,f.version,f.kind,f.code,f.state,f.body,f.parent_id,f.journal_id,j.status journal_status,$a$,
    $b$select f.id,f.version,f.kind,f.code,f.state,f.body,f.parent_id,f.journal_id,j.status journal_status,
        q.id "catalogId",q.version "catalogVersion",q.payload->>'number' "catalogNumber",$b$);
  f:=pg_temp.unified_patch(f,$a$where f.company_id=p_company and (p_data->>'before' is null or f.id<(p_data->>'before')::bigint)$a$,
    $b$left join agronova_private.catalog_submissions q
        on f.kind='asset' and q.company_id=f.company_id and q.asset=f.id and q.deleted_at is null
      where f.company_id=p_company and (p_data->>'before' is null or f.id<(p_data->>'before')::bigint)
        and (not p_data?'assetContext' or (f.kind in ('book','category') and f.state='active')
          or (f.kind='asset' and f.id=(p_data->>'assetContext')::bigint)
          or (f.kind='event' and f.parent_id=(p_data->>'assetContext')::bigint))$b$);

  -- A linked draft's identity and descriptions cannot fork via an older
  -- accounting form. The company lock and FA version guard still apply.
  f:=pg_temp.unified_patch(f,$a$if a='op_prepare' and nullif(r.body->>'number','') is not null then$a$,
    $b$if (a in ('op_add','op_upload') and (
          agronova_private.asset_label_taken(p_company,attrs->>'number')
          or agronova_private.asset_label_taken(p_company,attrs->>'serial')))
        or (a='op_prepare' and attrs->>'serial' is distinct from r.body->>'serial'
          and agronova_private.asset_label_taken(p_company,attrs->>'serial')) then
      raise exception 'fa_serial_conflict' using detail=n::text;
    end if;
    if a='op_prepare' and exists(select from agronova_private.catalog_submissions q
        where q.company_id=p_company and q.asset=r.id) then
      if (attrs->>'units',attrs->>'serial') is distinct from
        (r.body->>'units',coalesce(r.body->>'serial','')) then raise exception 'fa_warehouse_changed'; end if;
      attrs:=attrs||agronova_private.asset_description(r.body);
    end if;
    if a='op_prepare' and nullif(r.body->>'number','') is not null then$b$);

  -- An automatically allocated number must skip another asset's barcode.
  -- Apply this to both PO transfers and manually prepared additions.
  if cardinality(string_to_array(f,$a$attrs:=attrs||jsonb_build_object('number',fa_next_number::text);$a$))<>3
    then raise exception 'Unexpected FA numbering'; end if;
  f:=replace(f,$a$attrs:=attrs||jsonb_build_object('number',fa_next_number::text);$a$,$b$
    while agronova_private.asset_label_taken(p_company,fa_next_number::text,
          case when a='op_prepare' then (r.body->>'sourceSubmission')::bigint end)
      or exists(select from agronova_private.finance_items z where z.company_id=p_company and z.kind='asset'
        and (a<>'op_prepare' or z.id<>r.id) and upper(btrim(z.body->>'serial'))=fa_next_number::text)
    loop fa_next_number:=fa_next_number+1; end loop;
    attrs:=attrs||jsonb_build_object('number',fa_next_number::text);$b$);
  execute f;

  -- Quantity labels and individual serials may both differ from the original
  -- catalog number. Conversion still requires the exact draft/version/source.
  f:=pg_get_functiondef('public.finance_operations(uuid,text,jsonb)'::regprocedure);
  f:=pg_temp.unified_patch(f,$a$numbers:=array_append(numbers,lower(b->>'number'));$a$,$b$
    if staged.id is null and (agronova_private.asset_label_taken(c,b->>'number')
        or agronova_private.asset_label_taken(c,b->>'serial'))
      then raise exception 'fa_serial_conflict' using detail=n::text; end if;
    numbers:=array_append(numbers,lower(b->>'number'));$b$);
  f:=pg_temp.unified_patch(f,$a$q.id::text=staged.body->>'sourceSubmission' and q.payload->>'number'=b->>'serial'
                    and coalesce(q.payload->>'serial','')='' and b->>'serial'<>''$a$,
    $b$q.id::text=staged.body->>'sourceSubmission' and b->>'serial'<>''
                    and coalesce(nullif(btrim(q.payload->>'sharedBarcode'),''),nullif(btrim(q.payload->>'serial'),''),
                      q.payload->>'number')=b->>'serial'$b$);
  execute f;
end $migration$;
notify pgrst,'reload schema';
commit;
