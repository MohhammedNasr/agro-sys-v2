begin;
set local search_path=pg_catalog,agronova_private,pg_temp;
create table agronova_private.ppm_plans (
 company_id uuid not null, event_id uuid not null, project_id uuid not null, task_id uuid not null,
 period date not null, category text not null check(length(category) between 1 and 80),
 kind text not null check(kind in ('cost','revenue','etc','sales')), revision int not null,
 amount bigint not null check(amount>=0 and amount<1000000000000000),
 control_mode text not null check(control_mode in ('advisory','block')),
 primary key(company_id,task_id,period,category,kind,revision),
 foreign key(company_id,project_id,task_id) references wbs_nodes(company_id,project_id,id),
 foreign key(company_id,event_id) references ppm_events(company_id,id));
alter table ppm_plans enable row level security;
revoke all on ppm_plans from public,anon,authenticated,service_role;

create view agronova_private.ppm_funds as
 with revisions as (select *,first_value(amount) over w original,row_number() over w seq,
 count(*) over(partition by company_id,task_id,period,category,kind) n from ppm_plans
 window w as (partition by company_id,task_id,period,category,kind order by revision)),
 plans as (select company_id,project_id,task_id,period,category,
 max(amount) filter(where kind='cost') budget,max(original) filter(where kind='cost') baseline,
 max(control_mode) filter(where kind='cost') control_mode,max(amount) filter(where kind='revenue') revenue_budget,
 max(amount) filter(where kind='etc') etc,max(amount) filter(where kind='sales') sales,
 jsonb_object_agg(kind,revision) revisions from revisions where seq=n group by 1,2,3,4,5),
 costs as (select company_id,project_id,task_id,date_trunc('month',day)::date period,category,
 sum(amount) filter(where bucket in ('actual','cip')) direct,sum(amount) filter(where bucket='overhead') overhead,
 sum(amount) filter(where bucket='reserved') reserved,sum(amount) filter(where bucket='committed') committed,
 sum(amount) filter(where bucket='cip')-coalesce(sum(amount) filter(where bucket='capitalized'),0) cip
 from ppm_movements group by 1,2,3,4,5)
 select company_id,project_id,task_id,period,category,baseline,budget,control_mode,revenue_budget,coalesce(direct,0) direct,
 coalesce(overhead,0) overhead,coalesce(reserved,0) reserved,coalesce(committed,0) committed,
 coalesce(direct,0)+coalesce(overhead,0) actual,coalesce(cip,0) cip,
 budget-coalesce(direct,0)-coalesce(overhead,0)-coalesce(reserved,0)-coalesce(committed,0) available,
 etc,coalesce(direct,0)+coalesce(overhead,0)+etc eac,sales,revisions
 from plans full join costs using(company_id,project_id,task_id,period,category);
revoke all on ppm_funds from public,anon,authenticated,service_role;

