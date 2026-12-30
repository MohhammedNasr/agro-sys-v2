begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;

-- The asset holds its current carrying amounts. Preserve the original monthly
-- history independently, including periods without a GL journal.
create table agronova_private.fa_history (
  company_id uuid not null, asset_id bigint not null, month_start date not null,
  amount bigint not null check (amount>0), accumulated bigint not null, ytd bigint not null,
  nbv bigint not null check (nbv>=0), treatment text not null
    check (treatment in ('closed','covered','history','draft')),
  event_id bigint unique, primary key (company_id,asset_id,month_start),
  foreign key (company_id,asset_id) references agronova_private.finance_items(company_id,id),
  foreign key (company_id,event_id) references agronova_private.finance_items(company_id,id),
  check ((event_id is not null)=(treatment='draft'))
);
alter table agronova_private.fa_history enable row level security;
revoke all on agronova_private.fa_history from public,anon,authenticated;

-- Reuse the posted asset engine for all subsequent movements. The only
-- acquisition exception is a server-created asset with a saved conversion.
-- Fail installation if an upstream change makes an anchor ambiguous.
do $patch$
declare
  f text;
  old_ text;
begin
  f:=pg_get_functiondef('agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure);
  old_:=$a$r.state<>'posted' or not exists(select from agronova_private.finance_journals$a$;
  if array_length(string_to_array(f,old_),1)<>2 then raise exception 'Unexpected FA acquisition guard'; end if;
  f:=replace(f,old_,$a$r.state<>'posted' or
    not exists(select from agronova_private.fa_history h where h.company_id=p_company and h.asset_id=r.id)
    and not exists(select from agronova_private.finance_journals$a$);
  old_:=$a$(r.body->>'day')::date + make_interval(months=>used)$a$;
  if array_length(string_to_array(f,old_),1)<>2 then raise exception 'Unexpected depreciation method'; end if;
  execute replace(f,old_,$a$coalesce(r.body->>'depreciationStart',r.body->>'day')::date + make_interval(months=>used)$a$);
  f:=pg_get_functiondef('agronova_private.asset_event_guard()'::regprocedure);
  old_:=$a$(old.body->>'day')::timestamp$a$;
  if array_length(string_to_array(f,old_),1)<>2 then raise exception 'Unexpected FA event guard'; end if;
  execute replace(f,old_,$a$coalesce(old.body->>'depreciationStart',old.body->>'day')::timestamp$a$);
  -- Only the migration path constructs these fields. Check its conversion
  -- date against the book. Normal additions and live events keep their dates.
  f:=pg_get_functiondef('agronova_private.asset_book_guard()'::regprocedure);
  old_:=$a$dt text:=nullif(new.body->>'day','');$a$;
  if array_length(string_to_array(f,old_),1)<>2 then raise exception 'Unexpected FA date guard'; end if;
  execute replace(f,old_,$a$dt text:=case when new.body->>'origin'='Migration' and
    (new.kind='asset' or (new.kind='event' and new.body->>'action'='historical_depreciation'))
    then new.body->>'cutover' else nullif(new.body->>'day','') end;$a$);
end $patch$;

-- Conservatively withhold back-posting when the reserve was carried forward,
-- a monthly balance already exists, or either module is closed. Include drafts.
create function agronova_private.fa_history_status(c uuid, b jsonb, m date, omit bigint default null)
returns text language sql stable set search_path='' as $$
  select case
    when exists (
      select from agronova_private.finance_journals j
      where j.company_id=c and j.id is distinct from omit and j.document->>'source' in ('GL','FA')
      and (
        (j.document->>'kind'='opening' and (j.document->>'day')::date>m and
          (lower(btrim(j.document->>'party')) in (lower(b->>'number'),nullif(lower(b->>'serial'),'')) or
           exists(select from jsonb_array_elements(j.document->'lines') l
             where l->'codes' in (b->'costAccount',b->'reserve',b->'expense'))))
        or (left(j.document->>'day',7)=to_char(m,'YYYY-MM') and j.document->>'kind'<>'opening' and
          ((lower(btrim(j.document->>'party')) in (lower(b->>'number'),nullif(lower(b->>'serial'),''))
            and j.document->>'kind'='depreciation')
           or (not (j.document ? 'operation_id') and exists(
             select from jsonb_array_elements(j.document->'lines') l where l->'codes'=b->'reserve'))))
      )
    ) then 'covered'
    when 2<>(select count(distinct module) from agronova_private.finance_periods
      where company_id=c and module in ('FA','GL') and month_start=m) then 'closed'
    else 'eligible' end
$$;

-- Recheck at final posting, even if the user posts through the GL journal list.
create function agronova_private.fa_history_post_guard() returns trigger language plpgsql set search_path='' as $$
declare e agronova_private.finance_items;
begin
  select * into e from agronova_private.finance_items
    where company_id=new.company_id and journal_id=new.id and kind='event' and body->>'action'='historical_depreciation';
  if found then
    perform pg_advisory_xact_lock(hashtextextended(new.company_id::text,119));
    if agronova_private.fa_history_status(new.company_id,e.body,
      date_trunc('month',(e.body->>'day')::timestamp)::date,new.id)<>'eligible'
    then raise exception 'fa_history_conflict'; end if;
  end if;
  return new;
end $$;
create trigger fa_history_post_guard before update of status on agronova_private.finance_journals
 for each row when (old.status='draft' and new.status='final' and new.document->>'source'='FA'
   and new.document->>'kind'='depreciation') execute function agronova_private.fa_history_post_guard();

create function agronova_private.fa_monthly_draft(c uuid, asset bigint, b jsonb, mon jsonb)
returns bigint language plpgsql set search_path='' as $$
declare
  eid bigint; jid bigint; charge bigint:=(mon->>'amount')::bigint;
  d text:=mon->>'day';
begin
  insert into agronova_private.finance_items(company_id,kind,code,state,body,parent_id,created_by,updated_by)
    values(c,'event',gen_random_uuid()::text,'accounting',b||jsonb_build_object(
      'action','historical_depreciation','day',d,'amount',mon->>'amount','accumulated',mon->>'accumulated',
      'months',mon->'months'),asset,auth.uid(),auth.uid()) returning id into eid;
  jid:=(public.finance_workspace(c,'save',jsonb_build_object('final',false,'document',jsonb_build_object(
    'source','FA','kind','depreciation','operation_id',eid,'unit',b->>'unit','day',d,
    'ref','FA-MIG/'||asset||'/'||left(d,7),'party',b->>'number','category','Historical depreciation',
    'description','Historical depreciation · '||(b->>'number')||' · '||left(d,7)||' · '||(b->>'description'),
    'lines',jsonb_build_array(agronova_private.op_line(b->'expense',charge),
                             agronova_private.op_line(b->'reserve',-charge)))))->>'id')::bigint;
  if jid is null then raise exception 'op_invalid'; end if;
  update agronova_private.finance_items set journal_id=jid,state='posted' where id=eid and company_id=c;
  return eid;
end $$;

alter function public.finance_operations(uuid,text,jsonb) set schema agronova_private;
alter function agronova_private.finance_operations(uuid,text,jsonb) rename to finance_operations_pre_conversion;
revoke all on function agronova_private.finance_operations_pre_conversion(uuid,text,jsonb),
  agronova_private.fa_history_status(uuid,jsonb,date,bigint),agronova_private.fa_history_post_guard(),
  agronova_private.fa_monthly_draft(uuid,bigint,jsonb,jsonb) from public,anon,authenticated;

create function public.finance_operations(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  c uuid:=p_company; actor uuid:=auth.uid(); opts jsonb:=p_data->'body';
  committing boolean:=p_action='op_migrate';
  drafts boolean:=(p_data#>'{body,drafts}')='true'::jsonb;
  book agronova_private.finance_items; cat jsonb; cfg jsonb;
  staged agronova_private.finance_items;
  b jsonb; x jsonb; months_ jsonb; mon jsonb; review jsonb:='[]'; prior jsonb;
  cost bigint; residual bigint; reserve bigint; ytd bigint; charge bigint;
  total int:=0; n int:=0; count_drafts int:=0; used int; life int;
  m date; cutoff date; start_ date; treatment text; aid bigint; eid bigint;
  token text; numbers text[]:='{}';
begin
  if p_action is null or p_action not in ('op_migration_preview','op_migrate','op_migration_history') then
    return agronova_private.finance_operations_pre_conversion(c,p_action,p_data);
  end if;
  if actor is null or not exists(select from public.employees where company_id=c and user_id=actor
      and active and (role='admin' or (role='manager' and p_action='op_migration_history')))
    then raise exception 'access_denied'; end if;
  if p_action='op_migration_history' then
    select coalesce(jsonb_agg(jsonb_build_object('day',(h.month_start+interval '1 month - 1 day')::date,
        'amount',h.amount::text,'accumulated',h.accumulated::text,'ytd',h.ytd::text,'nbv',h.nbv::text,
        'status',coalesce(j.status,h.treatment),'journal',j.id) order by h.month_start),'[]'::jsonb)
      into prior from agronova_private.fa_history h
      left join agronova_private.finance_items e on e.id=h.event_id and e.company_id=h.company_id
      left join agronova_private.finance_journals j on j.company_id=e.company_id and j.id=e.journal_id
      where h.company_id=c and h.asset_id=(p_data->>'id')::bigint;
    return prior;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(c::text,119));
  select config into cfg from agronova_private.finance_setup where company_id=c;
  select * into book from agronova_private.finance_items where company_id=c and kind='book'
    and state='active' and code=opts->>'book';
  if book.id is null then raise exception 'op_book'; end if;
  if (jsonb_typeof(p_data->'rows')='array' and jsonb_array_length(p_data->'rows') between 1 and 200
      and jsonb_typeof(opts->'drafts')='boolean' and length(p_data::text)<=3000000) is not true
    then raise exception 'op_invalid'; end if;
  if (opts->>'cutover' ~ '^(19|2[0-9])[0-9]{2}-(0[1-9]|1[0-2])-01$') is not true
    then raise exception 'fa_cutover'; end if;
  cutoff:=(opts->>'cutover')::date;
  if cutoff<(book.body->>'startDate')::date then raise exception 'fa_cutover'; end if;
  for x in select value from jsonb_array_elements(p_data->'rows') loop
    n:=n+1;
    if jsonb_typeof(x)<>'object' or length(x::text)>12000 then raise exception 'op_invalid'; end if;
    select jsonb_object_agg(k,coalesce(btrim(x->>k),'')) into b from unnest(array[
      'description','number','category','location','employee','serial','tag','manufacturer','model',
      'comments','day','units','cost','life','residual','project','invoice','supplier','depreciationStart']) k;
    if lower(b->>'number')=any(numbers) then raise exception 'fa_duplicate' using detail=n::text; end if;
    select * into staged from agronova_private.finance_items f
      where f.company_id=c and f.kind='asset' and lower(f.body->>'number')=lower(b->>'number');
    if found then
      -- Only an explicitly selected, unposted warehouse draft may be converted
      -- in place. Include its version in the review and retain the physical link.
      if staged.body->>'origin' is distinct from 'Warehouse' or staged.state<>'new'
         or staged.parent_id is not null or staged.journal_id is not null
         or staged.body->>'book' is distinct from book.code or not (x ? 'draftId')
        then raise exception 'fa_duplicate' using detail=n::text; end if;
      if x->>'draftId' is distinct from staged.id::text or x->>'draftVersion' is distinct from staged.version::text
         or coalesce(staged.body->>'serial','') is distinct from b->>'serial'
         or not exists(select from agronova_private.catalog_submissions q
              where q.company_id=c and q.asset=staged.id and q.kind='asset' and q.deleted_at is null
                and q.payload->>'units'=b->>'units'
                and ((q.payload->>'number'=b->>'number' and coalesce(q.payload->>'serial','')=b->>'serial')
                  or (q.id::text=staged.body->>'sourceSubmission' and q.payload->>'number'=b->>'serial'
                    and coalesce(q.payload->>'serial','')='' and b->>'serial'<>'')))
        then raise exception 'fa_warehouse_changed' using detail=n::text; end if;
      b:=b||jsonb_strip_nulls(jsonb_build_object('draftId',staged.id,'draftVersion',staged.version,
        'sourceSubmission',staged.body->'sourceSubmission','stagedBy',staged.body->'stagedBy'));
    elsif x ? 'draftId' then
      raise exception 'fa_warehouse_changed' using detail=n::text;
    end if;
    -- Also reject a stale template that still uses the warehouse label as its key.
    if exists(select from agronova_private.finance_items f
        where f.company_id=c and f.kind='asset' and f.id is distinct from staged.id
          and nullif(btrim(f.body->>'serial'),'') is not null
          and upper(btrim(f.body->>'serial')) in (upper(b->>'number'),upper(b->>'serial')))
       or exists(select from jsonb_array_elements(review) t
          where nullif(upper(t#>>'{asset,serial}'),'') in (upper(b->>'number'),upper(b->>'serial')))
      then raise exception 'fa_serial_conflict' using detail=n::text; end if;
    numbers:=array_append(numbers,lower(b->>'number'));
    if b->>'depreciationStart' !~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$'
       or b->>'day' !~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$' then
      raise exception 'fa_start' using detail=n::text; end if;
    start_:=(b->>'depreciationStart')::date;
    if start_<(b->>'day')::date or start_>=cutoff then raise exception 'fa_start' using detail=n::text; end if;
    select f.body into cat from agronova_private.finance_items f where f.company_id=c and f.kind='category'
      and f.parent_id=book.id and lower(f.code)=lower(b->>'category');
    if cat is null then raise exception 'fa_category' using detail=n::text; end if;
    b:=b||jsonb_build_object('unit',book.body->>'unit','book',book.code,'origin','Migration',
      'costAccount',cat->'costAccount','clearing',cat->'clearing','reserve',cat->'reserve',
      'expense',coalesce(nullif(x->'expense','null'),cat->'expense'),
      'cutover',cutoff,'lastDay',cutoff,'life',coalesce(nullif(b->>'life',''),cat->>'life'),
      'residual',coalesce(nullif(b->>'residual',''),'0'),'migrationCost',b->>'cost',
      'migrationDrafts',drafts);
    perform agronova_private.op_validate_asset(cfg,b);
    if (b->>'units')::bigint < (book.body->>'minUnits')::bigint
      or (b->>'cost')::bigint < (book.body->>'minCost')::bigint
      then raise exception 'op_threshold' using detail=n::text; end if;
    cost:=(b->>'cost')::bigint; residual:=(b->>'residual')::bigint; life:=(b->>'life')::int;
    m:=date_trunc('month',start_::timestamp)::date; reserve:=0; used:=0; ytd:=0; months_:='[]';
    while m<cutoff and used<life loop
      total:=total+1;
      if total>6000 then raise exception 'fa_batch_size'; end if;
      if extract(month from m)=(cfg#>>'{ledger,start}')::int then ytd:=0; end if;
      charge:=round((cost-reserve-residual)::numeric/(life-used))::bigint;
      if charge<=0 then raise exception 'op_asset'; end if;
      used:=used+1; reserve:=reserve+charge; ytd:=ytd+charge;
      treatment:=case when drafts then agronova_private.fa_history_status(c,b,m) else 'history' end;
      if treatment='eligible' then count_drafts:=count_drafts+1; end if;
      months_:=months_||jsonb_build_array(jsonb_build_object(
        'day',(m+interval '1 month - 1 day')::date,'months',used,'amount',charge::text,
        'accumulated',reserve::text,'ytd',ytd::text,'nbv',(cost-reserve)::text,'status',treatment));
      m:=(m+interval '1 month')::date;
    end loop;
    b:=b||jsonb_build_object('months',used,'accumulated',reserve::text);
    review:=review||jsonb_build_array(jsonb_build_object('asset',b,'schedule',months_));
  end loop;
  -- Compare the complete reviewed snapshot under the company lock. A period,
  -- category, balance or input change requires a fresh review before any write.
  token:=md5(review::text);
  if not committing then
    return jsonb_build_object('review',review,'token',token,'drafts',count_drafts,'months',total);
  end if;
  if p_data->>'token' is distinct from token then raise exception 'fa_review_changed'; end if;
  for x in select value from jsonb_array_elements(review) loop
    b:=x->'asset';
    if b ? 'draftId' then
      update agronova_private.finance_items
        set body=b,state='posted',updated_by=actor,updated_at=now(),version=version+1
        where company_id=c and id=(b->>'draftId')::bigint and version=(b->>'draftVersion')::int
          and kind='asset' and state='new' and body->>'origin'='Warehouse'
          and parent_id is null and journal_id is null returning id into aid;
      if not found then raise exception 'fa_warehouse_changed'; end if;
    else
      insert into agronova_private.finance_items(company_id,kind,code,state,body,created_by,updated_by)
        values(c,'asset',gen_random_uuid()::text,'posted',b,actor,actor) returning id into aid;
    end if;
    for mon in select value from jsonb_array_elements(x->'schedule') loop
      eid:=null; treatment:=mon->>'status';
      if treatment='eligible' then
        eid:=agronova_private.fa_monthly_draft(c,aid,b,mon);
        treatment:='draft';
      end if;
      insert into agronova_private.fa_history(company_id,asset_id,month_start,amount,accumulated,ytd,nbv,treatment,event_id)
      values(c,aid,date_trunc('month',(mon->>'day')::timestamp)::date,(mon->>'amount')::bigint,
        (mon->>'accumulated')::bigint,(mon->>'ytd')::bigint,(mon->>'nbv')::bigint,treatment,eid);
    end loop;
  end loop;
  return jsonb_build_object('count',n,'drafts',count_drafts,'months',total);
end $$;
revoke all on function public.finance_operations(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_operations(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
