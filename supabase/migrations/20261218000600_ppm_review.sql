begin;
set local search_path=pg_catalog,agronova_private,pg_temp;

-- Contract ownership and pivot evidence stay with the issuing project.
-- Read-only funding links let receiving projects navigate the same contract.
alter function project_load(uuid,uuid,date) rename to project_load_owner;
create function agronova_private.project_load(c uuid,p uuid,as_of date)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 select project_load_owner(c,p,as_of)||jsonb_build_object('shared',coalesce((
  select jsonb_agg(jsonb_build_object('line_id',f.line_id,'code',f.code,'project_id',f.project_id,'task_id',f.task_id,
   'owner_id',f.owner_id,'contract_id',f.contract_id,'amount',f.amount::text,'first_day',f.first_day,'last_day',f.last_day))
  from ppm_funding f where company_id=c and event_id is not null and (p is null or project_id=p or owner_id=p)),'[]'))
$$;

-- A designated approver must actually approve a contract asset rule.
create function agronova_private.ppm_asset_approval() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if new.state='approved' and new.rule->>'revenue'='asset' and current_setting('agronova.project_assets',true) is distinct from 'sandbox'
 and new.approved_by is distinct from (new.rule->>'reviewer_id')::uuid then raise exception 'access_denied'; end if;
 return new;
end $$;
create trigger ppm_rule_reviewer before update on project_rules for each row execute function ppm_asset_approval();

