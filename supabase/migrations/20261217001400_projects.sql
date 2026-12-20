begin;

-- Keep historical contracts unchanged. A contract has zero or one project
-- association. No installation, invoice or opening balance is imported here.
create table agronova_private.projects (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references agronova_private.finance_setup(company_id),
  code text not null check (length(btrim(code)) between 1 and 50),
  name text not null check (length(btrim(name)) between 1 and 160),
  unit text not null, segment text not null,
  manager_id uuid not null, accountant_id uuid not null,
  start_date date not null, end_date date not null, cutover date not null,
  state text not null default 'draft' check (state in ('draft','active','paused')),
  version integer not null default 1, approved_by uuid, approved_at timestamptz,
  unique(company_id,id), check (cutover between start_date and end_date),
  foreign key (company_id,manager_id) references public.employees(company_id,id),
  foreign key (company_id,accountant_id) references public.employees(company_id,id),
  foreign key (company_id,approved_by) references public.employees(company_id,id)
);
create unique index project_code on agronova_private.projects(company_id,lower(code));

create table agronova_private.project_contracts (
  company_id uuid not null, project_id uuid not null, contract_id uuid not null,
  customer_id bigint not null, site text not null, total bigint not null check(total between 1 and 999999999999999),
  version integer not null default 1,
  primary key(company_id,contract_id), unique(company_id,project_id,contract_id),
  unique(company_id,project_id,contract_id,customer_id,site),
  foreign key(company_id,project_id) references agronova_private.projects(company_id,id),
  foreign key(company_id,contract_id) references public.contracts(company_id,id),
  foreign key(company_id,customer_id) references agronova_private.ar_customers(company_id,id)
);

create table agronova_private.performance_obligations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, contract_id uuid not null,
  code text not null check(length(btrim(code)) between 1 and 50),
  amount bigint not null default 0 check(amount>=0),
  unique(company_id,id), unique(company_id,project_id,contract_id,id),
  foreign key(company_id,project_id,contract_id)
    references agronova_private.project_contracts(company_id,project_id,contract_id)
);
create unique index project_obligation_code on agronova_private.performance_obligations(company_id,contract_id,lower(code));

create table agronova_private.contract_lines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, contract_id uuid not null,
  customer_id bigint not null, site text not null, obligation_id uuid not null,
  code text not null check(length(btrim(code)) between 1 and 50),
  name text not null check(length(btrim(name)) between 1 and 160),
  uom text not null check(length(btrim(uom)) between 1 and 50),
  quantity numeric not null check(quantity>0 and quantity<1e12 and scale(quantity)<=6),
  price bigint not null check(price>0), amount bigint not null check(amount between 1 and 999999999999999),
  start_date date not null, end_date date not null, version integer not null default 1,
  check(end_date>=start_date and amount=round(quantity*price)),
  unique(company_id,id), unique(company_id,project_id,id), unique(company_id,project_id,contract_id,id),
  unique(company_id,project_id,id,obligation_id,amount),
  foreign key(company_id,project_id,contract_id,customer_id,site)
    references agronova_private.project_contracts(company_id,project_id,contract_id,customer_id,site),
  foreign key(company_id,project_id,contract_id,obligation_id)
    references agronova_private.performance_obligations(company_id,project_id,contract_id,id)
);
create unique index project_line_code on agronova_private.contract_lines(company_id,contract_id,lower(code));

-- One complete allocation per line. Several lines can fund one obligation.
create table agronova_private.line_allocations (
  company_id uuid not null, project_id uuid not null, line_id uuid not null,
  obligation_id uuid not null, amount bigint not null, primary key(company_id,line_id),
  foreign key(company_id,project_id,line_id,obligation_id,amount)
    references agronova_private.contract_lines(company_id,project_id,id,obligation_id,amount) on update cascade
);