create function agronova_private.ppm_plan(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare b jsonb:=e.body; c uuid:=e.company_id; t wbs_nodes; t2 wbs_nodes; rev int; k text;
 cat text:=coalesce(btrim(b->>'category'),'Direct'); mon date:=date_trunc('month',e.day);
 amt bigint; prior ppm_plans; target ppm_plans; mode_ text;
begin
 t:=ppm_task(c,(b->>'task')::uuid,e.day);
 k:=case when e.kind='forecast' then coalesce(b->>'basis','etc') else coalesce(b->>'basis','cost') end;
 if (e.kind='forecast')<>(k in ('etc','sales')) then raise exception 'ppm_plan'; end if;
 select * into prior from ppm_plans where company_id=c and task_id=t.id and period=mon
 and category=cat and kind=k order by revision desc limit 1;
 rev:=coalesce(prior.revision,0)+1;
 if rev-1 is distinct from (b->>'revision')::int then raise exception 'stale'; end if;
 if rev>1 and coalesce(length(btrim(b->>'reason')),0)<3 then raise exception 'ppm_reason'; end if;
 amt:=case when b->>'amount'='0' then 0 else ppm_positive(b->>'amount') end;
 if b ? 'quantity' and ((b->>'quantity')::numeric>0 and round((b->>'quantity')::numeric*ppm_positive(b->>'rate'))=amt)
   is not true then raise exception 'ppm_amount'; end if;
 mode_:=coalesce(b->>'control',prior.control_mode,'advisory');
 if e.kind='budget_transfer' then
   t2:=ppm_task(c,(b->>'target')::uuid,e.day);
   select * into target from ppm_plans where company_id=c and task_id=t2.id and period=mon
    and category=cat and kind=k order by revision desc limit 1;
   if t.id=t2.id or amt<=0 or prior.amount is null or amt>prior.amount or
     coalesce(target.revision,0) is distinct from (b->>'target_revision')::int then raise exception 'ppm_plan'; end if;
   insert into ppm_plans values(c,e.id,t2.project_id,t2.id,mon,cat,k,coalesce(target.revision,0)+1,
     coalesce(target.amount,0)+amt,coalesce(target.control_mode,prior.control_mode));
   amt:=prior.amount-amt; mode_:=prior.control_mode;
 end if;
 insert into ppm_plans values(c,e.id,t.project_id,t.id,mon,cat,k,rev,amt,mode_);
 return jsonb_build_object('amount',amt,'revision',rev);
end $$;

-- Keep project PRs on their controlled route. Nonproject Operations is unchanged.
create function agronova_private.ppm_procure_guard() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if new.kind in ('order','receipt') and exists(select from ppm_events where company_id=new.company_id
  and kind in ('reserve','order') and (result->>'item')::bigint=new.parent_id) and
 not exists(select from ppm_events where company_id=new.company_id and stage='approved' and result is null
  and kind=case when new.kind='order' then 'order' else 'receive' end and ref=new.code)
 then raise exception 'ppm_controlled'; end if;
 return new;
end $$;
create trigger ppm_guard before insert on finance_items for each row execute function ppm_procure_guard();

create function agronova_private.ppm_purchase(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; t wbs_nodes; p projects; cat text;
 prev ppm_events; itm finance_items; j bigint; qty bigint; amt bigint; k text; r jsonb; parent jsonb;
begin
 if e.kind='reserve' then
   t:=ppm_task(c,(b->>'task')::uuid,e.day);
   select * into strict p from projects where id=t.project_id;
   cat:=coalesce(btrim(b->>'category'),'Direct');
   if b#>>'{expense,4}' is distinct from p.segment then raise exception 'project_segment'; end if;
   qty:=ppm_positive(b->>'units'); amt:=qty*ppm_positive(b->>'price');
   r:=public.finance_operations(c,'op_pr',jsonb_build_object('body',b||jsonb_build_object('code',e.ref,'type','service',
    'unit',p.unit,'project',p.code)));
   k:='reserved';
 else
   select * into prev from ppm_events where company_id=c and stage='approved' and id=(b->>'original')::uuid
    and day<=e.day and date_trunc('month',day)=date_trunc('month',e.day);
   select * into itm from finance_items where company_id=c and id=(prev.result->>'item')::bigint for update;
   if not found or itm.version is distinct from (b->>'item_version')::int then raise exception 'stale'; end if;
   t:=ppm_task(c,(prev.result->>'task')::uuid,e.day); cat:=prev.result->>'category';
   parent:=jsonb_build_object('id',itm.id,'version',itm.version,'body',b||jsonb_build_object('code',e.ref));
   qty:=(itm.body->>'units')::bigint-coalesce((itm.body->>'receivedUnits')::bigint,0);
   if e.kind='order' and prev.kind='reserve' then
     r:=public.finance_operations(c,'op_order',parent); k:='committed';
   elsif e.kind='receive' and prev.kind='order' then
     qty:=ppm_positive(b->>'units');
     r:=public.finance_operations(c,'op_receive',parent);
     perform public.finance_operations(c,'op_final',r||'{"body":{}}'::jsonb);
     j:=(r->>'journal_id')::bigint; k:='actual';
   elsif e.kind='cancel' and prev.kind in ('order','reserve') and itm.state='open'
     and length(btrim(b->>'reason'))>=3 then
     update finance_items set state='cancelled',version=version+1,updated_by=auth.uid(),updated_at=now() where id=itm.id;
     r:='{}';
   elsif e.kind='return' and prev.kind='receive' and length(btrim(b->>'reason'))>=3 then
     if exists(select from ppm_events where company_id=c and stage='approved' and id<>e.id
       and ((kind='ap' and (body->>'receipt')::uuid=prev.id) or (kind='return' and (body->>'original')::uuid=prev.id)))
       then raise exception 'ppm_locked'; end if;
     qty:=(itm.body->>'units')::bigint;
     j:=ppm_journal(e,itm.body->>'unit',pf_lines(itm.body->'offset',itm.body->'expense',(itm.body->>'cost')::bigint));
     r:='{}'; k:='actual'; qty:=-qty;
   else raise exception 'ppm_locked'; end if;
   amt:=qty*(itm.body->>'price')::bigint;
   if e.kind<>'return' then
     insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,quantity,details)
     values(c,e.id,t.project_id,t.id,e.day,cat,'purchase',case when itm.kind='pr' then 'reserved' else 'committed' end,
       -amt,-qty,jsonb_build_object('released',prev.id));
   end if;
 end if;
 if k is not null then
   insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,quantity,journal_id,codes,details)
    values(c,e.id,t.project_id,t.id,e.day,cat,'purchase',k,amt,qty,j,coalesce(itm.body->'expense',b->'expense'),
     jsonb_build_object('item',r->'id','parent',prev.id));
 end if;
 return jsonb_build_object('item',r->'id','version',r->'version','task',t.id,'category',cat,'amount',amt,'journal',j);
