-- Independent task baselines. Existing tasks retain their calendar, dates and actuals.
begin;
set local lock_timeout='4s';
set local statement_timeout='30s';
set local search_path=pg_catalog,agronova_private,pg_temp;

alter table agronova_private.wbs_nodes
  add column plan_method text not null default 'time' check(plan_method in ('time','quantity','milestone')),
  add column plan_entries jsonb not null default '[]',
  add column stage_line_id uuid,
  add foreign key(company_id,project_id,stage_line_id)
    references agronova_private.contract_lines(company_id,project_id,id),
  add check(stage_line_id is null or (kind='task' and method='devices' and line_id is null));

-- Entries are increments due on a calendar date. Never infer an actual event
-- from a scheduled date. Validate exact decimal totals even for API clients.
create function agronova_private.project_valid_schedule(
  mode_ text, entries jsonb, measure text, target_ numeric, start_ date, end_ date
) returns boolean language plpgsql immutable set search_path='' as $$
declare
  entry jsonb; d date; prev date; v numeric; total numeric:=0;
  label_ text; labels text[]:='{}';
begin
  if mode_='time' then return entries='[]'::jsonb; end if;
  if measure is null or jsonb_typeof(entries) is distinct from 'array' then return false; end if;
  if jsonb_array_length(entries) not between 1 and 366 then return false; end if;
  if mode_='quantity' and measure in ('manual','milestone') then return false; end if;
  for entry in select value from jsonb_array_elements(entries) loop
    if (jsonb_typeof(entry)='object' and entry->>'day' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
        and entry->>'value' ~ '^[0-9]{1,12}(\.[0-9]{1,6})?$') is not true then return false; end if;
    d:=(entry->>'day')::date;
    v:=(entry->>'value')::numeric;
    if d not between start_ and end_ or d<prev or v<=0 then return false; end if;
    if mode_='milestone' then
      label_:=lower(btrim(entry->>'name'));
      if (jsonb_typeof(entry->'name')='string' and length(label_) between 1 and 80
          and not label_=any(labels)) is not true then return false; end if;
      labels:=array_append(labels,label_);
    elsif d=prev or (measure='devices' and v<>trunc(v)) then return false;
    end if;
    total:=total+v;
    prev:=d;
  end loop;
  return total=case when mode_='quantity' then target_ else 100 end;
exception when invalid_datetime_format or datetime_field_overflow or numeric_value_out_of_range then
  return false;
end $$;

alter table agronova_private.wbs_nodes add constraint valid_project_schedule
  check (agronova_private.project_valid_schedule(plan_method,plan_entries,method,target,start_date,end_date) is true);

create function agronova_private.project_task_planned(n agronova_private.wbs_nodes,d date)
returns numeric language sql stable set search_path='' as $$
  select case when n.plan_method='time' then
    agronova_private.project_planned(n.start_date,n.end_date,d,n.calendar)
  else (select coalesce(sum((item->>'value')::numeric),0) *
     100 / (case when n.plan_method='quantity' then n.target else 100 end)
    from jsonb_array_elements(n.plan_entries) item where (item->>'day')::date<=d) end
$$;

-- Feature negotiation keeps older clients from silently resetting schedules.
alter function agronova_private.project_load(uuid,uuid,date) rename to project_load_before_planning;
create function agronova_private.project_load(c uuid,p uuid,as_of date)
returns jsonb language sql stable set search_path='' as $$
  select agronova_private.project_load_before_planning(c,p,as_of)||jsonb_build_object(
    'planning_version',1,'ppm_available',to_regprocedure('public.projects_ppm(uuid,text,jsonb)') is not null)
$$;

create or replace function agronova_private.project_save_node(p agronova_private.projects, b jsonb, prior agronova_private.wbs_nodes)
returns agronova_private.wbs_nodes language plpgsql set search_path='' as $$
declare
  n agronova_private.wbs_nodes;
  mode_ text:=coalesce(b->>'plan_method','time');
  entries jsonb:=coalesce(b->'plan_entries','[]');
  stage_ uuid;
  parent uuid:=nullif(b->>'parent_id','')::uuid; line_ uuid:=nullif(b->>'line_id','')::uuid;
  owner_ uuid:=(b->>'owner_id')::uuid; method_ text; target_ numeric; marks jsonb:='[]';
  first_day date:=(b->>'start_date')::date; last_day date:=(b->>'end_date')::date;
