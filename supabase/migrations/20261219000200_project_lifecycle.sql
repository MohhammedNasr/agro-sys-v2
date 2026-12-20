-- Project controls are opt-in per transaction. No implicit journal, baseline or closure.
begin;
set local lock_timeout='4s';
set local search_path=pg_catalog,agronova_private,pg_temp;

create table agronova_private.pc_history(
 seq bigint generated always as identity primary key,
 company_id uuid not null, project_id uuid not null, actor uuid not null, request_id uuid not null,
 kind text not null, day date not null, reason text not null, payload jsonb not null, result jsonb not null,
 created_at timestamptz not null default clock_timestamp(),
 unique(company_id,request_id),
 foreign key(company_id,project_id) references projects(company_id,id),
 foreign key(company_id,actor) references public.employees(company_id,id));
create index pc_project_history on pc_history(company_id,project_id,kind,seq);
alter table pc_history enable row level security;
revoke all on pc_history from public,anon,authenticated,service_role;

-- 1. Hold eligible direct costs in WIP. The original movement remains the budget charge.
create table agronova_private.pc_wip(
 company_id uuid not null, request_id uuid not null, movement_id bigint not null references ppm_movements(id),
 day date not null, kind text not null check(kind in ('defer','recognize','restore','undo_release')),
 amount bigint not null check(amount>0), asset jsonb not null, expense jsonb not null,
 journal_id bigint not null unique references finance_journals(id),
 delta bigint generated always as (case when kind in ('defer','undo_release') then amount else -amount end) stored,
 primary key(company_id,request_id),
 foreign key(company_id,request_id) references pc_history(company_id,request_id) deferrable initially deferred);
create index pc_wip_source on pc_wip(company_id,movement_id,day);
alter table pc_wip enable row level security;
revoke all on pc_wip from public,anon,authenticated,service_role;

-- One account pair for the life of a source. Limit releases by both approved
-- customer delivery and posted recognition. No internal stage counts as delivery.
create function agronova_private.pc_sources(c uuid,d date)
returns table(project_id uuid,task_id uuid,movement bigint,source text,day date,original bigint,
 codes jsonb,asset jsonb,expense jsonb,held bigint,released bigint,available bigint,eligible bigint,
 device text,journal bigint)
language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with candidates as (
 select m.project_id,m.task_id,m.id movement,e.ref source,m.day,m.amount original,m.codes,
    h.asset,h.expense,coalesce(h.held,0) held,coalesce(h.released,0) released,
    m.pivot_id,pv.code device,m.journal_id journal,l.id line_id,l.price,l.quantity,l.amount ceiling
 from ppm_movements m join ppm_events e on e.company_id=c and e.id=m.event_id
 join finance_journals j on j.company_id=c and j.id=m.journal_id and j.status='final'
 join wbs_nodes t on t.company_id=c and t.id=m.task_id
 join contract_lines l on l.company_id=c and l.id=coalesce(t.line_id,t.stage_line_id)
 left join install_pivots pv on pv.company_id=c and pv.id=m.pivot_id
 left join lateral (select (array_agg(x.asset))[1] asset,(array_agg(x.expense))[1] expense,
     sum(x.delta)::bigint held,(-sum(x.delta) filter(where x.kind in ('recognize','undo_release')))::bigint released
     from pc_wip x where x.company_id=c and x.movement_id=m.id and x.day<=d) h on true
 where m.company_id=c and m.day<=d and m.bucket='actual' and m.amount>0 and e.stage='approved'
 and e.kind in ('ap','gl','labor','material','site','equipment','subcontract','transport','transfer','receive')
 and not e.body ? 'receipt'
 and not exists(select from ppm_events x where x.company_id=c and x.stage='approved'
   and x.kind in ('reverse','transfer','return','material_return','payroll')
   and x.body->>'original'=m.event_id::text and x.day<=d)
 ), basis as (
 select a.*,case when a.pivot_id is null then
    least(1,coalesce((project_line_progress(c,a.line_id,d)->>'accepted_pct')::numeric,0)/100,
      greatest(0,s.rev)/a.ceiling)
   when exists(select from progress_events v join event_units u on u.event_id=v.id and u.company_id=c
      where v.company_id=c and v.kind='accept' and v.state='approved' and v.line_id=a.line_id
       and v.day<=d and u.pivot_id=a.pivot_id having sum(u.effect)=1)
       and s.rev>=a.price*(select count(*) from (select u.pivot_id from progress_events v
         join event_units u on u.event_id=v.id and u.company_id=c where v.company_id=c and v.line_id=a.line_id
          and v.kind='accept' and v.state='approved' and v.day<=d group by u.pivot_id having sum(u.effect)=1) accepted)
   then 1 else 0 end fraction
 from candidates a cross join lateral (select coalesce(sum(z.recognized),0) rev from ppm_documents z
    where z.company_id=c and z.line_id=a.line_id and z.day<=d and z.journal_status='final') s)
 select project_id,task_id,movement,source,day,original,codes,asset,expense,held,released,
    original-held-released,greatest(0,round((held+released)*fraction)::bigint-released),device,journal
 from basis
