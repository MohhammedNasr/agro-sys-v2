-- Retain op_list for older clients. New asset lists read only the requested
-- page and the book selector. The editor requests category defaults on demand.
begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;

-- Keep numeric identifiers (including zero-padded ones) ahead of text.
-- Use the original label and primary key to break ties on every page.
create function agronova_private.asset_number_order(label text)
returns numeric language sql immutable set search_path='' as $$
  select case when label ~ '^[+-]?[0-9]{1,100}$' then label::numeric else 'Infinity'::numeric end
$$;
create index finance_asset_page_by_number on agronova_private.finance_items
  (company_id,(body->>'book'),agronova_private.asset_number_order(body->>'number'),
   (coalesce(body->>'number','') collate "C"),id) where kind='asset';
create index finance_asset_page_by_id on agronova_private.finance_items
  (company_id,kind,(body->>'book'),id desc) where kind in ('asset','category','event');

-- Same projection as op_list. This private view runs under the invoker of
-- the existing permission-checked operation, never a broader view owner.
create view agronova_private.asset_operation_rows with (security_invoker=true) as
  select f.company_id,f.id,f.version,f.kind,f.code,f.state,f.body,f.parent_id,f.journal_id,
    j.status journal_status,q.id "catalogId",q.version "catalogVersion",q.payload->>'number' "catalogNumber",
    f.created_at,f.updated_at
  from agronova_private.finance_items f
  left join agronova_private.finance_journals j on j.company_id=f.company_id and j.id=f.journal_id
  left join agronova_private.catalog_submissions q on f.kind='asset' and q.company_id=f.company_id
    and q.asset=f.id and q.deleted_at is null
  where f.kind in ('asset','book','book_draft','category','event');
revoke all on agronova_private.asset_operation_rows from public,anon,authenticated,service_role;

-- Match the existing Ready / Exception distinction before applying LIMIT.
create function agronova_private.asset_exception(c uuid,b jsonb,disabled jsonb)
returns boolean language sql stable set search_path='' as $$
  select not exists (
    select from agronova_private.finance_periods p where p.company_id=c and p.module='FA'
      and p.inv_close is null and to_char(p.month_start,'YYYY-MM')=left(b->>'day',7)
  ) or exists (
    select from jsonb_each(b) a
    cross join lateral jsonb_array_elements_text(
      case when a.key in ('expense','reserve','costAccount','clearing') and jsonb_typeof(a.value)='array'
        then a.value else '[]' end) with ordinality segment(code,pos)
    where disabled->((pos-1)::text||':'||code)='true'::jsonb
  )
$$;

-- Use a plan specific to the current list so the query can seek into the
-- relevant partial index. No count, OFFSET or full-register response.
create function agronova_private.asset_page(c uuid,x jsonb)
returns jsonb language plpgsql stable set search_path='' set plan_cache_mode=force_custom_plan as $$
declare
  v text:=x->>'assetView';
  book_ text:=coalesce(x->>'book','');
  term text:=agronova_private.catalog_norm(coalesce(x->>'search',''));
  queue_ text:=coalesce(x->>'queue','');
  filters_ jsonb:=coalesce(x->'filters','{}');
  cur jsonb:=nullif(x->'cursor','null'::jsonb);
  n integer;
  numbered boolean:=v in ('asset','source','inquiry');
  ids bigint[];
  labels text[];
  serials text[];
  books jsonb;
  result jsonb;
  next_ jsonb;
  disabled jsonb;