create function agronova_private.ppm_reverse_receipt(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare src ppm_events; c uuid:=e.company_id; orig ppm_events; pol ppm_events; receipt ar_items;
 delta bigint; j bigint; ar jsonb; u text;
begin
 if coalesce(length(btrim(e.body->>'reason')),0)<3 then raise exception 'ppm_reason'; end if;
 select * into src from ppm_events where company_id=c and stage='approved' and kind='collect'
  and id=(e.body->>'original')::uuid and day<=e.day;
 select * into strict orig from ppm_events where company_id=c and id=(src.body->>'original')::uuid;
 select * into strict pol from ppm_events where company_id=c and id=(src.result->>'policy')::uuid;
 select * into receipt from ar_items where company_id=c and id=(src.result->>'document')::bigint and not reversed;
 if not found or not exists(select from ppm_features where company_id=c and feature='trade') then raise exception 'ppm_locked'; end if;
 select profile->>'unit' into strict u from ar_customers where company_id=c and id=receipt.customer_id;
 ar:=public.finance_ar(c,'ar_reverse',jsonb_build_object('id',receipt.id,'version',receipt.version,
  'body',jsonb_build_object('number',e.ref,'day',e.day,'description',e.body->>'reason')));
 perform public.finance_workspace(c,'post',jsonb_build_object('id',ar->'journal_id','version',1));
 delta:=(src.result->>'difference')::bigint;
 if delta<>0 then j:=ppm_journal(e,u,jsonb_build_array(op_line(pol.body->'cash',-delta),
   op_line(case when delta>0 then pol.body->'gain' else pol.body->'loss' end,delta))); end if;
 return jsonb_build_object('line',src.result->'line','policy',pol.id,'document',ar->'id','journal',ar->'journal_id',
 'adjustment',j,'invoice',orig.id,'transaction',-(src.result->>'transaction')::bigint,
 'gross',-(src.result->>'gross')::bigint,'difference',-delta,'quote',src.result->'quote');
end $$;
alter function ppm_execute(ppm_events) rename to ppm_capital_cycle;
create function agronova_private.ppm_execute(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; t wbs_nodes; result_ jsonb;
begin
 if e.kind='reverse_receipt' then return ppm_reverse_receipt(e); end if;
 if e.kind='profile' then
   t:=ppm_task(c,(b->>'task')::uuid,e.day);
   if (b->>'purpose' in ('customer','internal','capital') and length(btrim(b->>'site')) between 1 and 100
    and length(btrim(b->>'reason')) between 3 and 300) is not true then raise exception 'ppm_fields'; end if;
   return jsonb_build_object('project_id',t.project_id,'site',b->>'site','purpose',b->>'purpose');
 end if;
 if e.kind='fund' and exists(select from ppm_events where company_id=c and kind='policy' and stage='approved'
   and body->>'line'=b->>'line' and body->>'feature'='methods') then raise exception 'ppm_locked'; end if;
 result_:=ppm_capital_cycle(e);
 if exists(select from ppm_movements m join ppm_funds f on f.company_id=m.company_id and f.task_id=m.task_id
   and f.period=date_trunc('month',m.day) and f.category=m.category
   where m.event_id=e.id and f.budget is null and m.amount>0 and m.bucket<>'capitalized'
   and exists(select from ppm_plans a where a.company_id=c and a.project_id=m.project_id and a.kind='cost'
     and a.control_mode='block' and a.period=f.period)) then
   if coalesce(length(btrim(b->>'override')),0)<5 then raise exception 'ppm_funds'; end if;
   result_:=result_||'{"warning":"ppm_funds"}';
 end if;
 return result_;
end $$;

-- One row per task and period, with booked project costs separate from CIP.
create function agronova_private.ppm_monthly(c uuid,d date)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with posted as (select f.project_id,f.task_id,date_trunc('month',z.day)::date period,
   ppm_part(f,sum(z.billed)) billed,ppm_part(f,sum(z.recognized)) recognized
   from ppm_documents z join ppm_funding f on f.line_id=z.line_id
   where z.company_id=c and z.journal_status='final' and z.day<=d
   group by f,f.project_id,f.task_id,date_trunc('month',z.day)),
 sales as (select project_id,task_id,period,sum(billed) billed,sum(recognized) recognized from posted group by 1,2,3),
 spend as (select project_id,task_id,date_trunc('month',day)::date period,sum(amount) actual
   from ppm_movements where company_id=c and day<=d and bucket in ('actual','overhead') group by 1,2,3),
 amounts as (select project_id,task_id,period,coalesce(billed,0) billed,coalesce(recognized,0) recognized,
  coalesce(actual,0) actual,coalesce(recognized,0)-coalesce(actual,0) profit
  from sales full join spend using(project_id,task_id,period))
 select coalesce(jsonb_agg(to_jsonb(x)||jsonb_build_object('margin',round(profit*100/nullif(recognized,0),2),
   'site',p.site,'purpose',p.purpose) order by x.period desc),'[]')
 from amounts x left join lateral (select result->>'site' site,result->>'purpose' purpose from ppm_events
   where company_id=c and kind='profile' and stage='approved' and result->>'project_id'=x.project_id::text
   and day<least(x.period+interval '1 month',d+1) order by day desc,created_at desc limit 1) p on true
$$;
alter function ppm_summary(uuid,date,boolean) rename to ppm_performance;
create function agronova_private.ppm_summary(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 select ppm_performance(c,d,is_admin)||jsonb_build_object('monthly',ppm_monthly(c,d),
 'exceptions',case when is_admin then coalesce((select jsonb_agg(x) from (
   select 'ap' kind,i.body->>'number' ref,i.body->>'day' as day,i.journal_id,j.status,ord distribution,(l->>'net')::bigint amount
    from ap_invoices i cross join lateral jsonb_array_elements(i.body->'lines') with ordinality v(l,ord)
    left join finance_journals j on j.id=i.journal_id where i.company_id=c and (i.body->>'day')::date<=d
     and exists(select from projects where company_id=c and segment=l#>>'{codes,4}' and unit=i.body->>'unit')
     and not exists(select from ppm_events where company_id=c and kind='ap' and stage='approved'
      and (body->>'invoice')::bigint=i.id and (body->>'distribution')::int=ord)
   union all select 'receive',i.code,i.body->>'day',i.journal_id,j.status,1,(i.body->>'cost')::bigint
    from ppm_events r join finance_items i on i.company_id=r.company_id and i.id=(r.result->>'item')::bigint
    join finance_journals j on j.id=i.journal_id where r.company_id=c and r.kind='receive' and r.day<=d
     and not exists(select from ppm_events where company_id=c and stage='approved' and
       ((kind='ap' and body->>'receipt'=r.id::text) or (kind='return' and body->>'original'=r.id::text)))
   union all select 'AR',z.doc_id::text,z.day::text,z.journal_id,coalesce(z.journal_status,'draft'),1,z.billed+z.recognized
   from ppm_documents z where z.company_id=c and z.day<=d and coalesce(z.journal_status,'draft')='draft'
  )x),'[]') else '[]' end)
$$;
revoke all on function project_load(uuid,uuid,date),ppm_execute(ppm_events),ppm_reverse_receipt(ppm_events),
 ppm_monthly(uuid,date),ppm_summary(uuid,date,boolean),ppm_asset_approval() from public,anon,authenticated,service_role;
commit;