begin
  if (prior.plan_method in ('quantity','milestone') and not (b ? 'plan_method'))
      or (prior.stage_line_id is not null and not (b ? 'device_role')) then
    raise exception 'project_plan_version';
  end if;
  if not exists(select from public.employees where company_id=p.company_id and id=owner_ and active and role<>'viewer')
    then raise exception 'project_employee'; end if;
  if (first_day>=p.start_date and last_day<=p.end_date and first_day<=last_day) is not true
    then raise exception 'project_date'; end if;
  if parent is not null and (not exists(select from agronova_private.wbs_nodes where company_id=p.company_id
      and project_id=p.id and id=parent and kind<>'task') or exists(
      with recursive ancestors(id,parent_id) as (
        select id,parent_id from agronova_private.wbs_nodes where company_id=p.company_id and project_id=p.id and id=parent
        union select x.id,x.parent_id from agronova_private.wbs_nodes x join ancestors a on a.parent_id=x.id
          where x.company_id=p.company_id and x.project_id=p.id
      ) select from ancestors where id=prior.id))
    then raise exception 'project_cycle'; end if;
  if b->>'kind'='task' then
    if exists(select from agronova_private.wbs_nodes where company_id=p.company_id and parent_id=prior.id)
      then raise exception 'project_cycle'; end if;
    if line_ is not null and not exists(select from agronova_private.contract_lines where company_id=p.company_id
        and project_id=p.id and id=line_) then raise exception 'project_contract'; end if;
    method_:=b->>'method';
    target_:=case when method_ in ('milestone','manual') then 100 else (b->>'target')::numeric end;
    if method_='devices' and (line_ is null or target_<>trunc(target_)) then raise exception 'project_device'; end if;
    -- Stage tasks reference the same line for device selection, but carry
    -- no commercial line_id. Only a delivery can feed the billing rules.
    if b->>'device_role'='stage' then
      if method_ is distinct from 'devices' or not exists (
        select from agronova_private.contract_lines l where l.company_id=p.company_id
          and l.id=line_ and target_<=l.quantity) then raise exception 'project_stage'; end if;
      stage_:=line_;
      line_:=null;
    elsif coalesce(b->>'device_role','delivery')<>'delivery' then raise exception 'project_stage';
    end if;
    if method_='milestone' then
      marks:=b->'milestones';
      if (jsonb_typeof(marks)='array' and (select count(*)=count(distinct lower(btrim(m->>'code')))
          and bool_and(length(btrim(m->>'code')) between 1 and 50 and (m->>'weight')::numeric>0
            and scale((m->>'weight')::numeric)<=6 and (m->>'weight') is not null)
          and sum((m->>'weight')::numeric)=100 from jsonb_array_elements(marks) m)) is not true
        then raise exception 'project_weights'; end if;
      select jsonb_agg(jsonb_build_object('code',btrim(m->>'code'),'weight',(m->>'weight')::numeric))
        into marks from jsonb_array_elements(marks) m;
    end if;
  elsif line_ is not null then raise exception 'project_contract'; end if;
  if mode_ not in ('time','quantity','milestone') or agronova_private.project_valid_schedule(
      mode_,entries,method_,target_,first_day,last_day) is not true then
    raise exception 'project_schedule';
  end if;
  insert into agronova_private.wbs_nodes(id,company_id,project_id,parent_id,line_id,kind,name,owner_id,weight,
      start_date,end_date,method,target,calendar,milestones,plan_method,plan_entries,stage_line_id)
    values(coalesce(prior.id,gen_random_uuid()),p.company_id,p.id,parent,line_,b->>'kind',btrim(b->>'name'),owner_,
      (b->>'weight')::numeric,first_day,last_day,method_,target_,coalesce(b->>'calendar','daily'),marks,mode_,entries,stage_)
    on conflict(id) do update set parent_id=excluded.parent_id,line_id=excluded.line_id,kind=excluded.kind,name=excluded.name,
      owner_id=excluded.owner_id,weight=excluded.weight,start_date=excluded.start_date,end_date=excluded.end_date,
      method=excluded.method,target=excluded.target,calendar=excluded.calendar,milestones=excluded.milestones,
        plan_method=excluded.plan_method,plan_entries=excluded.plan_entries,stage_line_id=excluded.stage_line_id,
        version=prior.version+1
    where prior.id is not null and agronova_private.wbs_nodes.company_id=p.company_id and agronova_private.wbs_nodes.project_id=p.id
    returning * into strict n;
  return n;