end $$;

create or replace function agronova_private.ppm_execute(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare out_ jsonb; f record; msg text;
begin
 case
 when e.kind='ap' then out_:=ppm_ap(e);
 when e.kind in ('reverse','transfer') then out_:=ppm_correct(e);
 when e.kind in ('budget','budget_transfer','forecast') then out_:=ppm_plan(e);
 when e.kind in ('reserve','order','receive','cancel','return') then out_:=ppm_purchase(e);
 else raise exception 'unknown_action'; end case;
 for f in select * from ppm_funds v where company_id=e.company_id and available<0 and
  (exists(select from ppm_movements where event_id=e.id and task_id=v.task_id and category=v.category
    and date_trunc('month',day)=v.period group by task_id having sum(amount)>0)
   or exists(select from ppm_plans where event_id=e.id and task_id=v.task_id and category=v.category
    and period=v.period and kind='cost')) loop
   msg:='ppm_funds';
   if f.control_mode='block' and coalesce(length(btrim(e.body->>'override')),0)<5 then raise exception 'ppm_funds'; end if;
   out_:=out_||jsonb_build_object('warning',msg,'available',f.available);
 end loop;
 return out_;
end $$;
create or replace function agronova_private.ppm_summary(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 select jsonb_build_object('funds',coalesce((select jsonb_agg(to_jsonb(f)-'company_id') from ppm_funds f
 where company_id=c and period<=d),'[]'),'purchases',coalesce((select jsonb_agg(jsonb_build_object(
 'id',x.id,'ref',x.ref,'kind',x.kind,'version',i.version,'state',i.state,'amount',x.result->'amount'))
 from ppm_events x join finance_items i on i.company_id=x.company_id and i.id=(x.result->>'item')::bigint
 where x.company_id=c and x.kind in ('reserve','order','receive')),'[]'))
$$;
revoke all on function ppm_plan(ppm_events),ppm_purchase(ppm_events),ppm_procure_guard()
 from public,anon,authenticated,service_role;
commit;
