begin;
set local search_path=pg_catalog,agronova_private,pg_temp;

-- Versioned effective-dated rates, rules, availability and approved effort.
create unique index ppm_rate_date on ppm_events(company_id,(body->>'task'),(body->>'type'),
 (coalesce(body->>'resource','')),(coalesce(body->>'component','')),kind,day)
 where stage='approved' and kind in ('rate','burden','type');
create unique index ppm_field_key on ppm_events(company_id,lower(ref))
 where stage='approved' and kind in ('labor','equipment','transport','material','site','subcontract','payroll','material_return');

create function agronova_private.ppm_field(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare b jsonb:=e.body; c uuid:=e.company_id; k text:=e.kind; t wbs_nodes; pr projects; cfg jsonb;
 src ppm_events; m ppm_movements; rule_ jsonb; rt jsonb; comp record; components jsonb:='[]';
 kind_ text:=coalesce(b->>'type',k); qty numeric; ot numeric; rate_ numeric; cost bigint; j bigint; fee bigint;
 total bigint:=0; exp jsonb; off_ jsonb; cat text; lines_ jsonb; z jsonb; rsrc text:=nullif(btrim(b->>'resource'),'');
begin
 select config into strict cfg from finance_setup where company_id=c;
 if k in ('material_return','payroll') then
   select * into src from ppm_events where company_id=c and id=(b->>'original')::uuid and day<=e.day
    and stage='approved' and kind=case when k='payroll' then 'labor' else 'material' end;
   select * into m from ppm_movements where event_id=src.id and bucket='actual';
   if not found or exists(select from ppm_events where company_id=c and id<>e.id and stage='approved'
     and kind in ('payroll','transfer','reverse') and (body->>'original')::uuid=src.id)
     then raise exception 'ppm_locked'; end if;
   t:=ppm_task(c,m.task_id,e.day); exp:=m.codes; off_:=m.details->'offset'; cat:=m.category; rsrc:=m.resource;
   kind_:=src.kind;
   if k='payroll' then
     cost:=ppm_positive(b->>'amount')-m.amount; qty:=0;
     if coalesce(length(btrim(b->>'reason')),0)<3 then raise exception 'ppm_reason'; end if;
     if cost=0 then return jsonb_build_object('amount',0,'matched',m.journal_id); end if;
   else
     qty:=-(b->>'quantity')::numeric;
     select coalesce(-sum(quantity),0) into ot from ppm_movements
      where company_id=c and details->>'original'=src.id::text and bucket='actual';
     if (qty<0 and scale(qty)<=6 and ot-qty<=m.quantity) is not true then raise exception 'ppm_quantity'; end if;
     cost:=round(m.amount*ot/m.quantity)-round(m.amount*(ot-qty)/m.quantity);
   end if;
 else
   t:=ppm_task(c,(b->>'task')::uuid,e.day);
 end if;
 select * into strict pr from projects where id=t.project_id;
 if k in ('type','rate','burden') then
   if (kind_ in ('labor','material','equipment','subcontract','site','transport')) is not true
     or exists(select from ppm_movements where company_id=c and task_id=t.id and day>=e.day and expenditure=kind_)
     then raise exception 'ppm_locked'; end if;
   if k='type' then
     if (length(btrim(b->>'category')) between 1 and 80 and length(btrim(b->>'uom')) between 1 and 30
       and b#>>'{expense,4}'=pr.segment and b->>'chargeable' in ('true','false')
       and (b->>'end')::date between e.day and t.end_date and b->>'offset_type' in ('Asset','Liability')
       and b->'expense'<>b->'offset') is not true then raise exception 'ppm_fields'; end if;
     perform ar_account(cfg,pr.unit,b->'expense',case when b->>'capital'='true' then 'Asset' else 'Expense' end);
     perform ar_account(cfg,pr.unit,b->'offset',b->>'offset_type');
   elsif k='rate' then
     if rsrc is null or kind_<>'labor' or ((b->>'overtime')::numeric between 1 and 5) is not true
       then raise exception 'ppm_fields'; end if;
     perform ppm_positive(b->>'rate');
   else
     if (length(btrim(b->>'component')) between 1 and 60 and (b->>'percent')::numeric between 0 and 100
       and b#>>'{expense,4}'=pr.segment) is not true then raise exception 'ppm_fields'; end if;
     perform ar_account(cfg,pr.unit,b->'expense','Expense'); perform ar_account(cfg,pr.unit,b->'offset','Liability');
   end if;
   return jsonb_build_object('task',t.id,'type',kind_);
 end if;
 if src.id is null then
   if b ? 'invoice' or b ? 'supplier' or exists(select from ap_invoices where company_id=c
       and lower(body->>'number')=lower(e.ref)) then raise exception 'ppm_duplicate'; end if;
   select body into rule_ from ppm_events where company_id=c and kind='type' and stage='approved'
    and day<=e.day and body->>'task'=t.id::text and body->>'type'=k order by day desc limit 1;
   if (rule_->>'chargeable'='true' and (rule_->>'end')::date>=e.day) is not true then raise exception 'ppm_type'; end if;
   qty:=(b->>'quantity')::numeric; ot:=coalesce((b->>'overtime')::numeric,0);
   if (qty>0 and qty<1e9 and scale(qty)<=6 and ot between 0 and qty and scale(ot)<=6) is not true
     then raise exception 'ppm_quantity'; end if;
   if k='labor' then
     select body into rt from ppm_events where company_id=c and kind='rate' and stage='approved' and day<=e.day
      and body->>'task'=t.id::text and body->>'resource'=rsrc and body->>'type'=k order by day desc limit 1;
     if not found or b ? 'rate' or qty>24 then raise exception 'ppm_rate'; end if;
     rate_:=(rt->>'rate')::numeric; cost:=round(rate_*(qty-ot+ot*(rt->>'overtime')::numeric));
   else
     if k='material' and (coalesce(length(btrim(b->>'inventory')),0)=0 or coalesce(length(btrim(b->>'valuation')),0)=0)
       then raise exception 'ppm_fields'; end if;
     rate_:=ppm_positive(b->>'rate'); cost:=round(rate_*qty);
   end if;
   exp:=rule_->'expense'; off_:=rule_->'offset'; cat:=btrim(rule_->>'category'); kind_:=k;
 end if;
 if cost=0 then raise exception 'ppm_amount'; end if;
 lines_:=jsonb_build_array(op_line(exp,cost),op_line(off_,-cost));
 if src.id is null then
   for comp in select distinct on (body->>'component') body from ppm_events where company_id=c
    and kind='burden' and stage='approved' and day<=e.day and body->>'task'=t.id::text and body->>'type'=k
    order by body->>'component',day desc loop
    fee:=round(cost*(comp.body->>'percent')::numeric/100);
    if fee>0 then components:=components||jsonb_build_object('rule',comp.body,'amount',fee); end if;
   end loop;
 elsif k='material_return' then
   for comp in select * from ppm_movements where event_id=src.id and bucket='overhead' loop
     fee:=round(comp.amount*ot/m.quantity)-round(comp.amount*(ot-qty)/m.quantity);
     if fee<>0 then components:=components||jsonb_build_object('rule',comp.details,'amount',fee); end if;
   end loop;
 end if;
 for z in select * from jsonb_array_elements(components) loop
   fee:=(z->>'amount')::bigint; total:=total+fee;
   lines_:=lines_||jsonb_build_array(op_line(z#>'{rule,expense}',fee),op_line(z#>'{rule,offset}',-fee));
 end loop;
 j:=ppm_journal(e,pr.unit,lines_);
 insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,quantity,resource,journal_id,codes,details)
 values(c,e.id,t.project_id,t.id,e.day,cat,kind_,case when rule_->>'capital'='true' then 'cip' else 'actual' end,
   cost,qty,rsrc,j,exp,jsonb_build_object('offset',off_,'uom',rule_->'uom','billable',rule_->'billable',
    'rate',rate_,'original',src.id,'currency',cfg#>>'{ledger,currency}','inventory',b->'inventory'));
 insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,journal_id,codes,details)
 select c,e.id,t.project_id,t.id,e.day,cat,kind_,'overhead',(part->>'amount')::bigint,j,part#>'{rule,expense}',part->'rule'
 from jsonb_array_elements(components) part;
 return jsonb_build_object('journal',j,'amount',cost,'overhead',total,'total',cost+total);
end $$;

-- Availability windows are closed intervals. Assignments consume one
-- window. Reassignment replaces the booking and preserves the original.
create view agronova_private.ppm_capacity as
 select a.company_id,a.id,a.ref,a.body->>'resource' resource,a.body->>'skill' skill,a.body->>'site' site,
 a.day,(a.body->>'end')::date last_day,(a.body->>'hours')::numeric capacity,coalesce(s.booked,0) booked,
 greatest(coalesce(s.booked,0)-(a.body->>'hours')::numeric,0) excess,
 round(100*coalesce(s.booked,0)/(a.body->>'hours')::numeric,2) utilization,
 (select coalesce(sum(quantity),0) from ppm_movements where company_id=a.company_id and resource=a.body->>'resource'
 and expenditure in ('labor','equipment') and day between a.day and (a.body->>'end')::date) actual_hours
 from ppm_events a left join lateral (select sum((x.body->>'hours')::numeric) booked from ppm_events x
  where x.company_id=a.company_id and x.kind='assign' and x.stage='approved' and x.body->>'capacity'=a.id::text
  and not exists(select from ppm_events y where y.company_id=a.company_id and y.kind='assign'
   and y.stage='approved' and y.body->>'original'=x.id::text)) s on true
 where a.kind='capacity' and a.stage='approved';
revoke all on ppm_capacity from public,anon,authenticated,service_role;
create function agronova_private.ppm_staff(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; h numeric:=(b->>'hours')::numeric;
 t wbs_nodes; cap ppm_capacity; finish date:=(b->>'end')::date;
begin
 if (finish>=e.day and finish<=e.day+366 and h>0 and h<=24*(1+finish-e.day) and scale(h)<=4) is not true
  then raise exception 'ppm_quantity'; end if;
 if e.kind='capacity' then
  if (b->>'type' in ('person','crew','equipment') and length(btrim(b->>'resource'))>0 and length(btrim(b->>'skill'))>0
   and length(btrim(b->>'site'))>0 and b->>'calendar' in ('weekdays','daily')) is not true
   or exists(select from ppm_capacity a where a.company_id=c and a.id<>e.id and a.resource=b->>'resource'
    and a.day<=finish and a.last_day>=e.day) then raise exception 'ppm_capacity'; end if;
  return jsonb_build_object('hours',h);
 end if;
 t:=ppm_task(c,(b->>'task')::uuid,e.day);
 select * into cap from ppm_capacity where company_id=c and id=(b->>'capacity')::uuid and day<=e.day and last_day>=finish;
 if not found or finish>t.end_date then raise exception 'ppm_capacity'; end if;
 if b ? 'original' and (not exists(select from ppm_events where company_id=c and kind='assign'
  and id=(b->>'original')::uuid and stage='approved') or exists(select from ppm_events where company_id=c and id<>e.id
   and kind='assign' and stage='approved' and body->>'original'=b->>'original') or coalesce(length(btrim(b->>'reason')),0)<3)
   then raise exception 'ppm_locked'; end if;
 if b ? 'predecessor' and not exists(select from wbs_nodes where company_id=c and id=(b->>'predecessor')::uuid
    and kind='task' and end_date<e.day and id<>t.id) then raise exception 'ppm_dependency'; end if;
 return jsonb_build_object('excess',cap.excess,'booked',cap.booked,'resource',cap.resource);
end $$;
alter function agronova_private.ppm_summary(uuid,date,boolean) rename to ppm_financials;
create function agronova_private.ppm_summary(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 select ppm_financials(c,d,is_admin)||jsonb_build_object('capacity',
  coalesce((select jsonb_agg(to_jsonb(a)-'company_id') from ppm_capacity a where company_id=c),'[]'))
$$;
create or replace function agronova_private.ppm_execute(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare out_ jsonb; f record; msg text;
begin
 case
 when e.kind='ap' then out_:=ppm_ap(e);
 when e.kind in ('reverse','transfer') then out_:=ppm_correct(e);
 when e.kind in ('budget','budget_transfer','forecast') then out_:=ppm_plan(e);
 when e.kind in ('reserve','order','receive','cancel','return') then out_:=ppm_purchase(e);
 when e.kind in ('capacity','assign') then out_:=ppm_staff(e);
 when e.kind in ('rate','type','burden','labor','material','material_return','transport','equipment','subcontract','site','payroll') then out_:=ppm_field(e);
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
revoke all on function ppm_field(ppm_events),ppm_staff(ppm_events),ppm_summary(uuid,date,boolean)
 from public,anon,authenticated,service_role;
commit;