-- A task's nullable line_id is its single, unsplit commercial link.
create table agronova_private.wbs_nodes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, parent_id uuid, line_id uuid,
  kind text not null check(kind in ('phase','package','task')),
  name text not null check(length(btrim(name)) between 1 and 160),
  owner_id uuid not null, weight numeric not null check(weight>0 and weight<=100 and scale(weight)<=6),
  start_date date not null, end_date date not null check(end_date>=start_date),
  method text check(method in ('devices','quantity','hours','days','milestone','timeline','manual')),
  target numeric check(target>0 and target<1e12 and scale(target)<=6),
  calendar text not null default 'daily' check(calendar in ('daily','weekdays')),
  milestones jsonb not null default '[]', version integer not null default 1,
  unique(company_id,id), unique(company_id,project_id,id),
  check (parent_id is distinct from id),
  check ((kind='task' and target is not null and method is not null) or
         (kind<>'task' and target is null and method is null and line_id is null)),
  foreign key(company_id,project_id) references agronova_private.projects(company_id,id),
  foreign key(company_id,project_id,parent_id) references agronova_private.wbs_nodes(company_id,project_id,id),
  foreign key(company_id,project_id,line_id) references agronova_private.contract_lines(company_id,project_id,id),
  foreign key(company_id,owner_id) references public.employees(company_id,id)
);
create index project_wbs_tree on agronova_private.wbs_nodes(company_id,project_id,parent_id);
create index project_wbs_lines on agronova_private.wbs_nodes(company_id,line_id);

create table agronova_private.progress_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, contract_id uuid, line_id uuid, node_id uuid,
  kind text not null check(kind in ('signed','execute','accept')),
  day date not null, quantity numeric not null check(quantity>0 and quantity<1e12 and scale(quantity)<=6),
  delta numeric, unit_ids uuid[] not null default '{}', milestone text, period text,
  reference text not null check(length(btrim(reference)) between 1 and 100),
  evidence text not null check(length(btrim(evidence)) between 1 and 1000),
  document_id uuid, correction_of uuid, reason text check(length(reason)<=1000),
  state text not null default 'draft' check(state in ('draft','review','approved','rejected')),
  version integer not null default 1,
  created_at timestamptz not null default clock_timestamp(), created_by uuid not null,
  approved_at timestamptz, approved_by uuid, reviewed_by uuid,
  unique(company_id,id), unique(company_id,project_id,id),
  check ((kind='signed' and node_id is null and line_id is not null) or (kind<>'signed' and node_id is not null)),
  check ((state='approved')=(approved_at is not null and approved_by is not null and delta is not null)),
  foreign key(company_id,project_id) references agronova_private.projects(company_id,id),
  foreign key(company_id,project_id,contract_id,line_id)
    references agronova_private.contract_lines(company_id,project_id,contract_id,id),
  foreign key(company_id,project_id,node_id) references agronova_private.wbs_nodes(company_id,project_id,id),
  foreign key(company_id,project_id,correction_of) references agronova_private.progress_events(company_id,project_id,id),
  foreign key(company_id,contract_id,document_id) references agronova_private.install_documents(company_id,contract_id,id),
  foreign key(company_id,created_by) references public.employees(company_id,id),
  foreign key(company_id,approved_by) references public.employees(company_id,id),
  foreign key(company_id,reviewed_by) references public.employees(company_id,id)
);
create index project_facts on agronova_private.progress_events(company_id,node_id,day) where state='approved';
create index project_line_events on agronova_private.progress_events(company_id,line_id,day) where state='approved';
create unique index project_signed on agronova_private.progress_events(company_id,line_id)
  where state='approved' and kind='signed';
create unique index project_reference on agronova_private.progress_events
  (company_id,project_id,coalesce(node_id,line_id),kind,lower(reference)) where state='approved';

-- Signed unit movements retain the original evidence even after a correction.
create table agronova_private.event_units (
  company_id uuid not null, project_id uuid not null, event_id uuid not null,
  contract_id uuid not null, pivot_id uuid not null, effect smallint not null check(effect in (-1,1)),
  primary key(company_id,event_id,pivot_id),
  foreign key(company_id,project_id,event_id) references agronova_private.progress_events(company_id,project_id,id),
  foreign key(company_id,contract_id,pivot_id) references agronova_private.install_pivots(company_id,contract_id,id)
);
create index project_unit_history on agronova_private.event_units(company_id,contract_id,pivot_id);