$$;

create function agronova_private.pc_cost(p projects,b jsonb,d date,k text,rid uuid)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=p.company_id; s record; cfg jsonb; dr jsonb; cr jsonb; amt bigint:=ppm_positive(b->>'amount');
 e ppm_events; j bigint; cap bigint; a jsonb; x jsonb;
begin
 select * into s from pc_sources(c,d) where project_id=p.id and movement=(b->>'movement')::bigint;
 if not found or exists(select from pc_wip where company_id=c and movement_id=s.movement and day>d)
   or exists(select from ppm_movements m join ppm_events z on z.company_id=c and z.stage='approved'
      and z.body->>'original'=m.event_id::text and z.kind in ('reverse','transfer','return','material_return','payroll')
      where m.id=s.movement) then raise exception 'pc_source'; end if;
 cap:=case k when 'defer' then s.available when 'recognize' then s.eligible
   when 'restore' then s.held when 'undo_release' then s.released end;
 if cap is null or amt>cap or (k='restore' and s.released>0 and amt<s.held)
   then raise exception 'pc_limit'; end if;
 a:=coalesce(s.asset,b->'asset'); x:=coalesce(s.expense,b->'expense');
 select config into strict cfg from finance_setup where company_id=c;
 if a->>4 is distinct from p.segment or x->>4 is distinct from p.segment or s.codes->>4 is distinct from p.segment
 then raise exception 'project_segment'; end if;
 perform ar_account(cfg,p.unit,a,'Asset');
 perform ar_account(cfg,p.unit,x,'Expense');
 perform ar_account(cfg,p.unit,s.codes,'Expense');
 dr:=case k when 'defer' then a when 'recognize' then x when 'restore' then s.codes else a end;
 cr:=case k when 'defer' then s.codes when 'undo_release' then x else a end;
 e.company_id:=c; e.id:=rid; e.day:=d; e.kind:=k; e.ref:='WIP '||s.movement||' '||left(s.source,55);
 j:=ppm_journal(e,p.unit,pf_lines(dr,cr,amt));
 insert into pc_wip(company_id,request_id,movement_id,day,kind,amount,asset,expense,journal_id)
 values(c,rid,s.movement,d,k,amt,a,x,j);
 return jsonb_build_object('debit',dr,'credit',cr,'amount',amt,'journal',j,'source',s.source,
   'before',s.held,'after',s.held+case when k in ('defer','undo_release') then amt else -amt end);
end $$;

create function agronova_private.pc_adjust(z jsonb,delta numeric)
returns jsonb language sql immutable set search_path=pg_catalog as $$
 select z||jsonb_build_object('wip',delta,'expensed',a-delta,'profit',r-a+delta,
  'margin',round(100*(r-a+delta)/nullif(r,0),2))
 from (select coalesce((z->>'actual')::numeric,0) a,(z->>'recognized')::numeric r) vals
$$;
create function agronova_private.pc_reports(c uuid,d date,v jsonb)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with w as (select m.project_id,m.task_id,m.pivot_id,l.contract_id,l.code,date_trunc('month',x.day)::date period,
   sum(x.delta) delta from pc_wip x join ppm_movements m on m.company_id=c and m.id=x.movement_id
   join wbs_nodes t on t.company_id=c and t.id=m.task_id
   join contract_lines l on l.company_id=c and l.id=coalesce(t.line_id,t.stage_line_id)
   where x.company_id=c and x.day<=d group by 1,2,3,4,5,6),
 months as (select coalesce(z,jsonb_build_object('project_id',w.project_id,'task_id',w.task_id,'period',w.period,
   'actual',0,'recognized',0,'billed',0)) z,coalesce(delta,0) delta
   from jsonb_array_elements(v->'monthly') z full join
   (select project_id,task_id,period,sum(delta) delta from w group by 1,2,3) w on
   (z->>'task_id')::uuid=w.task_id and (z->>'period')::date=w.period)
 select jsonb_build_object(
 'portfolio',coalesce((select jsonb_agg(pc_adjust(z,coalesce((select sum(delta) from w
    where task_id=(z->>'task_id')::uuid),0))) from jsonb_array_elements(v->'portfolio') z),'[]'),
 'contracts_cost',coalesce((select jsonb_agg(pc_adjust(z,coalesce((select sum(delta) from w
    where project_id=(z->>'project_id')::uuid and contract_id=(z->>'contract_id')::uuid),0)))
    from jsonb_array_elements(v->'contracts_cost') z),'[]'),
 'devices_cost',coalesce((select jsonb_agg(pc_adjust(z,coalesce((select sum(delta) from w
    where project_id=(z->>'project_id')::uuid and contract_id=(z->>'contract_id')::uuid and
     pivot_id=(z->>'pivot_id')::uuid and code=z->>'code'),0))) from jsonb_array_elements(v->'devices_cost') z),'[]'),
 'monthly',coalesce((select jsonb_agg((pc_adjust(z,delta)-'wip')||jsonb_build_object('wip_change',delta)
   order by z->>'period' desc) from months),'[]'))
