begin;

-- One base-currency ledger per workspace. Codes are text, amounts are
-- nonnegative integer strings in minor units, including on web clients.
create table agronova_private.finance_setup (
  company_id uuid primary key references public.companies(id),
  config jsonb not null,
  revision integer not null,
  updated_by uuid not null,
  updated_at timestamptz not null default now()
);
create table agronova_private.finance_journals (
  id bigint generated always as identity primary key,
  company_id uuid not null references agronova_private.finance_setup(company_id),
  document jsonb not null,
  status text not null check (status in ('draft','final')),
  version integer not null default 1,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  updated_by uuid not null,
  updated_at timestamptz not null default now(),
  posted_by uuid,
  posted_at timestamptz,
  check ((status='final')=(posted_by is not null and posted_at is not null))
);
create unique index finance_reference on agronova_private.finance_journals
 (company_id,(document->>'source'),lower(document->>'ref'));
create index finance_history on agronova_private.finance_journals(company_id,id desc);
alter table agronova_private.finance_setup enable row level security;
alter table agronova_private.finance_journals enable row level security;
revoke all on agronova_private.finance_setup, agronova_private.finance_journals from public, anon, authenticated;

create function agronova_private.finance_validate(s jsonb, previous jsonb)
returns void language plpgsql set search_path='' as $$
declare
  seg integer; dict jsonb; v jsonb; k text; digits int; seen text[]:='{}';