-- Append-only request log doubles as the replay store and the audit trail.
create table agronova_private.project_audit (
  company_id uuid not null, project_id uuid not null, actor_id uuid not null,
  request_key text not null, action text not null, input jsonb not null, result jsonb not null,
  previous jsonb, current_data jsonb not null, created_at timestamptz not null default clock_timestamp(),
  primary key(company_id,request_key),
  foreign key(company_id,project_id) references agronova_private.projects(company_id,id),
  foreign key(company_id,actor_id) references public.employees(company_id,id)
);
create index project_audit_history on agronova_private.project_audit(company_id,project_id,created_at);

alter table agronova_private.projects enable row level security;
alter table agronova_private.project_contracts enable row level security;
alter table agronova_private.performance_obligations enable row level security;
alter table agronova_private.contract_lines enable row level security;
alter table agronova_private.line_allocations enable row level security;
alter table agronova_private.wbs_nodes enable row level security;
alter table agronova_private.progress_events enable row level security;
alter table agronova_private.event_units enable row level security;
alter table agronova_private.project_audit enable row level security;
revoke all on agronova_private.projects, agronova_private.project_contracts,
  agronova_private.performance_obligations, agronova_private.contract_lines, agronova_private.line_allocations,
  agronova_private.wbs_nodes, agronova_private.progress_events, agronova_private.event_units,
  agronova_private.project_audit from public,anon,authenticated,service_role;

-- Planned progress is elapsed baseline time. It never creates execution.
create function agronova_private.project_planned(first_day date,last_day date,as_of date,calendar_ text)
returns numeric language sql immutable set search_path='' as $$
  select case when as_of<first_day then 0 when as_of>=last_day then 100
    when calendar_='daily' then 100::numeric*(as_of-first_day)/nullif(last_day-first_day,0)
    else (select 100::numeric*count(*) filter(where first_day+i<as_of)/nullif(count(*),0)
      from generate_series(0,last_day-first_day-1) i where extract(isodow from first_day+i)<=5) end
$$;

-- A NULL parent represents the whole project. A missing denominator or an
-- incomplete sibling group cannot silently turn into zero progress.
create function agronova_private.project_node_progress(c uuid,p uuid,node uuid,as_of date)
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
      'planned_pct',agronova_private.project_planned(n.start_date,n.end_date,as_of,n.calendar));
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

-- Tasks on a commercial line must share one method. Use their measured
-- quantities, never the percentage of the whole project. The fact list
-- includes approved corrections, whose signed delta removes prior progress.
create function agronova_private.project_line_progress(p_company uuid,p_line uuid,p_day date)
returns jsonb language sql stable set search_path='' as $$
  with tasks as (
    select min(method) method, sum(target) target,
      sum(target*agronova_private.project_planned(start_date,end_date,p_day,calendar)) planned
    from agronova_private.wbs_nodes where company_id=p_company and line_id=p_line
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

create function agronova_private.project_load(c uuid,p uuid,as_of date)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'setup',(select config from agronova_private.finance_setup where company_id=c),
    'projects',coalesce((select jsonb_agg(to_jsonb(x) order by code) from agronova_private.projects x
      where company_id=c),'[]'),
    'contracts',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'reference',x.reference,
      'title',x.title,'client',x.client,'kind',x.kind,'status',x.status,'project_id',l.project_id) order by x.reference)
      from public.contracts x left join agronova_private.project_contracts l
        on l.company_id=x.company_id and l.contract_id=x.id where x.company_id=c),'[]'),
    'employees',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'role',role) order by name)
      from public.employees where company_id=c and active and role<>'viewer'),'[]'),
    'customers',coalesce((select jsonb_agg(jsonb_build_object('id',id::text,'profile',profile,'version',version)
      order by profile->>'code') from agronova_private.ar_customers where company_id=c),'[]'),
    'links',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('id',contract_id,'total',total::text,
      'customer_id',customer_id::text) order by contract_id) from agronova_private.project_contracts x
      where company_id=c and (p is null or project_id=p)),'[]'),
    'lines',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('amount',amount::text,'price',price::text,
      'customer_id',customer_id::text)||agronova_private.project_line_progress(c,id,as_of) order by code)
      from agronova_private.contract_lines x where company_id=c and (p is null or project_id=p)),'[]'),
    'obligations',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('amount',amount::text) order by code)
      from agronova_private.performance_obligations x where company_id=c and amount>0 and (p is null or project_id=p)),'[]'),
    'nodes',coalesce((select jsonb_agg(to_jsonb(x)||agronova_private.project_node_progress(c,project_id,id,as_of) order by name)
      from agronova_private.wbs_nodes x where company_id=c and (p is null or project_id=p)),'[]'),
    'events',coalesce((select jsonb_agg(to_jsonb(x) order by day desc,created_at desc,id)
      from agronova_private.progress_events x where company_id=c and (p is null or project_id=p)),'[]'),
    'units',coalesce((select jsonb_agg(jsonb_build_object('id',u.id,'contract_id',u.contract_id,'code',u.code,
      'installed',u.installed,'installed_on',u.installed_on) order by u.code)
      from agronova_private.install_pivots u join agronova_private.project_contracts l using(company_id,contract_id)
      where u.company_id=c and (p is null or l.project_id=p)),'[]'),
    'documents',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'contract_id',d.contract_id,
      'kind',d.kind,'filename',d.filename,'unit_ids',coalesce((select jsonb_agg(i.pivot_id order by i.pivot_id)
      from agronova_private.install_document_pivots i where i.company_id=c and i.contract_id=d.contract_id
        and i.document_id=d.id),'[]')) order by d.created_at desc)
      from agronova_private.install_documents d join agronova_private.project_contracts l using(company_id,contract_id)
      where d.company_id=c and (p is null or l.project_id=p)),'[]'),
    'progress',agronova_private.project_node_progress(c,p,null,as_of))
