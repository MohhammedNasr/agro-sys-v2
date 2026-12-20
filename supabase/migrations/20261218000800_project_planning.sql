-- Optional monetary planning integration, installed only after PPM and task plans.
begin;
set local lock_timeout='4s';
set local statement_timeout='30s';
set local search_path=pg_catalog,agronova_private,pg_temp;

-- Keep existing time-phased monetary budgets intact. For explicit plans
-- spread the task baseline by the scheduled quantities or milestone weights.
create or replace function agronova_private.ppm_report(c uuid,d date)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with commercial as (
  select f.project_id,f.task_id,f.line_id,f.contract_id,f.code,f.amount allocation,f.ceiling,f.first_day,f.last_day,
   f.owner_id,f.event_id,project_line_progress(c,f.line_id,d) progress,
   ppm_part(f,coalesce(a.billed,0)) billed,ppm_part(f,coalesce(a.rev,0)) recognized,
   ppm_part(f,coalesce(a.deferred,0)) deferred,ppm_part(f,coalesce(a.unbilled,0)) unbilled,
   ppm_part(f,coalesce(a.retention,0)) retention,ppm_part(f,coalesce(a.tax,0)) tax,
   ppm_part(f,coalesce(a.collections,0)) collections,ppm_part(f,coalesce(a.pending,0)) unposted,
   coalesce(a.documents,'[]') documents
  from ppm_funding f left join lateral (
   select sum(billed) filter(where journal_status='final') billed,sum(recognized) filter(where journal_status='final') rev,
    sum(billed-recognized+unbilled) filter(where journal_status='final') deferred,sum(unbilled) filter(where journal_status='final') unbilled,
    sum(retention) retention,sum(tax) tax,sum(collections) collections,
    sum(billed+case when billed=0 then recognized else 0 end) filter(where journal_status is distinct from 'final') pending,
    jsonb_agg(to_jsonb(z)-'company_id' order by day,doc_id) documents
    from ppm_documents z where z.company_id=c and z.line_id=f.line_id and z.day<=d) a on true
  where f.company_id=c),
 balances as (
  select w.id task_id,w.project_id,w.name task,p.code project,project_node_progress(c,p.id,w.id,d) progress,
   coalesce(m.direct,0) direct,coalesce(m.overhead,0) overhead,coalesce(m.actual,0) actual,coalesce(m.cip,0) cip,
   coalesce(m.committed,0) committed,coalesce(m.reserved,0) reserved,pl.budget,pl.baseline,pl.etc,pl.sales,
   pl.revenue_budget,case when w.plan_method='time' then pl.pv
     else round(pl.baseline*project_task_planned(w,d)/100) end pv,coalesce(ar.rev,0) recognized,coalesce(ar.billed,0) billed
  from wbs_nodes w join projects p on p.id=w.project_id
  left join lateral (select sum(amount) filter(where bucket in ('actual','overhead')) actual,
   sum(amount) filter(where bucket='actual') direct,sum(amount) filter(where bucket='overhead') overhead,
   sum(amount) filter(where bucket='committed') committed,sum(amount) filter(where bucket='reserved') reserved,
   sum(case when bucket='cip' then amount when bucket='capitalized' then -amount else 0 end) cip
   from ppm_movements where company_id=c and task_id=w.id and day<=d) m on true
  left join lateral (select sum(budget) budget,sum(baseline) baseline,sum(etc) etc,sum(sales) sales,
    sum(revenue_budget) revenue_budget,
    round(sum(baseline * case when period<date_trunc('month',d) then 1 when period>d then 0
     else extract(day from d)/extract(day from period+interval '1 month - 1 day') end)) pv
    from ppm_funds where company_id=c and task_id=w.id) pl on true
  left join lateral (select sum(recognized) rev,sum(billed) billed from commercial where task_id=w.id) ar on true
  where w.company_id=c and w.kind='task' and p.state in ('active','paused')),
 metrics as (select *,round(baseline*(progress->>'accepted_pct')::numeric/100) ev,
  actual+etc eac,recognized-actual profit,budget-actual-coalesce((select sum(amount) from ppm_movements where company_id=c
     and task_id=balances.task_id and bucket='cip' and day<=d),0)-committed-reserved available
  from balances)
 select jsonb_build_object('funding',coalesce((select jsonb_agg(to_jsonb(r)) from commercial r),'[]'),
 'portfolio',coalesce((select jsonb_agg(to_jsonb(z)||jsonb_build_object(
  'margin',round(100*profit/nullif(recognized,0),2),'forecast_profit',sales-eac,'forecast_variance',baseline-eac,
  'cv',ev-actual,'sv',ev-pv,'cpi',round(ev/nullif(actual,0),4),'spi',round(ev/nullif(pv,0),4))) from metrics z),'[]'))
$$;

commit;
