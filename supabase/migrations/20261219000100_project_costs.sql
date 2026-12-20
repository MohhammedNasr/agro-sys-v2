-- Extend the existing approval, retry, preview and journal controls.
begin;
set local search_path=pg_catalog,agronova_private,pg_temp;
set local lock_timeout='4s';

-- Existing posted expenses are allocated analytically, never re-posted.
-- AP and project-created journals have their own controlled source routes.
create view agronova_private.ppm_gl_sources as
 select j.company_id, j.id journal_id, i.pos distribution,
   j.document->>'unit' as unit, j.document->>'source' as source,
   j.document->>'ref' as ref, j.document->>'day' as day,
   i.line->'codes' codes, i.line->>'note' note,
   (i.line->>'dr')::bigint-(i.line->>'cr')::bigint as amount
 from finance_journals j join finance_setup s using(company_id)
 cross join lateral jsonb_array_elements(j.document->'lines') with ordinality i(line,pos)
 where j.status='final' and j.document->>'source' in ('GL','FA','CM')
 and j.document->>'kind'<>'opening' and j.document->>'ref' not like 'PPM/%'
 and not j.document ? 'ap_invoice_id'
 and s.config->'values'->'2'->(i.line#>>'{codes,2}')->>1='Expense'
 and exists(select from projects p where p.company_id=j.company_id
    and p.unit=j.document->>'unit' and p.segment=i.line#>>'{codes,4}' and p.state='active')
 and not exists(select from ppm_movements m where m.company_id=j.company_id and m.journal_id=j.id
   and (m.expenditure<>'gl' or m.details->>'line'=i.pos::text));
revoke all on ppm_gl_sources from public,anon,authenticated,service_role;
create unique index ppm_gl_once on ppm_events(company_id,((body->>'journal_id')::bigint),
 ((body->>'distribution')::bigint)) where kind='gl' and stage='approved';

-- An optional device must belong to the commercial line of the task
-- (including an internal stage). Corrections follow the original allocation.
alter table ppm_movements add column pivot_id uuid;
create function agronova_private.ppm_device_guard() returns trigger
language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare e ppm_events; device uuid;
begin
 select * into strict e from ppm_events where company_id=new.company_id and id=new.event_id;
 if e.kind in ('ap','gl','material','labor','site','transport','subcontract','equipment') then
   device:=nullif(e.body->>'device','')::uuid;
 elsif e.kind in ('reverse','transfer') then
   select pivot_id into device from ppm_movements where company_id=new.company_id
     and id=coalesce(new.details->>'reversal_of',new.details->>'transfer_of')::bigint;
 elsif e.kind in ('material_return','payroll') then
   select pivot_id into device from ppm_movements where company_id=new.company_id
     and event_id=(e.body->>'original')::uuid and bucket='actual' limit 1;
 end if;
 if device is not null and not exists(
   select from wbs_nodes w join contract_lines l on l.company_id=w.company_id
     and l.id=coalesce(w.line_id,w.stage_line_id)
   join install_pivots pv on pv.company_id=l.company_id and pv.contract_id=l.contract_id
   where w.company_id=new.company_id and w.project_id=new.project_id and w.id=new.task_id and pv.id=device)
 then raise exception 'ppm_device'; end if;
 new.pivot_id:=device;
 return new;
end $$;
create trigger ppm_device_link before insert on ppm_movements for each row execute function ppm_device_guard();

alter function ppm_execute(ppm_events) rename to ppm_process;
create function agronova_private.ppm_execute(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare b jsonb:=e.body; t wbs_nodes; src ppm_gl_sources; cat text; funds ppm_funds; res jsonb;
begin
 if e.kind<>'gl' then return ppm_process(e); end if;
 t:=ppm_task(e.company_id,(b->>'task')::uuid,e.day);
 select g.* into src from ppm_gl_sources g join projects p on p.company_id=g.company_id
   and p.segment=g.codes->>4 and p.unit=g.unit
 where g.company_id=e.company_id and p.id=t.project_id and g.day=e.day::text
   and g.journal_id=(b->>'journal_id')::bigint and g.distribution=(b->>'distribution')::bigint;
 if not found or src.amount=0 then raise exception 'ppm_source'; end if;
 cat:=coalesce(nullif(btrim(b->>'category'),''),'Direct');
 if length(cat)>80 then raise exception 'ppm_fields'; end if;
 insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,
  bucket,amount,journal_id,codes,details)
 values(e.company_id,e.id,t.project_id,t.id,e.day,cat,'gl','actual',src.amount,src.journal_id,src.codes,
  jsonb_build_object('line',src.distribution,'source',src.source,'description',src.note));
 select * into strict funds from ppm_funds where company_id=e.company_id and task_id=t.id
    and period=date_trunc('month',e.day) and category=cat;
 res:=jsonb_build_object('amount',src.amount,'journal',src.journal_id);
 if src.amount>0 and (funds.available<0 or (funds.budget is null and exists(
   select from ppm_plans where company_id=e.company_id and project_id=t.project_id and period=funds.period
   and kind='cost' and control_mode='block'))) then
   if coalesce(funds.control_mode,'block')='block' and coalesce(length(btrim(b->>'override')),0)<5
     then raise exception 'ppm_funds'; end if;
   res:=res||jsonb_build_object('warning','ppm_funds','available',funds.available);
 end if;
 return res;
end $$;

-- Unit margin is available only when posted, acceptance-based revenue
-- exactly reconciles to approved device deliveries at the contract price.
-- Never spread the invoice, shared costs or partial recognition over devices.
create function agronova_private.ppm_cost_margins(c uuid,d date)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with expense as (
   select m.project_id,l.contract_id,l.id line_id,m.pivot_id,sum(m.amount) actual
   from ppm_movements m join wbs_nodes w on w.id=m.task_id and w.company_id=c
   left join contract_lines l on l.id=coalesce(w.line_id,w.stage_line_id) and l.company_id=c
   where m.company_id=c and m.day<=d and m.bucket in ('actual','overhead')
   group by 1,2,3,4),
 sales as (
   select f.project_id,f.contract_id,f.line_id,f.event_id,l.price,
     ppm_part(f,coalesce(a.rev,0)) recognized, ppm_part(f,coalesce(a.billed,0)) billed,
     a.from_acceptance
   from ppm_funding f join contract_lines l on l.id=f.line_id and l.company_id=c
   left join lateral (
     select sum(z.recognized) rev,sum(z.billed) billed,
       bool_and(coalesce(r.rule->>'evidence'='accept' and z.kind='recognition',false))
          filter(where z.recognized<>0) from_acceptance
     from ppm_documents z left join project_ledger g on g.company_id=c and g.line_id=z.line_id and g.doc_id=z.doc_id
       left join project_proposals p on p.company_id=c and p.id=g.proposal_id
       left join project_rules r on r.company_id=c and r.id=p.rule_id
     where z.company_id=c and z.line_id=f.line_id and z.journal_status='final' and z.day<=d
   ) a on true where f.company_id=c),
 accepted as (
   select e.project_id,e.contract_id,e.line_id,u.pivot_id
   from progress_events e join event_units u on u.company_id=c and u.event_id=e.id
   where e.company_id=c and e.kind='accept' and e.state='approved' and e.day<=d and e.line_id is not null
   group by 1,2,3,4 having sum(u.effect)=1),
 earned as (
   select x.project_id,x.contract_id,x.line_id,x.pivot_id,
     case when s.from_acceptance and count(*) over(partition by x.line_id)*s.price=s.recognized
       then s.price end recognized
   from accepted x join sales s using(project_id,contract_id,line_id) where s.event_id is null),
 units as (
   select project_id,contract_id,line_id,pivot_id,coalesce(actual,0) actual,recognized
   from (select * from expense where pivot_id is not null) a
   full join earned using(project_id,contract_id,line_id,pivot_id)),
 contracts_ as (
   select project_id,contract_id,coalesce(billed,0) billed,coalesce(recognized,0) recognized,
      coalesce(actual,0) actual,coalesce(shared,0) shared
   from (select project_id,contract_id,sum(billed) billed,sum(recognized) recognized from sales group by 1,2) s
   full join (select project_id,contract_id,sum(actual) actual,sum(actual) filter(where pivot_id is null) shared
      from expense group by 1,2) e using(project_id,contract_id))
 select jsonb_build_object(
   'contracts_cost',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('contract',k.reference,
    'profit',recognized-actual,'margin',round(100*(recognized-actual)/nullif(recognized,0),2)) order by k.reference)
    from contracts_ x left join public.contracts k on k.company_id=c and k.id=x.contract_id),'[]'),
   'devices_cost',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('contract',k.reference,'code',l.code,
    'device',u.code,'profit',recognized-actual,'margin',round(100*(recognized-actual)/nullif(recognized,0),2))
    order by k.reference,u.code) from units x join install_pivots u on u.company_id=c and u.id=x.pivot_id
    join contract_lines l on l.company_id=c and l.id=x.line_id
    join public.contracts k on k.company_id=c and k.id=x.contract_id),'[]'))