$$;

-- 2. A signed addition has its own line, task and obligation. It cannot
-- retroactively reprice earlier invoices or count earlier acceptances.
create unique index pc_one_order on pc_history(company_id,project_id,lower(payload->>'code')) where kind='variation';
create unique index pc_one_decision on pc_history(company_id,(payload->>'proposal'))
 where kind in ('approve_change','reject_change');

create function agronova_private.pc_change(p projects,b jsonb,d date,k text,rid uuid,actor_id uuid)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare
 c uuid:=p.company_id; q pc_history; l contract_lines; pc project_contracts; t wbs_nodes; o uuid;
 qty numeric; price_ bigint; finish date; cost bigint; val bigint; after_ bigint;
 code_ text; nm text; w numeric; new_task uuid; new_line uuid; answer jsonb; e ppm_events;
begin
 if k<>'variation' then
   select * into q from pc_history where company_id=c and project_id=p.id and kind='variation'
    and request_id=(b->>'proposal')::uuid and not exists(select from pc_history h where h.company_id=c
     and h.kind in ('approve_change','reject_change') and h.payload->>'proposal'=b->>'proposal');
   if not found then raise exception 'stale'; end if;
   b:=q.payload;
   if k='reject_change' then return jsonb_build_object('code',b->>'code'); end if;
   d:=q.day;
 end if;
 select * into l from contract_lines where company_id=c and project_id=p.id and id=(b->>'line')::uuid;
 if not found then raise exception 'project_contract'; end if;
 select * into strict pc from project_contracts where company_id=c and contract_id=l.contract_id;
 select * into t from wbs_nodes where company_id=c and project_id=p.id and line_id=l.id and id=(b->>'task')::uuid;
 if not found or t.method not in ('devices','hours','days','quantity') then raise exception 'pc_scope'; end if;
 code_:=btrim(b->>'code'); nm:=btrim(b->>'name'); finish:=(b->>'end')::date;
 qty:=(b->>'quantity')::numeric; price_:=ppm_positive(b->>'price'); val:=round(qty*price_);
 w:=(b->>'weight')::numeric;
 cost:=case when b->>'budget' is not null then ppm_positive(b->>'budget') else 0 end;
 after_:=pc.total+val;
 if (length(code_) between 1 and 50 and length(nm) between 1 and 160 and
  d>=p.cutover and finish>=d and finish<='2199-12-31' and qty>0 and qty<1e12 and scale(qty)<=6
  and (t.method<>'devices' or qty=trunc(qty)) and val>0 and after_<1e15 and w>0 and w<t.weight
  and scale(w)<=6) is not true or exists(select from contract_lines where company_id=c and contract_id=l.contract_id and lower(code)=lower(code_))
   or exists(select from performance_obligations where company_id=c and contract_id=l.contract_id and lower(code)=lower(code_))
 then raise exception 'pc_scope'; end if;
 answer:=jsonb_build_object('code',code_,'name',nm,'amount',val,'before',pc.total,'after',after_,'budget',cost,
   'from_task',t.name,'weight_before',t.weight,'weight_after',t.weight-w,'end',finish,'prior_end',p.end_date,
   'contract',l.contract_id,'quantity',qty,'price',price_,'method',t.method);
 if k='variation' then return answer; end if;
 if q.result is distinct from answer then raise exception 'pc_revise'; end if;
 insert into performance_obligations(company_id,project_id,contract_id,code,amount)
   values(c,p.id,l.contract_id,code_,val) returning id into o;
 update project_contracts set total=after_,version=version+1 where company_id=c and contract_id=l.contract_id;
 insert into contract_lines(company_id,project_id,contract_id,customer_id,site,obligation_id,code,name,uom,
   quantity,price,amount,start_date,end_date)
 values(c,p.id,l.contract_id,pc.customer_id,pc.site,o,code_,nm,l.uom,qty,price_,val,d,finish) returning id into new_line;
 insert into line_allocations values(c,p.id,new_line,o,val);
 update wbs_nodes set weight=weight-w,version=version+1 where company_id=c and id=t.id;
 -- Extend only ancestors of the receiving task, keeping the old delivery date intact.
 with recursive parents as (select parent_id id from wbs_nodes where id=t.id
   union all select n.parent_id from wbs_nodes n join parents a on a.id=n.id where n.company_id=c)
 update wbs_nodes set start_date=least(start_date,d),end_date=greatest(end_date,finish),version=version+1
   where company_id=c and id in(select id from parents) and (start_date>d or end_date<finish);
 insert into wbs_nodes(company_id,project_id,parent_id,line_id,kind,name,owner_id,weight,start_date,end_date,
   method,target,calendar) values(c,p.id,t.parent_id,new_line,'task',nm,t.owner_id,w,d,finish,
    t.method,qty,t.calendar) returning id into new_task;
 update projects set end_date=greatest(end_date,finish),version=version+1 where company_id=c and id=p.id returning * into p;
 perform project_check_plan(p);
 if cost>0 then
   insert into ppm_events(company_id,kind,ref,day,body,stage,actor,reviewer,reviewed_at,reason)
   values(c,'budget','VO/'||rid,d,jsonb_build_object('task',new_task,'basis','cost','category','Direct',
    'amount',cost::text,'revision',0,'control',coalesce((select case when bool_or(control_mode='block')
      then 'block' else 'advisory' end from ppm_plans where company_id=c and project_id=p.id and kind='cost'),'advisory')),
    'approved',actor_id,actor_id,now(),q.reason) returning * into e;
   update ppm_events set result=ppm_plan(e) where id=e.id;
 end if;
 return answer||jsonb_build_object('new_line',new_line,'new_task',new_task);