begin
  if not coalesce(jsonb_typeof(s)='object' and length(s::text)<=4000000
    and jsonb_typeof(s->'ledger')='object'
    and jsonb_typeof(s#>'{ledger,name}')='string'
    and length(btrim(s#>>'{ledger,name}')) between 1 and 140
    and (s#>>'{ledger,currency}') ~ '^[A-Z]{3}$'
    and jsonb_typeof(s#>'{ledger,scale}')='number'
    and (s#>>'{ledger,scale}') ~ '^[0-3]$'
    and jsonb_typeof(s#>'{ledger,start}')='number'
    and (s#>>'{ledger,start}') ~ '^([1-9]|1[0-2])$'
    and jsonb_typeof(s->'units')='object'
    and jsonb_typeof(s->'values')='object'
    and jsonb_array_length(s->'widths')=7,false)
    then raise exception 'invalid_ledger'; end if;
  if previous is not null and (s->'ledger'<>previous->'ledger'
      or s->'widths'<>previous->'widths') then raise exception 'setup_locked'; end if;
  for seg in 0..7 loop
    if seg=7 then
      dict:=s->'units';
    else
      dict:=s->'values'->(seg::text);
      if (jsonb_typeof(s->'widths'->seg)='number'
          and (s->'widths'->>seg) ~ '^([1-9]|1[0-8])$') is not true
        then raise exception 'invalid_width'; end if;
      digits:=(s->'widths'->>seg)::int;
    end if;
    if (jsonb_typeof(dict)='object' and dict<>'{}'::jsonb) is not true
        then raise exception 'missing_values'; end if;
    if previous is not null and exists(
      select from jsonb_each(case when seg=7 then previous->'units'
          else previous->'values'->(seg::text) end) old
      where dict->old.key is distinct from old.value)
      then raise exception 'setup_locked'; end if;
    if seg=2 and (select count(*) from jsonb_object_keys(dict))<2
      then raise exception 'missing_accounts'; end if;
    for k,v in select * from jsonb_each(dict) loop
      if (jsonb_typeof(v)='array' and length(btrim(v->>0)) between 1 and 250
        and jsonb_array_length(v)=case when seg=0 then 8 else 2 end) is not true
        or exists(select from jsonb_array_elements(v) t(item)
            where jsonb_typeof(item)<>'string' or length(item#>>'{}')>250)
        then raise exception 'invalid_value'; end if;
      if seg<7 and (length(k)<>digits or k !~ '^[0-9]+$') then raise exception 'invalid_code'; end if;
      if seg=0 then
        if btrim(v->>1)='' or btrim(v->>2)='' or btrim(v->>3)=''
          or lower(v->>1)=any(seen)
          or not exists(select from jsonb_each(s->'units') u where u.value->>1=k)
          then raise exception 'invalid_entity'; end if;
        seen:=array_append(seen,lower(v->>1));
      elsif seg=7 then
        if k !~ '^[A-Za-z0-9_-]{1,30}$' or not ((s#>'{values,0}') ? (v->>1))
          then raise exception 'invalid_unit'; end if;
      elsif seg=2 then
        if v->>1 not in ('Asset','Liability','Equity','Revenue','Expense')
          then raise exception 'invalid_account_type'; end if;
      elsif v->>1<>'' then raise exception 'invalid_type'; end if;
    end loop;
  end loop;
end $$;
revoke all on function agronova_private.finance_validate(jsonb,jsonb) from public, anon, authenticated;

create function public.finance_workspace(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); access_role text; s jsonb; rev int; doc jsonb; old_doc jsonb;
  line jsonb; codes jsonb; seg int; debit numeric:=0; credit numeric:=0;
  src text; ref text; kind text; d date; outcome jsonb; period int; occurrences int;
  result_id bigint; finalise boolean; series uuid; j int; unit text;
begin
  select role into access_role from public.employees
    where company_id=p_company and user_id=actor and active;
  if actor is null or access_role is null or access_role not in ('admin','manager')
    then raise exception 'access_denied'; end if;
  if p_action='list' then
    select coalesce(jsonb_agg(to_jsonb(t) order by t.id desc),'[]'::jsonb) into outcome from
      (select id,document,status,version,created_at,posted_at,created_by,posted_by
       from agronova_private.finance_journals where company_id=p_company
       and (p_data->>'before' is null or id<(p_data->>'before')::bigint)
       order by id desc limit 100) t;
    return outcome;
  end if;
  if p_action='load' then
    select config,revision into s,rev from agronova_private.finance_setup where company_id=p_company;
    return jsonb_build_object('setup',s,'version',coalesce(rev,0));
  end if;
  -- Serialize writes and compare revisions. Membership and company are
  -- resolved on the server, never from an uploaded workbook.
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select config,revision into s,rev from agronova_private.finance_setup where company_id=p_company;
  if p_action='setup' then
    if access_role<>'admin' then raise exception 'access_denied'; end if;
    if (p_data->>'version')::int is distinct from coalesce(rev,0) then raise exception 'stale'; end if;
    perform agronova_private.finance_validate(p_data->'setup',s);
    insert into agronova_private.finance_setup(company_id,config,revision,updated_by)
      values(p_company,p_data->'setup',coalesce(rev,0)+1,actor)
      on conflict(company_id) do update set config=excluded.config,revision=excluded.revision,
        updated_by=actor,updated_at=now();
    return jsonb_build_object('version',coalesce(rev,0)+1);
  end if;
  if s is null then raise exception 'missing_setup'; end if;
  if p_action='post' then
    if access_role<>'admin' then raise exception 'access_denied'; end if;
    update agronova_private.finance_journals set status='final',posted_at=now(),posted_by=actor,
      updated_at=now(),updated_by=actor,version=version+1
      where company_id=p_company and id=(p_data->>'id')::bigint and status='draft'
        and version=(p_data->>'version')::int returning id into result_id;
    if not found then raise exception 'stale'; end if;
    return jsonb_build_object('id',result_id);
  end if;
  if p_action is distinct from 'save' then raise exception 'unknown_action'; end if;
  doc:=p_data->'document'; src:=doc->>'source'; kind:=doc->>'kind';
  ref:=btrim(doc->>'ref'); unit:=doc->>'unit';
  occurrences:=coalesce((p_data->>'count')::int,1);
  period:=coalesce((p_data->>'months')::int,1);
  finalise:=coalesce((p_data->>'final')::boolean,false);
  if finalise and access_role<>'admin' then raise exception 'access_denied'; end if;
  if (occurrences not between 1 and 60 or period not in (1,3,12)
    or (occurrences>1 and (src<>'GL' or kind<>'recurring' or finalise or p_data->>'id' is not null))
    or (kind='recurring' and occurrences=1 and p_data->>'id' is null))
    then raise exception 'invalid_schedule'; end if;
  if not coalesce(jsonb_typeof(doc)='object' and length(doc::text)<=200000
     and (case src when 'GL' then kind in ('manual','recurring')
        when 'AR' then kind in ('invoice','receipt','credit')
        when 'AP' then kind in ('bill','payment','credit')
        when 'FA' then kind in ('acquisition','depreciation','disposal')
        when 'CM' then kind in ('deposit','withdrawal','transfer') else false end)
     and length(ref) between 1 and 100 and length(btrim(doc->>'description')) between 1 and 400
     and length(btrim(doc->>'party')) between (case when src='GL' then 0 else 1 end) and 160
     and (doc->>'day') ~ '^[1-9][0-9]{3}-[0-9]{2}-[0-9]{2}$'
     and (s->'units') ? unit and jsonb_array_length(doc->'lines') between 2 and 200,false)
     or exists(select from unnest(array['source','kind','ref','description','party','day','unit']) a
            where jsonb_typeof(doc->a) is distinct from 'string')
     then raise exception 'invalid_header'; end if;
  d:=(doc->>'day')::date;
  for line in select value from jsonb_array_elements(doc->'lines') loop
    codes:=line->'codes';
    if not coalesce(jsonb_array_length(codes)=7 and codes->>0 = s->'units'->unit->>1
      and jsonb_typeof(line->'dr')='string' and jsonb_typeof(line->'cr')='string'
      and (line->>'dr')~'^(0|[1-9][0-9]{0,14})$' and (line->>'cr')~'^(0|[1-9][0-9]{0,14})$'
      and ((line->>'dr'='0')<>(line->>'cr'='0'))
      and jsonb_typeof(line->'note')='string' and length(line->>'note')<=250,false)
      then raise exception 'invalid_line'; end if;
    for seg in 0..6 loop
      if (jsonb_typeof(codes->seg)='string' and (s->'values'->(seg::text)) ? (codes->>seg)) is not true
        then raise exception 'unknown_segment'; end if;
    end loop;
    debit:=debit+(line->>'dr')::numeric; credit:=credit+(line->>'cr')::numeric;
  end loop;
  if debit<>credit or debit=0 then raise exception 'unbalanced'; end if;
  doc:=(doc-'series'-'occurrence'-'months'-'count')||jsonb_build_object('ref',ref);
  if p_data->>'id' is not null then
    select document into old_doc from agronova_private.finance_journals
      where company_id=p_company and id=(p_data->>'id')::bigint and version=(p_data->>'version')::int
        and status='draft' and document->>'source'=src and document->>'kind'=kind;
    if not found then raise exception 'stale'; end if;
    if kind='recurring' then
      if old_doc->>'day'<>doc->>'day' or old_doc->>'ref'<>ref then raise exception 'invalid_schedule'; end if;
      doc:=doc||jsonb_build_object('series',old_doc->'series','occurrence',old_doc->'occurrence',
          'months',old_doc->'months','count',old_doc->'count');
    end if;
    update agronova_private.finance_journals set document=doc,updated_at=now(),updated_by=actor,version=version+1,
      posted_by=case when finalise then actor end, posted_at=case when finalise then now() end,
      status=case when finalise then 'final' else 'draft' end
      where company_id=p_company and id=(p_data->>'id')::bigint returning id into result_id;
  else
    series:=gen_random_uuid();
    for j in 1..occurrences loop
      if occurrences>1 then
        doc:=doc||jsonb_build_object('ref',ref||'/'||j,'series',series,'occurrence',j,
          'months',period,'count',occurrences,'day',(d+make_interval(months=>(j-1)*period))::date);
      end if;
      insert into agronova_private.finance_journals(company_id,document,status,created_by,updated_by,posted_by,posted_at)
        values(p_company,doc,case when finalise then 'final' else 'draft' end,actor,actor,
          case when finalise then actor end,case when finalise then now() end)
        returning id into result_id;
    end loop;
  end if;
  return jsonb_build_object('id',result_id,'count',occurrences);
exception when unique_violation then raise exception 'duplicate_reference';
end $$;
revoke all on function public.finance_workspace(uuid,text,jsonb) from public, anon;
grant execute on function public.finance_workspace(uuid,text,jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;