end $$;

create or replace function agronova_private.project_check_plan(p agronova_private.projects)
returns void language plpgsql set search_path='' as $$
begin
  if not exists(select from agronova_private.wbs_nodes where company_id=p.company_id and project_id=p.id)
    or exists(select from agronova_private.wbs_nodes where company_id=p.company_id and project_id=p.id
        group by parent_id having sum(weight)<>100)
    or exists(select from agronova_private.wbs_nodes n where n.company_id=p.company_id and n.project_id=p.id and n.kind<>'task'
        and not exists(select from agronova_private.wbs_nodes ch where ch.company_id=p.company_id and ch.parent_id=n.id))
    then raise exception 'project_weights'; end if;
  if exists(select from agronova_private.wbs_nodes s join agronova_private.contract_lines l
      on l.company_id=s.company_id and l.id=s.stage_line_id
      where s.company_id=p.company_id and s.project_id=p.id and (s.target>l.quantity or not exists(
        select from agronova_private.wbs_nodes t where t.company_id=s.company_id
          and t.line_id=s.stage_line_id and t.method='devices'))) then raise exception 'project_stage'; end if;
  if exists(select from agronova_private.wbs_nodes n join agronova_private.contract_lines l
      on n.company_id=l.company_id and n.line_id=l.id
      where n.company_id=p.company_id and n.project_id=p.id group by l.id
      having count(distinct n.method)<>1 or
        (min(n.method) in ('quantity','devices','hours','days') and sum(n.target)<>l.quantity))
    then raise exception 'project_quantity'; end if;
  if exists(select from agronova_private.project_contracts k
      where k.company_id=p.company_id and k.project_id=p.id and (
        k.total is distinct from (select sum(amount) from agronova_private.contract_lines l
          where l.company_id=p.company_id and l.contract_id=k.contract_id)
        or k.total is distinct from (select sum(amount) from agronova_private.performance_obligations o
          where o.company_id=p.company_id and o.contract_id=k.contract_id)))
    or exists(select from agronova_private.performance_obligations o
      where o.company_id=p.company_id and o.project_id=p.id and o.amount is distinct from
        (select coalesce(sum(amount),0) from agronova_private.line_allocations a where a.company_id=o.company_id and a.obligation_id=o.id))
    then raise exception 'project_total'; end if;
  if exists(select from agronova_private.project_contracts k join agronova_private.ar_customers a
      on k.company_id=a.company_id and k.customer_id=a.id where k.company_id=p.company_id and k.project_id=p.id
      and (a.profile->>'unit'<>p.unit or a.profile->>'active'<>'true' or not exists(
        select from jsonb_array_elements(a.profile->'sites') s where s->>'name'=k.site)))
    then raise exception 'project_customer'; end if;
end $$;

create or replace function agronova_private.project_new_event(p agronova_private.projects, actor uuid, b jsonb)
returns agronova_private.progress_events language plpgsql set search_path='' as $$
declare
  n agronova_private.wbs_nodes; e agronova_private.progress_events;
  l agronova_private.contract_lines; q numeric; u uuid[]:='{}'; day_ date:=(b->>'day')::date;
  event_kind text:=b->>'kind'; original uuid:=nullif(b->>'correction_of','')::uuid;
  proof uuid:=nullif(b->>'document_id','')::uuid; mark text; period_ text;
