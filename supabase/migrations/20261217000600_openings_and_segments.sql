begin;

-- A calendar starts independently for each company and source. Preserve the
-- earliest existing month on installations that already have openings.
alter table agronova_private.finance_periods add column is_first boolean not null default false;
update agronova_private.finance_periods p set is_first=true
from (select company_id,module,min(month_start) as first_month
      from agronova_private.finance_periods group by company_id,module) f
where p.company_id=f.company_id and p.module=f.module and p.month_start=f.first_month;
create unique index finance_first_period on agronova_private.finance_periods(company_id,module)
  where is_first;

create or replace function public.finance_periods(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); access_role text; result jsonb; selected_day date; first_day date;
  selected_module text:=p_data->>'module'; item jsonb; n int:=0;
  initial boolean:=coalesce(p_data->'first'='true'::jsonb,false);
begin
  select role into access_role from public.employees
    where company_id=p_company and user_id=actor and active;
  if actor is null or access_role is null or access_role not in ('admin','manager')
    then raise exception 'access_denied'; end if;
  if p_action='period_overview' then
    selected_module:=null;
  elsif p_action in ('period_list','period_open','period_import') then
    if p_action='period_list' and selected_module is null then selected_module:='GL'; end if;
    if selected_module is null or selected_module not in ('GL','AR','AP','FA','CM')
      then raise exception 'invalid_module'; end if;
  else raise exception 'unknown_action';
  end if;

  if p_action in ('period_open','period_import') then
    if access_role<>'admin' then raise exception 'access_denied'; end if;
    if (p_data->>'month' ~ '^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])$') is not true
      then raise exception 'invalid_period'; end if;
    selected_day:=((p_data->>'month')||'-01')::date;
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
    if not exists(select from agronova_private.finance_setup where company_id=p_company)
      then raise exception 'missing_setup'; end if;
    select month_start into first_day from agronova_private.finance_periods
      where company_id=p_company and module=selected_module and is_first;
    if p_action='period_import' then
      if first_day is distinct from selected_day then raise exception 'opening_month'; end if;
      if (jsonb_typeof(p_data->'entries')='array' and jsonb_array_length(p_data->'entries') between 1 and 100
          and length(p_data::text)<=3000000) is not true then raise exception 'invalid_opening'; end if;
      for item in select value from jsonb_array_elements(p_data->'entries') loop
        if (item->>'source'=selected_module and item->>'kind'='opening'
            and item->>'day'=to_char(first_day,'YYYY-MM-DD')) is not true
          then raise exception 'opening_month'; end if;
        perform public.finance_workspace(p_company,'save',jsonb_build_object('document',item,'final',false));
        n:=n+1;
      end loop;
      return jsonb_build_object('count',n);
    end if;
    if first_day is null and not initial then raise exception 'first_required'; end if;
    if first_day is not null and initial then raise exception 'first_exists'; end if;
    if selected_day<first_day then raise exception 'before_first'; end if;
    insert into agronova_private.finance_periods(company_id,module,month_start,opened_by,is_first)
    values(p_company,selected_module,selected_day,actor,initial) on conflict do nothing;
    if not found then raise exception 'already_open'; end if;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'module',p.module,'month',to_char(p.month_start,'YYYY-MM'),'opened_at',p.opened_at,'first',p.is_first)
    order by p.month_start desc,p.module),'[]'::jsonb) into result
  from agronova_private.finance_periods p
  where p.company_id=p_company and (selected_module is null or p.module=selected_module);
  return result;
end $$;