$$;

-- Run under the same company lock as GL and proposal execution. Revalidate
-- facts at approval, even when two drafts were submitted for the same work.
create function agronova_private.project_approve_event(e agronova_private.progress_events, actor uuid)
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
            and u.installed and u.installed_on between p.cutover and e.day;
        if installed_count<>cardinality(e.unit_ids) then raise exception 'project_device'; end if;
      end if;
      -- A pivot is unique inside its contract. A second certificate cannot
      -- recognize it again under a different task or contract line.
      if exists(
        select from unnest(e.unit_ids) ids(pivot)
        left join agronova_private.event_units u on u.company_id=e.company_id
          and u.contract_id=e.contract_id and u.pivot_id=ids.pivot
        left join agronova_private.progress_events x on x.company_id=u.company_id and x.id=u.event_id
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

create function agronova_private.project_new_event(p agronova_private.projects, actor uuid, b jsonb)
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
    if n.line_id is not null then
      select * into strict l from agronova_private.contract_lines where company_id=p.company_id and project_id=p.id and id=n.line_id;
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
    values(p.company_id,p.id,l.contract_id,l.id,n.id,event_kind,day_,q,btrim(b->>'reference'),btrim(b->>'evidence'),
      proof,u,mark,period_,original,btrim(b->>'reason'),actor) returning * into e;
  return e;
end $$;

create function agronova_private.project_check_plan(p agronova_private.projects)
returns void language plpgsql set search_path='' as $$
begin
  if not exists(select from agronova_private.wbs_nodes where company_id=p.company_id and project_id=p.id)
    or exists(select from agronova_private.wbs_nodes where company_id=p.company_id and project_id=p.id
        group by parent_id having sum(weight)<>100)
    or exists(select from agronova_private.wbs_nodes n where n.company_id=p.company_id and n.project_id=p.id and n.kind<>'task'
        and not exists(select from agronova_private.wbs_nodes ch where ch.company_id=p.company_id and ch.parent_id=n.id))
    then raise exception 'project_weights'; end if;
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

create function agronova_private.project_save_node(p agronova_private.projects, b jsonb, prior agronova_private.wbs_nodes)
returns agronova_private.wbs_nodes language plpgsql set search_path='' as $$
declare
  n agronova_private.wbs_nodes;
  parent uuid:=nullif(b->>'parent_id','')::uuid; line_ uuid:=nullif(b->>'line_id','')::uuid;
  owner_ uuid:=(b->>'owner_id')::uuid; method_ text; target_ numeric; marks jsonb:='[]';
  first_day date:=(b->>'start_date')::date; last_day date:=(b->>'end_date')::date;
begin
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
  insert into agronova_private.wbs_nodes(id,company_id,project_id,parent_id,line_id,kind,name,owner_id,weight,
      start_date,end_date,method,target,calendar,milestones)
    values(coalesce(prior.id,gen_random_uuid()),p.company_id,p.id,parent,line_,b->>'kind',btrim(b->>'name'),owner_,
      (b->>'weight')::numeric,first_day,last_day,method_,target_,coalesce(b->>'calendar','daily'),marks)
    on conflict(id) do update set parent_id=excluded.parent_id,line_id=excluded.line_id,kind=excluded.kind,name=excluded.name,
      owner_id=excluded.owner_id,weight=excluded.weight,start_date=excluded.start_date,end_date=excluded.end_date,
      method=excluded.method,target=excluded.target,calendar=excluded.calendar,milestones=excluded.milestones,version=prior.version+1
    where prior.id is not null and agronova_private.wbs_nodes.company_id=p.company_id and agronova_private.wbs_nodes.project_id=p.id
    returning * into strict n;
  return n;
end $$;

create function public.projects_workspace(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  c uuid:=p_company; a text:=p_action; b jsonb:=p_data;
  actor public.employees; cfg jsonb; prior agronova_private.project_audit;
  p agronova_private.projects; link agronova_private.project_contracts; line_ agronova_private.contract_lines;
  node agronova_private.wbs_nodes; ev agronova_private.progress_events;
  k uuid; oid_ uuid; qty numeric; amount_ numeric; unit_ text; seg text;
  previous_ jsonb; saved jsonb; result_ jsonb;
  key_ text:=btrim(b->>'request_key'); code_ text:=btrim(b->>'code');
begin
  select * into actor from public.employees where company_id=c and user_id=auth.uid() and active and role in ('admin','manager');
  if not found then raise exception 'access_denied'; end if;
  if jsonb_typeof(b) is distinct from 'object' then raise exception 'project_invalid'; end if;
  if exists(select from jsonb_each_text(b) where key in ('day','start_date','end_date','cutover')
      and value !~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$') then raise exception 'project_date'; end if;
  if a='load' then
    return agronova_private.project_load(c,nullif(b->>'project_id','')::uuid,coalesce((b->>'day')::date,current_date));
  end if;
  if a is null or a not in ('project_create','link_contract','line_create','line_save','node_create','node_save',
       'plan_approve','project_pause','project_resume','event_save','event_submit','event_approve','event_reject')
    then raise exception 'unknown_action'; end if;
  if actor.role<>'admin' and a in ('plan_approve','project_pause','project_resume','event_approve','event_reject')
    then raise exception 'access_denied'; end if;
  if (jsonb_typeof(b)='object' and length(b::text)<=120000 and jsonb_typeof(b->'request_key')='string'
      and length(key_) between 1 and 160) is not true then raise exception 'project_key'; end if;
  perform pg_advisory_xact_lock(hashtextextended(c::text,119));
  -- Membership may have changed while waiting for another writer.
  perform agronova_private.require_role(c,array[actor.role]);
  select * into prior from agronova_private.project_audit where company_id=c and request_key=key_;
  if found then
    if prior.actor_id<>actor.id or prior.action<>a or prior.input<>b then raise exception 'project_key'; end if;
    return prior.result;
  end if;
  select config into cfg from agronova_private.finance_setup where company_id=c;
  if cfg is null then raise exception 'missing_setup'; end if;
  if a<>'project_create' then
    select * into p from agronova_private.projects where company_id=c and id=(b->>'project_id')::uuid for update;
    if not found then raise exception 'project_invalid'; end if;
    if a in ('link_contract','line_create','line_save','node_create','node_save','plan_approve') and p.state<>'draft'
      then raise exception 'project_locked'; end if;
    if a in ('event_save','event_submit','event_approve','event_reject') and p.state<>'active'
      then raise exception 'project_locked'; end if;
  end if;
  if a in ('project_create','plan_approve','project_resume') then
    unit_:=coalesce(p.unit,b->>'unit'); seg:=coalesce(p.segment,b->>'segment');
    if ((cfg->'units') ? unit_ and (cfg#>'{values,4}') ? seg
       and not coalesce((cfg->'disabled') ? ('4:'||seg),false)
       and not coalesce((cfg->'disabled') ? ('0:'||(cfg->'units'->unit_->>1)),false)) is not true
      then raise exception 'project_segment'; end if;
    if exists(select from unnest(array[coalesce(p.manager_id,(b->>'manager_id')::uuid),
                              coalesce(p.accountant_id,(b->>'accountant_id')::uuid)]) assigned
       where not exists(select from public.employees m where m.company_id=c and m.id=assigned
         and m.active and m.role in ('admin','manager'))) then raise exception 'project_employee'; end if;
  end if;

  if a='project_create' then
    if ((b->>'cutover')::date between (b->>'start_date')::date and (b->>'end_date')::date) is not true
      then raise exception 'project_cutover'; end if;
    insert into agronova_private.projects(company_id,code,name,unit,segment,manager_id,accountant_id,start_date,end_date,cutover)
      values(c,code_,btrim(b->>'name'),unit_,seg,(b->>'manager_id')::uuid,(b->>'accountant_id')::uuid,
        (b->>'start_date')::date,(b->>'end_date')::date,(b->>'cutover')::date) returning * into p;
    saved:=to_jsonb(p);
  elsif a in ('plan_approve','project_pause','project_resume') then
    if (b ? 'version' and (b->>'version')::int is distinct from p.version)
      or (a='project_pause' and p.state<>'active') or (a='project_resume' and p.state<>'paused')
      then raise exception 'stale'; end if;
    if a<>'project_pause' then perform agronova_private.project_check_plan(p); end if;
    previous_:=to_jsonb(p);
    update agronova_private.projects set state=case when a='project_pause' then 'paused' else 'active' end,
      approved_by=case when a='plan_approve' then actor.id else approved_by end,
      approved_at=case when a='plan_approve' then clock_timestamp() else approved_at end,version=version+1
      where company_id=c and id=p.id returning * into p;
    saved:=to_jsonb(p);
  elsif a='link_contract' then
    k:=(b->>'contract_id')::uuid;
    if not exists(select from public.contracts where company_id=c and id=k) then raise exception 'project_contract'; end if;
    if not exists(select from agronova_private.ar_customers x where x.company_id=c and x.id=(b->>'customer_id')::bigint
        and x.profile->>'unit'=p.unit and x.profile->>'active'='true'
        and exists(select from jsonb_array_elements(x.profile->'sites') s where s->>'name'=b->>'site'))
      then raise exception 'project_customer'; end if;
    if (b->>'total' ~ '^[1-9][0-9]{0,14}$') is not true then raise exception 'project_total'; end if;
    insert into agronova_private.project_contracts(company_id,project_id,contract_id,customer_id,site,total)
      values(c,p.id,k,(b->>'customer_id')::bigint,b->>'site',(b->>'total')::bigint) returning * into link;
    saved:=to_jsonb(link)||jsonb_build_object('id',k);
  elsif a in ('line_create','line_save') then
    k:=(b->>'contract_id')::uuid;
    select * into link from agronova_private.project_contracts where company_id=c and project_id=p.id and contract_id=k;
    if not found then raise exception 'project_contract'; end if;
    if a='line_save' then
      select * into line_ from agronova_private.contract_lines where company_id=c and project_id=p.id and contract_id=k
        and id=(b->>'id')::uuid and version=(b->>'version')::int;
      if not found then raise exception 'stale'; end if;
      previous_:=to_jsonb(line_);
    end if;
    qty:=(b->>'quantity')::numeric;
    if (qty>0 and qty<1e12 and scale(qty)<=6 and b->>'price' ~ '^[1-9][0-9]{0,14}$') is not true
      then raise exception 'project_quantity'; end if;
    amount_:=round(qty*(b->>'price')::bigint);
    if amount_<=0 or amount_+coalesce((select sum(x.amount) from agronova_private.contract_lines x
       where x.company_id=c and x.contract_id=k and x.id is distinct from line_.id),0)>link.total
      then raise exception 'project_total'; end if;
    select id into oid_ from agronova_private.performance_obligations where company_id=c and contract_id=k
      and lower(code)=lower(btrim(b->>'obligation'));
    if not found then
      insert into agronova_private.performance_obligations(company_id,project_id,contract_id,code)
        values(c,p.id,k,btrim(b->>'obligation')) returning id into oid_;
    end if;
    insert into agronova_private.contract_lines(id,company_id,project_id,contract_id,customer_id,site,
          code,name,uom,quantity,price,amount,obligation_id,start_date,end_date)
      values(coalesce(line_.id,gen_random_uuid()),c,p.id,k,link.customer_id,link.site,code_,btrim(b->>'name'),
        btrim(b->>'uom'),qty,(b->>'price')::bigint,amount_,oid_,coalesce((b->>'start_date')::date,p.start_date),
        coalesce((b->>'end_date')::date,p.end_date))
      on conflict(id) do update set code=excluded.code,name=excluded.name,uom=excluded.uom,quantity=excluded.quantity,
        price=excluded.price,amount=excluded.amount,obligation_id=excluded.obligation_id,start_date=excluded.start_date,
        end_date=excluded.end_date,version=line_.version+1
      where line_.id is not null and agronova_private.contract_lines.company_id=c and agronova_private.contract_lines.project_id=p.id
      returning * into strict line_;
    if line_.start_date<p.start_date or line_.end_date>p.end_date then raise exception 'project_date'; end if;
    if a='line_create' then
      insert into agronova_private.line_allocations(company_id,project_id,line_id,obligation_id,amount)
        values(c,p.id,line_.id,oid_,amount_);
    end if;
    update agronova_private.performance_obligations o set amount=coalesce((select sum(x.amount)
        from agronova_private.line_allocations x where x.company_id=c and x.obligation_id=o.id),0)
      where o.company_id=c and o.contract_id=k;
    saved:=to_jsonb(line_);
  elsif a in ('node_create','node_save') then
    if a='node_save' then
      select * into node from agronova_private.wbs_nodes where company_id=c and project_id=p.id
        and id=(b->>'id')::uuid and version=(b->>'version')::int;
      if not found then raise exception 'stale'; end if;
      previous_:=to_jsonb(node);
    end if;
    node:=agronova_private.project_save_node(p,b,node);
    saved:=to_jsonb(node);
  elsif a='event_save' then
    ev:=agronova_private.project_new_event(p,actor.id,b);
    saved:=to_jsonb(ev);
  else
    select * into ev from agronova_private.progress_events where company_id=c and project_id=p.id
      and id=(b->>'id')::uuid and version=(b->>'version')::int for update;
    if not found or ev.state<>(case when a='event_submit' then 'draft' else 'review' end) then raise exception 'stale'; end if;
    previous_:=to_jsonb(ev);
    if a='event_approve' then
      ev:=agronova_private.project_approve_event(ev,actor.id);
    elsif a='event_submit' then
      update agronova_private.progress_events set state='review',version=version+1
        where company_id=c and id=ev.id returning * into ev;
    else
      if (length(btrim(b->>'reason')) between 1 and 1000) is not true then raise exception 'project_event'; end if;
      update agronova_private.progress_events set state='rejected',reviewed_by=actor.id,reason=btrim(b->>'reason'),version=version+1
        where company_id=c and id=ev.id returning * into ev;
    end if;
    saved:=to_jsonb(ev);
  end if;
  if a in ('link_contract','line_create','line_save','node_create','node_save') then
    update agronova_private.projects set version=version+1 where company_id=c and id=p.id;
  end if;
  result_:=jsonb_build_object('id',saved->'id','version',saved->'version');
  insert into agronova_private.project_audit(company_id,project_id,actor_id,request_key,action,input,result,previous,current_data)
    values(c,p.id,actor.id,key_,a,b,result_,previous_,saved);
  return result_;
exception
  when unique_violation then raise exception 'project_duplicate';
  when datetime_field_overflow or invalid_datetime_format then raise exception 'project_date';
  when check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range
    then raise exception 'project_invalid';
end $$;

revoke all on function agronova_private.project_planned(date,date,date,text),
  agronova_private.project_node_progress(uuid,uuid,uuid,date),
  agronova_private.project_line_progress(uuid,uuid,date),
  agronova_private.project_load(uuid,uuid,date),
  agronova_private.project_approve_event(agronova_private.progress_events,uuid),
  agronova_private.project_new_event(agronova_private.projects,uuid,jsonb),
  agronova_private.project_check_plan(agronova_private.projects),
  agronova_private.project_save_node(agronova_private.projects,jsonb,agronova_private.wbs_nodes),
  public.projects_workspace(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.projects_workspace(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