begin
  if day_ is null or day_<p.cutover then raise exception 'project_cutover'; end if;
  if (event_kind in ('signed','execute','accept') and length(btrim(b->>'reference')) between 1 and 100
      and length(btrim(b->>'evidence')) between 1 and 1000) is not true then raise exception 'project_event'; end if;
  if original is not null and (event_kind='signed' or coalesce(length(btrim(b->>'reason')),0)=0
    or not exists(select from agronova_private.progress_events x where x.company_id=p.company_id and x.project_id=p.id
      and x.id=original and x.kind=event_kind and x.state='approved' and x.correction_of is null))
    then raise exception 'project_correction'; end if;
  if event_kind='signed' then
    select * into l from agronova_private.contract_lines where company_id=p.company_id and project_id=p.id
      and id=(b->>'line_id')::uuid;
    if not found then raise exception 'project_contract'; end if;
    q:=1;
  else
    select * into n from agronova_private.wbs_nodes where company_id=p.company_id and project_id=p.id
      and id=(b->>'node_id')::uuid and kind='task';
    if not found then raise exception 'project_event'; end if;
    if n.line_id is not null or n.stage_line_id is not null then
      select * into strict l from agronova_private.contract_lines where company_id=p.company_id and project_id=p.id and id=coalesce(n.line_id,n.stage_line_id);
    end if;
    if n.method='devices' then
      select array_agg(value::uuid order by value::uuid) into u from jsonb_array_elements_text(b->'unit_ids');
      q:=cardinality(u);
      if q is null or q<>(select count(*) from agronova_private.install_pivots x where x.company_id=p.company_id
        and x.contract_id=l.contract_id and x.id=any(u)) then raise exception 'project_device'; end if;
    elsif n.method='milestone' then
      mark:=btrim(b->>'milestone');
      select (m->>'weight')::numeric into q from jsonb_array_elements(n.milestones) m where m->>'code'=mark;
      if not found then raise exception 'project_event'; end if;
    else
      q:=(b->>'quantity')::numeric;
      if n.method='timeline' then
        period_:=btrim(b->>'period');
        if (length(period_) between 1 and 60) is not true then raise exception 'project_event'; end if;
      end if;
    end if;
    if (q>0 and q<=n.target and scale(q)<=6) is not true then raise exception 'project_quantity'; end if;
  end if;
  if proof is not null and (not exists(select from agronova_private.install_documents d
      where d.company_id=p.company_id and d.contract_id=l.contract_id and d.id=proof)
      or cardinality(u)<>(select count(*) from agronova_private.install_document_pivots x
        where x.company_id=p.company_id and x.contract_id=l.contract_id and x.document_id=proof and x.pivot_id=any(u)))
    then raise exception 'project_device'; end if;
  insert into agronova_private.progress_events(company_id,project_id,contract_id,line_id,node_id,kind,day,quantity,
      reference,evidence,document_id,unit_ids,milestone,period,correction_of,reason,created_by)
    values(p.company_id,p.id,l.contract_id,case when n.stage_line_id is null then l.id end,n.id,event_kind,day_,q,btrim(b->>'reference'),btrim(b->>'evidence'),
      proof,u,mark,period_,original,btrim(b->>'reason'),actor) returning * into e;
  return e;
end $$;

create or replace function agronova_private.project_approve_event(e agronova_private.progress_events, actor uuid)
returns agronova_private.progress_events language plpgsql set search_path='' as $$
declare
  n agronova_private.wbs_nodes;
  original agronova_private.progress_events;
  done_ numeric; accepted numeric; effective numeric; revoked numeric;
  multiplier smallint:=case when e.correction_of is null then 1 else -1 end;
  previous_qty numeric; installed_count int;