begin
  -- A journal popup can read only the FA transaction referenced by an
  -- asset or event belonging to this company. Do not enumerate the GL.
  if x?'assetJournal' then
    if (x-'assetJournal'='{}' and jsonb_typeof(x->'assetJournal')='number'
        and x->>'assetJournal' ~ '^[1-9][0-9]{0,18}$') is not true then raise exception 'op_invalid'; end if;
    select jsonb_build_object('id',j.id,'document',j.document,'status',j.status,'version',j.version)
      into result from agronova_private.finance_journals j
      join agronova_private.finance_items f on f.company_id=j.company_id and f.journal_id=j.id
      where j.company_id=c and j.id=(x->>'assetJournal')::bigint and j.document->>'source'='FA'
        and f.kind in ('asset','event') and f.id::text=j.document->>'operation_id';
    if not found then raise exception 'stale'; end if;
    return result;
  end if;
  -- The single-asset and Excel migration previews need exact number/serial
  -- matches even when the corresponding record is outside the visible page.
  if x?'assetNumbers' then
    if (x-array['assetNumbers','book']='{}' and length(x::text)<=100000 and book_<>''
        and jsonb_typeof(x->'assetNumbers')='array') is not true then raise exception 'op_invalid'; end if;
    if jsonb_array_length(x->'assetNumbers')>200 then raise exception 'op_invalid'; end if;
    select array_agg(lower(btrim(value))),array_agg(upper(btrim(value))) into labels,serials
      from jsonb_array_elements_text(x->'assetNumbers') where btrim(value)<>'';
    return (select coalesce(jsonb_agg(to_jsonb(t)-'company_id' order by t.id desc),'[]')
      from agronova_private.asset_operation_rows t where t.company_id=c and t.kind='asset'
        and t.body->>'book'=book_ and (
          (coalesce(t.body->>'number','')<>'' and lower(t.body->>'number')=any(labels))
          or upper(btrim(t.body->>'serial'))=any(serials)));
  elsif x?'assetMetadata' then
    if (x-'assetMetadata'='{}' and jsonb_typeof(x->'assetMetadata')='string'
        and length(x->>'assetMetadata') between 1 and 100) is not true then raise exception 'op_invalid'; end if;
    return (select coalesce(jsonb_agg(to_jsonb(t)-'company_id' order by t.id desc),'[]')
      from agronova_private.asset_operation_rows t where t.company_id=c and t.kind='category'
        and t.state='active' and t.body->>'book'=x->>'assetMetadata');
  end if;

  if (v in ('asset','source','inquiry','move','adjust','depreciation','disposal','event','category','book')
      and x-array['assetView','book','search','queue','filters','limit','cursor']='{}' and length(x::text)<=12000
      and queue_ in ('','draft','active','hold','new','ready','exception','posted','retired')
      and coalesce(x->>'limit','20') ~ '^[0-9]{1,6}$'
      and jsonb_typeof(filters_)='object' and filters_-array['po','invoice','supplier','project']='{}'
      and (cur is null or (cur->>'view'=v and cur->>'id' ~ '^[0-9]{1,19}$'
          and jsonb_typeof(cur->'number')='string'))) is not true then raise exception 'op_invalid'; end if;
  n:=least(20,greatest(1,coalesce((x->>'limit')::int,20)));

  select coalesce(jsonb_agg(to_jsonb(t)-'company_id' order by t.id desc),'[]') into books
    from agronova_private.asset_operation_rows t where t.company_id=c and t.kind='book' and t.state='active';
  if not exists(select from jsonb_array_elements(books) t where t->>'code'=book_) then
    book_:=coalesce(books#>>'{0,code}','');
  end if;
  if cur is not null and cur->>'book' is distinct from book_ then raise exception 'op_invalid'; end if;
  if queue_ in ('ready','exception') then
    select config->'disabled' into disabled from agronova_private.finance_setup where company_id=c;
  end if;

  -- Seek on the numeric key for additions and inquiry, newest ID first for
  -- events, actions and setup. Filter on the server before reading row details.
  ids:=array(
    select f.id from agronova_private.finance_items f
    where f.company_id=c and (v='book' or f.body->>'book'=book_)
      and case
        when v='book' then f.kind in ('book','book_draft')
        when v in ('event','category') then f.kind=v
        when v in ('asset','source') then f.kind='asset' and f.state in ('new','hold','ready')
        when v='inquiry' then f.kind='asset' and f.state in ('posted','retired')
        else f.kind='asset' and f.state='posted' end
      and (case when numbered then
          (agronova_private.asset_number_order(f.body->>'number'),coalesce(f.body->>'number','') collate "C",f.id)
          > (agronova_private.asset_number_order(cur->>'number'),cur->>'number',(cur->>'id')::bigint)
        else f.id<(cur->>'id')::bigint end or cur is null)
      and case when queue_='' then true
        when queue_ in ('ready','exception') then f.state='ready' and
          agronova_private.asset_exception(c,f.body,disabled)=(queue_='exception')
        else f.state=queue_ end
      and (filters_='{}' or not exists(select from jsonb_each_text(filters_) e
        where strpos(agronova_private.catalog_norm(coalesce(f.body->>e.key,'')),agronova_private.catalog_norm(e.value))=0))
      and (term='' or strpos(agronova_private.catalog_norm(f.code),term)>0
        or exists(select from jsonb_each_text(f.body) t where strpos(agronova_private.catalog_norm(t.value),term)>0)
        or (f.kind='asset' and exists(select from agronova_private.catalog_submissions q where q.company_id=c
          and q.asset=f.id and q.deleted_at is null and strpos(agronova_private.catalog_norm(q.payload->>'number'),term)>0)))
    order by case when numbered then agronova_private.asset_number_order(f.body->>'number') end,
      (case when numbered then coalesce(f.body->>'number','') end) collate "C",
      case when numbered then f.id end,case when not numbered then f.id end desc
    limit n+1
  );
  select coalesce(jsonb_agg(to_jsonb(t)-'company_id' order by i.pos),'[]') into result
    from unnest(ids[1:n]) with ordinality i(id,pos)
    join agronova_private.asset_operation_rows t on t.company_id=c and t.id=i.id;
  if cardinality(ids)>n then
    next_:=jsonb_build_object('id',ids[n]::text,'number',coalesce(result#>>'{-1,body,number}',''),
      'book',book_,'view',v);
  end if;
  return jsonb_build_object('rows',result,'books',books,'book',book_,'next',next_);
end $$;
revoke all on function agronova_private.asset_page(uuid,jsonb),
  agronova_private.asset_number_order(text),agronova_private.asset_exception(uuid,jsonb,jsonb)
  from public,anon,authenticated,service_role;

-- Preserve the caller's company role check, legacy lists and scoped editor.
do $patch$
declare
  f text:=pg_get_functiondef('agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure);
  anchor text:=$a$elsif a='op_list' then$a$;
begin
  if cardinality(string_to_array(f,anchor))<>2 or strpos(f,'assetContext')=0
      or strpos(f,'membership not in (''admin'',''manager'')')=0 then raise exception 'Unexpected op_list API'; end if;
  execute replace(f,anchor,anchor||$a$
    if p_data ?| array['assetView','assetMetadata','assetNumbers','assetJournal'] then
      return agronova_private.asset_page(p_company,p_data);
    end if;$a$);
end $patch$;
notify pgrst,'reload schema';
commit;