$$;

alter function ppm_load(uuid,date,boolean) rename to ppm_load_base;
create function agronova_private.ppm_load(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with base as (select ppm_load_base(c,d,is_admin) val)
 select val||ppm_cost_margins(c,d)||jsonb_build_object(
 'as_of',d,
 'invoices',coalesce((select jsonb_agg(z||jsonb_build_object('unit',i.body->>'unit',
   'segment',l.part#>>'{codes,4}','account_type',s.config->'values'->'2'->(l.part#>>'{codes,2}')->>1,
   'supplier',j.document->>'party','codes',l.part->'codes') order by i.id desc,(z->>'distribution')::int)
   from jsonb_array_elements(val->'invoices') z
   join ap_invoices i on i.company_id=c and i.id=(z->>'id')::bigint
   join finance_journals j on j.company_id=c and j.id=i.journal_id
   join finance_setup s on s.company_id=c
   cross join lateral (select i.body->'lines'->((z->>'distribution')::int-1) part) l
   where is_admin and (i.body->>'day')::date<=d),'[]'),
 'gl_sources',case when is_admin then coalesce((select jsonb_agg((to_jsonb(g)-'company_id')||
   jsonb_build_object('segment',g.codes->>4) order by g.day desc,g.journal_id,g.distribution)
   from ppm_gl_sources g where g.company_id=c and g.day::date<=d),'[]') else '[]' end,
 'costs',coalesce((select jsonb_agg(z||jsonb_build_object('device',p.code) order by n)
    from jsonb_array_elements(val->'costs') with ordinality entries(z,n)
    left join install_pivots p on p.company_id=c and p.id=(z->>'pivot_id')::uuid),'[]')
 ) from base
$$;
revoke all on function ppm_device_guard(),ppm_execute(ppm_events),ppm_cost_margins(uuid,date),
 ppm_load(uuid,date,boolean),ppm_load_base(uuid,date,boolean),ppm_process(ppm_events)
 from public,anon,authenticated,service_role;
notify pgrst,'reload schema';
commit;