begin
  if e.kind='signed' then
    if e.correction_of is not null then raise exception 'project_correction'; end if;
    effective:=1;
  else
    select * into strict n from agronova_private.wbs_nodes where company_id=e.company_id
      and project_id=e.project_id and id=e.node_id and kind='task';
    if exists(select from agronova_private.progress_events x where x.company_id=e.company_id
      and x.node_id=n.id and x.state='approved' and x.day>e.day) then raise exception 'project_date'; end if;
    select coalesce(sum(delta) filter(where kind='execute'),0),coalesce(sum(delta) filter(where kind='accept'),0)
      into done_,accepted from agronova_private.progress_events
      where company_id=e.company_id and node_id=n.id and state='approved';

    effective:=multiplier*e.quantity;
    if multiplier=-1 then
      select * into original from agronova_private.progress_events x
        where x.company_id=e.company_id and x.project_id=e.project_id and x.id=e.correction_of
          and x.state='approved' and x.kind=e.kind and x.node_id=n.id and x.correction_of is null
          and x.day<=e.day and x.milestone is not distinct from e.milestone and x.period is not distinct from e.period;
      if not found or not (original.unit_ids @> e.unit_ids) then raise exception 'project_correction'; end if;
      select coalesce(sum(quantity),0) into revoked from agronova_private.progress_events x
        where x.company_id=e.company_id and x.correction_of=original.id and x.state='approved';
      if revoked+e.quantity>original.delta or exists(select from agronova_private.progress_events x
        where x.company_id=e.company_id and x.correction_of=original.id and x.state='approved'
          and x.unit_ids && e.unit_ids) then raise exception 'project_correction'; end if;
    elsif n.method='manual' then
      -- Manual input is cumulative. Store the actual incremental effect too.
      effective:=e.quantity-case when e.kind='execute' then done_ else accepted end;
      if effective<=0 then raise exception 'project_correction'; end if;
    end if;

    if n.method='devices' then
      if multiplier=1 then
        perform 1 from agronova_private.install_pivots u where u.company_id=e.company_id
          and u.contract_id=e.contract_id and u.id=any(e.unit_ids) order by u.id for share;
        select count(*) into installed_count from agronova_private.install_pivots u
          join agronova_private.projects p on p.company_id=u.company_id and p.id=e.project_id
          where u.company_id=e.company_id and u.contract_id=e.contract_id and u.id=any(e.unit_ids)
            and (n.stage_line_id is not null or (u.installed and u.installed_on between p.cutover and e.day));
        if installed_count<>cardinality(e.unit_ids) then raise exception 'project_device'; end if;
      end if;
      -- A registered device can go through several internal stages before
      -- installation. Each stage is unique per task. Commercial delivery and
      -- customer acceptance remain unique across the entire contract.
      if exists(
        select from unnest(e.unit_ids) ids(pivot)
        left join agronova_private.event_units u on u.company_id=e.company_id
          and u.contract_id=e.contract_id and u.pivot_id=ids.pivot
        left join agronova_private.progress_events x on x.company_id=u.company_id and x.id=u.event_id
          and (case when n.stage_line_id is null then x.line_id is not null else x.node_id=n.id end)
        group by ids.pivot
        having max(x.day)>e.day
          or coalesce(sum(u.effect) filter(where x.kind=e.kind),0)+multiplier not between 0 and 1
          or (e.kind='accept' and multiplier=1 and coalesce(sum(u.effect)
              filter(where x.kind='execute' and x.node_id=n.id),0)<>1)
          or (e.kind='execute' and multiplier=-1 and coalesce(sum(u.effect)
              filter(where x.kind='accept'),0)>0)
      ) then raise exception 'project_device'; end if;
      insert into agronova_private.event_units(company_id,project_id,event_id,contract_id,pivot_id,effect)
        select e.company_id,e.project_id,e.id,e.contract_id,pivot,multiplier from unnest(e.unit_ids) pivot;
    elsif n.method in ('milestone','timeline') then
      -- A partially corrected period still contains approved service.
      select coalesce(sum(x.delta) filter(where x.kind=e.kind),0) into previous_qty
        from agronova_private.progress_events x where x.company_id=e.company_id and x.node_id=n.id
        and x.state='approved' and x.milestone is not distinct from e.milestone and x.period is not distinct from e.period;
      if multiplier=1 and previous_qty>0 then raise exception 'project_duplicate'; end if;
      if (select coalesce(sum(case when x.kind='execute' then x.delta else -x.delta end),0)
        from agronova_private.progress_events x where x.company_id=e.company_id and x.node_id=n.id
          and x.state='approved' and x.milestone is not distinct from e.milestone and x.period is not distinct from e.period)
          +(case when e.kind='execute' then effective else -effective end) < 0
        then raise exception 'project_quantity'; end if;
    end if;
    if e.kind='execute' then done_:=done_+effective; else accepted:=accepted+effective; end if;
    if done_>n.target or accepted>done_ or accepted<0 or done_<0 then raise exception 'project_quantity'; end if;
  end if;

  update agronova_private.progress_events set state='approved',approved_at=clock_timestamp(),
      approved_by=actor,reviewed_by=actor,delta=effective,version=version+1
    where company_id=e.company_id and id=e.id and state='review' and version=e.version returning * into strict e;
  return e;