end $$;

-- 3. Closed-through control is independent of AP, AR and GL. Each close stores
-- a frozen cumulative reconciliation. Reopening restores the previous boundary.
create table agronova_private.pc_status(
 company_id uuid not null,project_id uuid not null,through_day date,
 phase text not null default 'open' check(phase in ('open','operational','financial')),
 completed date,primary key(company_id,project_id),
 foreign key(company_id,project_id) references projects(company_id,id));
alter table pc_status enable row level security;
revoke all on pc_status from public,anon,authenticated,service_role;

create function agronova_private.pc_check(p projects,d date)
returns jsonb language plpgsql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
declare
 c uuid:=p.company_id; a numeric; held numeric; rev numeric; billed numeric; ar numeric; unbilled numeric;
 outstanding numeric; gl_cost numeric; gl_rev numeric; deferred numeric; cip numeric;
 pending integer; activity integer; missing integer; todo integer; lines_left integer; unallocated integer;
 drafts integer; variations integer; bad integer; unlinked integer; reasons jsonb:='[]'; ops jsonb:='[]'; fin jsonb:='[]';
begin
 select coalesce(sum(amount) filter(where bucket in ('actual','overhead')),0),
   coalesce(sum(amount) filter(where bucket in ('reserved','committed')),0),
   coalesce(sum(case when bucket='cip' then amount when bucket='capitalized' then -amount end),0),
   count(*) filter(where day>d)
 into a,outstanding,cip,activity from ppm_movements where company_id=c and project_id=p.id and day<=d;
 select coalesce(sum(x.delta),0) into held from pc_wip x join ppm_movements m on m.id=x.movement_id
   where x.company_id=c and m.project_id=p.id and x.day<=d;
 select coalesce(sum(z.billed),0),coalesce(sum(z.recognized),0),coalesce(sum(z.unbilled),0),
  coalesce(sum(z.billed-z.recognized+z.unbilled),0),coalesce(sum(case when z.kind='invoice' then i.remaining else 0 end),0)
 into billed,rev,unbilled,deferred,ar
 from ppm_documents z join contract_lines l on l.id=z.line_id and l.company_id=c
 left join ar_items i on i.company_id=c and i.id=z.doc_id
 where z.company_id=c and l.project_id=p.id and z.journal_status='final' and z.day<=d;
 select count(*) into lines_left from contract_lines l left join lateral
   (select sum(z.billed) b,sum(z.recognized) r,sum(z.unbilled) u,sum(z.retention) retained from ppm_documents z
    where z.company_id=c and z.line_id=l.id and z.day<=d and z.journal_status='final') x on true
 where l.company_id=c and l.project_id=p.id and (l.amount is distinct from x.b or
   l.amount is distinct from x.r or x.u<>0 or x.retained<>0);
 with gl as (
  select j.id,j.status,s.config->'values'->'2'->(i#>>'{codes,2}')->>1 typ,
    (i->>'dr')::numeric-(i->>'cr')::numeric value
  from finance_journals j join finance_setup s using(company_id)
  cross join lateral jsonb_array_elements(j.document->'lines') i where j.company_id=c
  and j.document->>'unit'=p.unit and i#>>'{codes,4}'=p.segment and (j.document->>'day')::date between p.cutover and d)
 select coalesce(sum(value) filter(where status='final' and typ='Expense'),0),
  coalesce(-sum(value) filter(where status='final' and typ='Revenue'),0),count(distinct id) filter(where status='draft')
 into gl_cost,gl_rev,drafts from gl;
 select count(*) into unallocated from ap_invoices i cross join lateral
  jsonb_array_elements(i.body->'lines') with ordinality v(part,pos)
 where i.company_id=c and i.body->>'unit'=p.unit and part#>>'{codes,4}'=p.segment
   and (i.body->>'day')::date between p.cutover and d and not exists(select from ppm_events e where e.company_id=c
   and e.kind='ap' and e.stage='approved' and e.body->>'invoice'=i.id::text and e.body->>'distribution'=pos::text);
 select count(*) into unlinked from ppm_gl_sources g where g.company_id=c and g.unit=p.unit
   and g.codes->>4=p.segment and g.day::date between p.cutover and d;
 select count(*) into pending from project_proposals where company_id=c and project_id=p.id
    and day<=d and state in ('reserved','draft','completing','review');
 select pending+count(*) into pending from ppm_events e where e.company_id=c and e.stage='review' and e.day<=d and
  (exists(select from wbs_nodes w where w.project_id=p.id and w.id::text=e.body->>'task') or
   exists(select from contract_lines l where l.project_id=p.id and l.id::text=e.body->>'line') or
   exists(select from ppm_movements m where m.project_id=p.id and m.event_id::text=e.body->>'original') or
   exists(select from ap_invoices i cross join lateral jsonb_array_elements(i.body->'lines') j where
    i.company_id=c and i.body->>'unit'=p.unit and j#>>'{codes,4}'=p.segment and i.id::text=e.body->>'invoice'));
 select count(*) into variations from pc_history h where h.company_id=c and h.project_id=p.id and kind='variation'
   and not exists(select from pc_history z where z.company_id=c and z.kind in ('approve_change','reject_change')
    and z.payload->>'proposal'=h.request_id::text);
 select count(*) into todo from progress_events where company_id=c and project_id=p.id and state in ('draft','review') and day<=d;
 select count(*) into missing from contract_lines l where l.company_id=c and l.project_id=p.id and
   coalesce((project_line_progress(c,l.id,d)->>'accepted_qty')::numeric,0) <
   coalesce((project_line_progress(c,l.id,d)->>'target')::numeric,l.quantity);
 select count(*) into bad from ppm_movements m join ppm_events e on e.id=m.event_id
   where m.company_id=c and m.project_id=p.id and e.kind='receive' and m.bucket='actual' and m.day<=d
   and not exists(select from ppm_events z where z.company_id=c and z.stage='approved' and z.day<=d
     and ((z.kind='return' and z.body->>'original'=e.id::text) or (z.kind='ap' and z.body->>'receipt'=e.id::text)));
 if drafts>0 then reasons:=reasons||'"drafts"'::jsonb; end if;
 if pending>0 then reasons:=reasons||'"pending"'::jsonb; end if;
 if unallocated>0 then reasons:=reasons||'"ap_lines"'::jsonb; end if;
 if unlinked>0 then reasons:=reasons||'"unlinked"'::jsonb; end if;
 if todo>0 then reasons:=reasons||'"evidence"'::jsonb; ops:=ops||'"evidence"'::jsonb; end if;
 if variations>0 then reasons:=reasons||'"changes"'::jsonb; ops:=ops||'"changes"'::jsonb; end if;
 if bad>0 then reasons:=reasons||'"receipts"'::jsonb; end if;
 if outstanding<>0 then reasons:=reasons||'"commitments"'::jsonb; end if;
 if gl_cost<>a-held then reasons:=reasons||'"cost_gap"'::jsonb; end if;
 if gl_rev<>rev then reasons:=reasons||'"rev_gap"'::jsonb; end if;
 if exists(select from projects other where other.company_id=c and other.id<>p.id and other.unit=p.unit
    and other.segment=p.segment and other.state<>'draft' and other.cutover<=d)
  then reasons:=reasons||'"segment_conflict"'::jsonb; end if;
 if missing>0 then ops:=ops||'"delivery"'::jsonb; end if;
 if not exists(select from contract_lines where company_id=c and project_id=p.id)
  and exists(select from wbs_nodes where project_id=p.id and kind='task' and
     coalesce((project_node_progress(c,p.id,id,d)->>'accepted_pct')::numeric,0)<100)
 then ops:=ops||'"delivery"'::jsonb; end if;
 if exists(select from progress_events where company_id=c and project_id=p.id and day>d and state<>'rejected')
    then ops:=ops||'"future"'::jsonb; end if;
 if held<>0 or cip<>0 then fin:=fin||'"unfinished"'::jsonb; end if;
 if lines_left>0 then fin:=fin||'"lines_left"'::jsonb; end if;
 if exists(select from ppm_movements where company_id=c and project_id=p.id and day>d)
 or exists(select from project_proposals where company_id=c and project_id=p.id and day>d and state<>'cancelled')
 or exists(select from pc_history where company_id=c and project_id=p.id and day>d and kind in ('defer','recognize','restore','undo_release','approve_change'))
 or exists(select from finance_journals j cross join lateral jsonb_array_elements(j.document->'lines') x
   where j.company_id=c and j.document->>'unit'=p.unit and x#>>'{codes,4}'=p.segment and (j.document->>'day')::date>d)
 or exists(select from ap_invoices i cross join lateral jsonb_array_elements(i.body->'lines') x
   where i.company_id=c and i.body->>'unit'=p.unit and x#>>'{codes,4}'=p.segment and (i.body->>'day')::date>d)
 then fin:=fin||'"future"'::jsonb; end if;
 return jsonb_build_object('as_of',d,'actual',a,'wip',held,'expensed',a-held,'gl_cost',gl_cost,
   'cost_gap',gl_cost-a+held,'recognized',rev,'gl_revenue',gl_rev,'rev_gap',gl_rev-rev,
   'profit',rev-a+held,'billed',billed,'deferred',deferred,'unbilled',unbilled,'outstanding',ar,
   'commitments',outstanding,'drafts',drafts,'ap_lines',unallocated,'pending',pending,'delivery',missing,
   'receipts',bad,'unlinked',unlinked,'evidence',todo,'changes',variations,'cip',cip,
   'period_issues',reasons,'operational_issues',ops,'financial_issues',fin);
end $$;

-- Enforce the same locks outside the project UI, including batch postings.
create function agronova_private.pc_open(c uuid,p uuid,d date,operational boolean default false)
returns void language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare st pc_status;
begin
 select * into st from pc_status where company_id=c and project_id=p;
 if st.phase='financial' or (operational and st.phase='operational') then raise exception 'pc_closed'; end if;
 if d<=st.through_day then raise exception 'pc_period'; end if;
end $$;
create function agronova_private.pc_gate() returns trigger language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=new.company_id; b jsonb; p uuid; d date; h record;
begin
 if tg_table_name in ('finance_journals','ap_invoices') then
   if tg_table_name='finance_journals' then b:=new.document; else b:=new.body; end if;
   if not exists(select from projects where company_id=c and unit=b->>'unit' and state<>'draft') then return new; end if;
   if not pg_try_advisory_xact_lock(hashtextextended(c::text,119)) then raise exception 'pc_busy'; end if;
   for p in select distinct pr.id from projects pr cross join lateral jsonb_array_elements(b->'lines') part
    where pr.company_id=c and pr.unit=b->>'unit' and pr.segment=part#>>'{codes,4}' and pr.state<>'draft' loop
     perform pc_open(c,p,(b->>'day')::date);
   end loop;
   return new;
 end if;
 perform pg_advisory_xact_lock(hashtextextended(c::text,119));
 if tg_table_name='projects' then
   if new.state='paused' then perform pc_open(c,new.id,null,true); end if;
   return new;
 end if;
 if tg_table_name='ppm_events' then
   if new.stage='rejected' then return new; end if;
   b:=new.body;
   if new.kind in ('reverse','transfer','return','material_return','payroll') and exists(
    select from ppm_movements m join pc_wip x on x.movement_id=m.id where m.company_id=c
     and m.event_id::text=b->>'original' group by m.id having sum(x.delta)<>0 or
     coalesce(sum(x.delta) filter(where x.kind in ('recognize','undo_release')),0)<>0 or max(x.day)>new.day)
    then raise exception 'pc_unwind'; end if;
   for p in select project_id from wbs_nodes where company_id=c and id::text in (b->>'task',b->>'target')
    union select project_id from contract_lines where company_id=c and id::text=b->>'line'
    union select project_id from ppm_movements where company_id=c and event_id::text=b->>'original'
    union select w.project_id from jsonb_array_elements(case when jsonb_typeof(b->'splits')='array' then b->'splits' else '[]' end) i
      join wbs_nodes w on w.company_id=c and w.id::text=i->>'task'
   loop perform pc_open(c,p,new.day); end loop;
   return new;
 end if;
 if tg_table_name='project_rules' then d:=new.effective;
 elsif tg_table_name='ppm_plans' then d:=new.period;
 elsif tg_table_name='ppm_shares' then d:=new.first_day;
 else d:=new.day; end if;
 perform pc_open(c,new.project_id,d,tg_table_name='progress_events');
 return new;
end $$;
create trigger pc_guard before insert or update on finance_journals for each row execute function pc_gate();
create trigger pc_guard before insert or update on ap_invoices for each row execute function pc_gate();
create trigger pc_guard before update of state on projects for each row execute function pc_gate();
create trigger pc_guard before insert or update on progress_events for each row execute function pc_gate();
create trigger pc_guard before insert or update on project_proposals for each row execute function pc_gate();
create trigger pc_guard before insert or update on project_rules for each row execute function pc_gate();
create trigger pc_guard before insert or update of stage on ppm_events for each row execute function pc_gate();
create trigger pc_guard before insert on ppm_movements for each row execute function pc_gate();
create trigger pc_guard before insert on ppm_plans for each row execute function pc_gate();
create trigger pc_guard before insert on ppm_shares for each row execute function pc_gate();

-- 4. Operations may finish while financial work continues. A signed-off
-- financial closure requires a reconciled month and a reviewed final result.
create function agronova_private.pc_run(p projects,b jsonb,who uuid)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=p.company_id; k text:=b->>'kind'; d date:=(b->>'day')::date; last_day date;
 st pc_status; ck jsonb; answer jsonb; rid uuid:=(b->>'request_id')::uuid; prior date; link uuid;
begin
 insert into pc_status(company_id,project_id) values(c,p.id) on conflict do nothing;
 select * into strict st from pc_status where company_id=c and project_id=p.id for update;
 if d is null or d<p.cutover or d>'2199-12-31' or rid is null or
    coalesce(length(btrim(b->>'reason')),0) not between 3 and 500 then raise exception 'pc_fields'; end if;
 if st.phase='financial' and k<>'reopen_finance' then raise exception 'pc_closed'; end if;
 last_day:=(date_trunc('month',d)+interval '1 month - 1 day')::date;
 if k in ('defer','recognize','restore','undo_release') then
    perform pc_open(c,p.id,d);
    answer:=pc_cost(p,b,d,k,rid);
 elsif k in ('variation','approve_change','reject_change') then
    perform pc_open(c,p.id,d,true);
    if k='approve_change' then
     perform pc_open(c,p.id,(select day from pc_history where company_id=c and project_id=p.id and request_id=(b->>'proposal')::uuid),true);
    end if;
    answer:=pc_change(p,b,d,k,rid,who);
 elsif k='close_month' then
    if last_day<=st.through_day or (st.through_day is not null and date_trunc('month',d)::date<>st.through_day+1)
      then raise exception 'pc_sequence'; end if;
    ck:=pc_check(p,last_day);
    if ck->'period_issues'<>'[]'::jsonb then raise exception 'pc_unresolved'; end if;
    update pc_status set through_day=last_day where company_id=c and project_id=p.id;
    answer:=jsonb_build_object('through_day',last_day,'previous',st.through_day,'snapshot',ck);
 elsif k='reopen_month' then
    if st.through_day is distinct from last_day then raise exception 'pc_sequence'; end if;
    select (result->>'previous')::date,request_id into strict prior,link from pc_history
      where company_id=c and project_id=p.id and kind='close_month' and (result->>'through_day')::date=last_day
      order by seq desc limit 1;
    update pc_status set through_day=prior where company_id=c and project_id=p.id;
    answer:=jsonb_build_object('through_day',prior,'previous',last_day,'reverses',link);
 elsif k='complete_work' then
    ck:=pc_check(p,d);
    if st.phase<>'open' or ck->'operational_issues'<>'[]'::jsonb then raise exception 'pc_unresolved'; end if;
    update pc_status set phase='operational',completed=d where company_id=c and project_id=p.id;
    answer:=jsonb_build_object('phase','operational','snapshot',ck);
 elsif k='close_finance' then
    if st.phase<>'operational' or st.completed>last_day or st.through_day is distinct from last_day then raise exception 'pc_sequence'; end if;
    ck:=pc_check(p,last_day);
    if ck->'period_issues'<>'[]'::jsonb or ck->'financial_issues'<>'[]'::jsonb
      or ck->'operational_issues'<>'[]'::jsonb then raise exception 'pc_unresolved'; end if;
    if b->>'reviewed' is distinct from 'true' then raise exception 'pc_review'; end if;
    update pc_status set phase='financial' where company_id=c and project_id=p.id;
    answer:=jsonb_build_object('phase','financial','snapshot',ck);
 elsif k='reopen_finance' and st.phase='financial' then
    update pc_status set phase='operational' where company_id=c and project_id=p.id;
    answer:=jsonb_build_object('phase','operational','through_day',st.through_day);
 elsif k='reopen_work' and st.phase='operational' then
    update pc_status set phase='open',completed=null where company_id=c and project_id=p.id;
    answer:=jsonb_build_object('phase','open','through_day',st.through_day);
 else raise exception 'pc_action'; end if;
 insert into pc_history(company_id,project_id,actor,request_id,kind,day,reason,payload,result)
 values(c,p.id,who,rid,k,d,btrim(b->>'reason'),b,answer);
 return answer;
end $$;

-- Use the same per-company lock as proposal execution and posting. Roll
-- back the preview, then require a fresh match before committing its effect.
create function public.projects_control(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=p_company; p projects; emp public.employees; b jsonb:=p_data-'preview'; h pc_history;
 answer jsonb; preview_ jsonb; d date; rid uuid:=(b->>'request_id')::uuid; n bigint;
begin
 if p_action is null or p_action not in ('pc_check','pc_preview','pc_apply') or
   jsonb_typeof(b) is distinct from 'object' or length(b::text)>8000 then raise exception 'pc_action'; end if;
 select * into emp from public.employees where company_id=c and user_id=auth.uid() and active and role in ('manager','admin') for share;
 if not found then raise exception 'access_denied'; end if;
 perform pg_advisory_xact_lock(hashtextextended(c::text,119));
 select * into p from projects where company_id=c and id=(b->>'project_id')::uuid for update;
 if not found or (emp.role<>'admin' and (p.manager_id<>emp.id or b->>'kind' is distinct from 'variation'))
 then raise exception 'access_denied'; end if;
 if p_action='pc_check' then
   if emp.role<>'admin' then raise exception 'access_denied'; end if;
   d:=(b->>'day')::date;
   if d is null or d<p.cutover then raise exception 'project_date'; end if;
   return pc_check(p,(date_trunc('month',d)+interval '1 month - 1 day')::date);
 end if;
 select * into h from pc_history where company_id=c and request_id=rid;
 if found then
   if h.payload<>b or h.actor<>emp.id or p_action<>'pc_apply' then raise exception 'project_key'; end if;
   return h.result;
 end if;
 if p.state<>'active' then raise exception 'project_locked'; end if;
 select coalesce(max(seq),0) into n from pc_history where company_id=c and project_id=p.id;
 begin
   answer:=pc_run(p,b,emp.id);
   preview_:=jsonb_build_object('seq',n,'version',p.version,'request',b,'effect',answer-'journal'-'new_line'-'new_task');
   if p_action='pc_preview' then raise exception using errcode='P7102',message='preview'; end if;
   if p_data->'preview' is distinct from preview_ then raise exception 'stale'; end if;
 exception when sqlstate 'P7102' then return preview_;
 end;
 return answer;
end $$;

alter function ppm_load(uuid,date,boolean) rename to ppm_load_before_controls;
create function agronova_private.ppm_load(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with input as (select ppm_load_before_controls(c,d,is_admin) v)
 select v||pc_reports(c,d,v)||jsonb_build_object('controls',true,
 'holds',case when is_admin then coalesce((select jsonb_agg(to_jsonb(s) order by s.day desc,s.movement) from pc_sources(c,d) s),'[]') else '[]'::jsonb end,
 'control_status',coalesce((select jsonb_agg(to_jsonb(s)-'company_id') from pc_status s where company_id=c),'[]'),
 'control_history',coalesce((select jsonb_agg((to_jsonb(h)-'company_id')||jsonb_build_object('by_name',emp.name) order by h.seq desc)
    from pc_history h join public.employees emp on emp.company_id=c and emp.id=h.actor where h.company_id=c
    and (is_admin or h.kind in ('variation','approve_change','reject_change'))),'[]'))
 from input
$$;
revoke all on function pc_sources(uuid,date),pc_cost(projects,jsonb,date,text,uuid),pc_adjust(jsonb,numeric),
 pc_reports(uuid,date,jsonb),pc_change(projects,jsonb,date,text,uuid,uuid),pc_check(projects,date),
 pc_open(uuid,uuid,date,boolean),pc_gate(),pc_run(projects,jsonb,uuid),ppm_load(uuid,date,boolean),
 ppm_load_before_controls(uuid,date,boolean),public.projects_control(uuid,text,jsonb)
 from public,anon,authenticated,service_role;
grant execute on function public.projects_control(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