create or replace function agronova_private.finance_validate(s jsonb, previous jsonb)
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
      where dict->old.key is distinct from old.value
        and (dict ? old.key or (seg=7 and (s#>'{values,0}') ? (old.value->>1))))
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

create or replace function agronova_private.finance_check_hierarchy()
returns trigger language plpgsql set search_path = '' as $$
declare
  tree jsonb := new.config->'hierarchy';
  previous jsonb; prior jsonb;
  locked boolean; disabled jsonb:=coalesce(new.config->'disabled','{}'::jsonb);
  segment int;
  nodes jsonb;
  details jsonb;
  code text;
  node jsonb;
  ancestor text;
  path text[];
begin
  -- The same rule is checked twice. A first journal or AP dependency may
  -- have appeared after draft approval and before activation.
  if tg_table_name='finance_drafts' then
    select config into prior from agronova_private.finance_setup where company_id=new.company_id;
  elsif tg_op='UPDATE' then prior:=old.config; end if;
  previous:=prior->'hierarchy';
  locked:=exists(select from agronova_private.finance_journals where company_id=new.company_id);
  if jsonb_typeof(disabled)<>'object' or exists (
    select from jsonb_each(disabled) d
    where d.key !~ '^[0-6]:[0-9]+$' or d.value<>'true'::jsonb
      or (tree->left(d.key,1) ? substr(d.key,3)) is not true
  ) then raise exception 'invalid_disabled'; end if;
  if prior is not null and locked and exists(
    select from jsonb_each(prior->'values') v,lateral jsonb_object_keys(v.value) k(code)
      where not (new.config->'values'->v.key ? k.code)
  ) then raise exception 'deletion_locked'; end if;
  if prior is not null and not locked then
    if exists(select from agronova_private.ap_suppliers s where s.company_id=new.company_id
         and not ((new.config#>'{values,2}') ? (s.profile->>'liability')))
       or exists(select from agronova_private.ap_invoices i,
         lateral jsonb_array_elements(i.accounting->'lines') l,
         lateral generate_series(0,6) n where i.company_id=new.company_id
           and not ((new.config->'values'->(n::text)) ? (l->'codes'->>n)))
      then raise exception 'segment_in_use'; end if;
  end if;
  if tree is null then
    if previous is not null then raise exception 'setup_locked'; end if;
    return new; -- older flat workbooks
  end if;
  if jsonb_typeof(tree) is distinct from 'object' then raise exception 'invalid_hierarchy'; end if;
  if (select count(*) from jsonb_object_keys(tree)) <> 7 then raise exception 'invalid_hierarchy'; end if;

  for segment in 0..6 loop
    nodes := tree->(segment::text);
    details := new.config->'values'->(segment::text);
    if jsonb_typeof(nodes) is distinct from 'object' then raise exception 'invalid_hierarchy'; end if;
    if locked and exists(select from jsonb_object_keys(previous->(segment::text)) k(code)
         where not (nodes ? k.code)) then raise exception 'deletion_locked'; end if;
    -- Only detach an assigned link before the first journal when the parent
    -- itself is being removed. Retained codes keep their metadata.
    if exists (
      select from jsonb_each(previous->(segment::text)) p
      where nodes ? p.key and (
        (nodes->p.key)-'parent' is distinct from p.value-'parent'
        or (p.value->>'parent'<>'' and nodes ? (p.value->>'parent') and nodes->p.key is distinct from p.value))
    ) then raise exception 'setup_locked'; end if;

    if exists(select from jsonb_object_keys(details) d(k)
              where nodes->d.k->>'type' is distinct from 'Detail')
      then raise exception 'invalid_hierarchy'; end if;
    for code, node in select * from jsonb_each(nodes) loop
      if (code ~ '^[0-9]+$' and length(code) = (new.config->'widths'->>segment)::int
          and jsonb_typeof(node) = 'object'
          and jsonb_typeof(node->'name') = 'string'
          and length(btrim(node->>'name')) between 1 and 250
          and jsonb_typeof(node->'parent') = 'string'
          and node->>'type' in ('Parent','Detail')
          and ((node->>'type' = 'Detail') = (details ? code))
          and (segment = 0 or node->>'type' = 'Parent'
               or details->code = jsonb_build_array(node->'name',node->'account'))
          and (case when segment = 2
                    then node->>'account' in ('Asset','Liability','Equity','Revenue','Expense')
                    else node->>'account' = '' end)
      ) is not true then raise exception 'invalid_hierarchy'; end if;

      ancestor := node->>'parent';
      if ancestor<>'' and disabled ? (segment::text||':'||ancestor)
        and previous->(segment::text)->code->>'parent' is distinct from ancestor
        then raise exception 'disabled_segment'; end if;
      path := array[code];
      while ancestor <> '' loop
        if ancestor = any(path) or cardinality(path) >= 64
           or nodes->ancestor->>'type' is distinct from 'Parent'
           or nodes->ancestor->>'account' is distinct from node->>'account'
          then raise exception 'invalid_hierarchy'; end if;
        path := array_append(path,ancestor);
        ancestor := nodes->ancestor->>'parent';
      end loop;
    end loop;
  end loop;
  return new;
end $$;

create or replace function public.finance_draft(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  uid_ uuid:=auth.uid();
  d agronova_private.finance_drafts%rowtype;
  current_setup jsonb;
  v int;
  result jsonb;
begin
  if uid_ is null or not exists (
    select from public.employees where user_id=uid_ and company_id=p_company
      and active and role='admin'
  ) then raise exception 'access_denied'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select * into d from agronova_private.finance_drafts
    where actor=uid_ and company_id=p_company;
  select config,revision into current_setup,v from agronova_private.finance_setup
    where company_id=p_company;
  v:=coalesce(v,0);
  if p_action='draft_load' then
    return jsonb_build_object('has_journals',exists(select from agronova_private.finance_journals where company_id=p_company),
      'revision',coalesce(d.revision,0),'base',coalesce(d.base_version,v),
      'state',d.state,'draft',d.body,'approved',d.config,'updated_at',d.updated_at,'version',v);
  end if;
  if (p_data->>'revision')::int is distinct from coalesce(d.revision,0)
    or (p_data->>'base')::int is distinct from v then raise exception 'stale'; end if;
  if p_action='draft_save' then
    if (jsonb_typeof(p_data->'draft')='object' and length((p_data->'draft')::text)<=6000000)
      is not true then raise exception 'invalid_draft'; end if;
    insert into agronova_private.finance_drafts(company_id,actor,revision,base_version,state,body)
      values(p_company,uid_,coalesce(d.revision,0)+1,v,'draft',p_data->'draft')
      on conflict(company_id,actor) do update set revision=excluded.revision,base_version=v,
        state='draft',body=excluded.body,config=null,approved_at=null,updated_at=now()
      returning * into d;
  elsif p_action='draft_approve' then
    if d.state is distinct from 'draft' or d.base_version<>v
      or d.body is distinct from p_data->'draft'
      then raise exception 'stale'; end if;
    if jsonb_typeof(p_data#>'{setup,hierarchy}') is distinct from 'object'
      then raise exception 'invalid_hierarchy'; end if;
    perform agronova_private.finance_validate(p_data->'setup',current_setup);
    -- check_draft_hierarchy also checks removals against the active setup.
    update agronova_private.finance_drafts set revision=d.revision+1,state='approved',
      config=p_data->'setup',approved_at=now(),updated_at=now()
      where company_id=p_company and actor=uid_ returning * into d;
  elsif p_action='draft_activate' then
    if d.state is distinct from 'approved' or d.base_version<>v or d.config is null
      or p_data ? 'setup' or p_data ? 'draft' then raise exception 'approval_required'; end if;
    update agronova_private.finance_drafts set state='activating'
      where company_id=p_company and actor=uid_;
    result:=public.finance_workspace(p_company,'setup',jsonb_build_object('version',v,'setup',d.config));
    update agronova_private.finance_drafts set revision=d.revision+1,state='active',base_version=v+1,
      config=null,body=null,updated_at=now()
      where company_id=p_company and actor=uid_ returning * into d;
    return result||jsonb_build_object('revision',d.revision,'state',d.state);
  else raise exception 'unknown_action'; end if;
  return jsonb_build_object('revision',d.revision,'state',d.state,'updated_at',d.updated_at);
end $$;

create or replace function public.finance_workspace(p_company uuid,p_action text,p_data jsonb default '{}')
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
     and (case when kind='opening' then src in ('GL','AR','AP','FA','CM') else
       case src when 'GL' then kind in ('manual','recurring')
        when 'AR' then kind in ('invoice','receipt','credit')
        when 'AP' then kind in ('bill','payment','credit')
        when 'FA' then kind in ('acquisition','depreciation','disposal')
        when 'CM' then kind in ('deposit','withdrawal','transfer') else false end end)
     and length(ref) between 1 and 100 and length(btrim(doc->>'description')) between 1 and 400
     and length(btrim(doc->>'party')) between (case when src='GL' then 0 else 1 end) and 160
     and (doc->>'day') ~ '^[1-9][0-9]{3}-[0-9]{2}-[0-9]{2}$'
     and (s->'units') ? unit and jsonb_array_length(doc->'lines') between 2 and 200,false)
     or exists(select from unnest(array['source','kind','ref','description','party','day','unit']) a
            where jsonb_typeof(doc->a) is distinct from 'string')
     then raise exception 'invalid_header'; end if;
  d:=(doc->>'day')::date;
  if kind='opening' then
    if access_role<>'admin' then raise exception 'access_denied'; end if;
    if finalise or not exists(select from agronova_private.finance_periods p
        where p.company_id=p_company and p.module=src and p.is_first and p.month_start=d)
      then raise exception 'opening_month'; end if;
  end if;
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

-- Keep history readable and searchable. Check current status on writes,
-- including a draft posted later by another user from the GL register.
create function agronova_private.finance_check_enabled() returns trigger
language plpgsql set search_path='' as $$
declare off_codes jsonb; entries jsonb;
begin
  select config->'disabled' into off_codes from agronova_private.finance_setup where company_id=new.company_id;
  if off_codes is null or off_codes='{}'::jsonb then return new; end if;
  if tg_table_name='ap_suppliers' then
    if off_codes ? ('2:'||(new.profile->>'liability')) then raise exception 'disabled_segment'; end if;
    return new;
  elsif tg_table_name='ap_invoices' then
    if new.state='draft' and tg_op='UPDATE' and old.state='submitted' then return new; end if;
    if off_codes ? ('2:'||(new.body->>'taxAccount')) then raise exception 'disabled_segment'; end if;
    entries:=new.accounting->'lines';
  else
    entries:=new.document->'lines';
  end if;
  if exists(select from jsonb_array_elements(entries) l,
     lateral jsonb_array_elements_text(l->'codes') with ordinality seg(code,pos)
     where off_codes ? ((seg.pos-1)::text||':'||seg.code))
    then raise exception 'disabled_segment'; end if;
  return new;
end $$;
revoke all on function agronova_private.finance_check_enabled() from public,anon,authenticated;
create trigger finance_enabled before insert or update on agronova_private.finance_journals
  for each row execute function agronova_private.finance_check_enabled();
create trigger finance_enabled before insert or update on agronova_private.ap_suppliers
  for each row execute function agronova_private.finance_check_enabled();
create trigger finance_enabled before insert or update on agronova_private.ap_invoices
  for each row execute function agronova_private.finance_check_enabled();

notify pgrst,'reload schema';
commit;