end $$;

create or replace function agronova_private.project_node_progress(c uuid,p uuid,node uuid,as_of date)
returns jsonb language plpgsql stable set search_path='' as $$
declare
  n agronova_private.wbs_nodes;
  k agronova_private.wbs_nodes;
  child jsonb; target_ numeric:=0; done_ numeric:=0; accepted numeric:=0; planned numeric:=0;
begin
  if node is not null then
    select * into strict n from agronova_private.wbs_nodes where company_id=c and project_id=p and id=node;
  end if;
  if n.kind='task' then
    select coalesce(sum(delta) filter(where kind='execute'),0),coalesce(sum(delta) filter(where kind='accept'),0)
      into done_,accepted from agronova_private.progress_events
      where company_id=c and node_id=node and day<=as_of and state='approved';
    return jsonb_build_object('executed_qty',done_,'accepted_qty',accepted,
      'executed_pct',100*done_/n.target,'accepted_pct',100*accepted/n.target,
      'planned_pct',agronova_private.project_task_planned(n,as_of),
      'planned_qty',case when n.plan_method='quantity' then
        (select coalesce(sum((item->>'value')::numeric),0) from jsonb_array_elements(n.plan_entries) item
         where (item->>'day')::date<=as_of) end);
  end if;
  for k in select * from agronova_private.wbs_nodes
    where company_id=c and project_id=p and parent_id is not distinct from node loop
    child:=agronova_private.project_node_progress(c,p,k.id,as_of);
    target_:=target_+k.weight;
    done_:=done_+k.weight*(child->>'executed_pct')::numeric;
    accepted:=accepted+k.weight*(child->>'accepted_pct')::numeric;
    planned:=planned+k.weight*(child->>'planned_pct')::numeric;
  end loop;
  if target_<>100 or done_ is null then
    return '{"executed_pct":null,"accepted_pct":null,"planned_pct":null,"reason":"project_weights"}';
  end if;
  return jsonb_build_object('executed_pct',done_/100,'accepted_pct',accepted/100,'planned_pct',planned/100);
end $$;

create or replace function agronova_private.project_line_progress(p_company uuid,p_line uuid,p_day date)
returns jsonb language sql stable set search_path='' as $$
  with tasks as (
    select min(method) method, sum(target) target,
      sum(target*agronova_private.project_task_planned(t,p_day)) planned
    from agronova_private.wbs_nodes t where company_id=p_company and line_id=p_line
  ), facts as (
    select coalesce(sum(delta) filter(where kind='execute'),0) done_,
      coalesce(sum(delta) filter(where kind='accept'),0) accepted,
      coalesce(bool_or(kind='signed'),false) signed,
      coalesce(jsonb_agg(id order by day,created_at,id),'[]') event_ids
    from agronova_private.progress_events
    where company_id=p_company and line_id=p_line and state='approved' and day<=p_day
  )
  select jsonb_build_object('executed_qty',done_,'accepted_qty',accepted,'target',target,
    'executed_pct',100*done_/target,'accepted_pct',100*accepted/target,'planned_pct',planned/target,
    'signed',signed,'event_ids',event_ids,'method',method)
  from tasks,facts
$$;

revoke all on function agronova_private.project_valid_schedule(text,jsonb,text,numeric,date,date),
  agronova_private.project_task_planned(agronova_private.wbs_nodes,date),
  agronova_private.project_load(uuid,uuid,date)
  from public,anon,authenticated,service_role;
commit;
