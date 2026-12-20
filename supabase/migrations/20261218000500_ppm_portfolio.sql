begin;
set local search_path=pg_catalog,agronova_private,pg_temp;
create function agronova_private.ppm_capitalize(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; m ppm_movements; p projects; book finance_items; asset finance_items;
 a jsonb; op jsonb; lines_ jsonb:='[]'; remaining bigint; spent bigint:=0; amt bigint; src ppm_events;
begin
 if not exists(select from ppm_features where company_id=c and feature='cip') then raise exception 'ppm_disabled'; end if;
 select * into src from ppm_events where company_id=c and id=(b->>'original')::uuid and stage='approved'
  and day<=e.day and kind in ('ap','material','equipment','transport','site','subcontract','labor');
 select * into strict m from ppm_movements where event_id=src.id and bucket='cip' and task_id=(b->>'task')::uuid;
 select * into strict p from projects where id=m.project_id and state='active';
 select * into book from finance_items where company_id=c and kind='book' and code=b->>'book' and body->>'unit'=p.unit;
 if not found or m.codes is distinct from book.body->'clearing' then raise exception 'ppm_cip'; end if;
 select m.amount-coalesce(sum(amount),0) into remaining from ppm_movements where company_id=c and bucket='capitalized'
 and details->>'source'=m.id::text;
 if (b->>'remaining')::bigint is distinct from remaining then raise exception 'stale'; end if;
 for a in select * from jsonb_array_elements(b->'assets') loop
   amt:=ppm_positive(a->>'cost'); spent:=spent+amt;
   if spent>remaining then raise exception 'ppm_cip'; end if;
   op:=public.finance_operations(c,'op_add',jsonb_build_object('body',a||jsonb_build_object('book',book.code,
    'day',e.day,'project',p.code,'comments','PPM '||src.ref,'queue','ready')));
   select * into strict asset from finance_items where company_id=c and id=(op->>'id')::bigint;
   if asset.body->'clearing' is distinct from m.codes then raise exception 'ppm_cip'; end if;
   op:=public.finance_operations(c,'op_post',op||'{"body":{}}');
   perform public.finance_operations(c,'op_final',op||'{"body":{}}');
   insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,journal_id,codes,details)
    values(c,e.id,p.id,m.task_id,e.day,m.category,m.expenditure,'capitalized',amt,(op->>'journal_id')::bigint,m.codes,
     jsonb_build_object('source',m.id,'asset',asset.id,'number',a->>'number','book',book.code));
   lines_:=lines_||op;
 end loop;
 if spent=0 then raise exception 'ppm_cip'; end if;
 return jsonb_build_object('assets',lines_,'amount',spent,'remaining',remaining-spent);
end $$;
alter function ppm_execute(ppm_events) rename to ppm_commercial;
create function agronova_private.ppm_execute(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare r jsonb;
begin
 if e.kind='capitalize' then return ppm_capitalize(e); end if;
 r:=ppm_commercial(e);
 if exists(select from ppm_movements x where x.event_id=e.id and x.bucket='cip'
   and (not exists(select from ppm_features where company_id=e.company_id and feature='cip')
    or not exists(select from finance_items i where i.company_id=e.company_id and i.kind='book'
      and i.body->'clearing'=x.codes))) then raise exception 'ppm_cip'; end if;
 return r;
end $$;

-- Allocate posted commercial documents once. Cumulative rounding avoids
-- losing the last minor unit across funding shares.
create function agronova_private.ppm_part(f ppm_funding,x numeric)
returns numeric language sql immutable set search_path='' as $$
 select round(x*f.upper_bound/f.ceiling)-round(x*(f.upper_bound-f.amount)/f.ceiling)
$$;
create view agronova_private.ppm_documents as
 select l.company_id,l.line_id,l.day,l.doc_id,l.journal_id,l.journal_status,l.kind,
 l.billed,l.recognized,case when l.ar_kind='invoice' then l.deferred else 0 end as deferred,
 case l.kind when 'asset' then l.amount when 'settlement' then -l.amount else 0 end as unbilled,
 0::bigint as retention,0::bigint as tax,
 case when l.ar_kind='invoice' then coalesce((select sum(a.amount) from ar_applications a join ar_items r
   on r.company_id=a.company_id and r.id=a.source_id where a.company_id=l.company_id and a.target_id=l.doc_id
   and r.kind='receipt' and not r.reversed and r.journal_status='final'),0) else 0 end as collections
 from project_ledger l
 union all
 select x.company_id,(x.result->>'line')::uuid,x.day,(x.result->>'document')::bigint,(x.result->>'journal')::bigint,
 coalesce(j.status,'released'),x.kind,coalesce((x.result->>'net')::bigint,0),coalesce((x.result->>'net')::bigint,0),0,0,
 case when x.kind='release' then -(x.result->>'released')::bigint else coalesce((x.result->>'retained')::bigint,0) end,
 coalesce((x.result->>'tax')::bigint,0),case when x.kind in ('collect','reverse_receipt') then (x.result->>'gross')::bigint else 0 end
 from ppm_events x left join finance_journals j on j.company_id=x.company_id and j.id=(x.result->>'journal')::bigint
 where x.stage='approved' and x.kind in ('invoice','credit','release','collect','reverse_receipt');
revoke all on ppm_documents from public,anon,authenticated,service_role;

create function agronova_private.ppm_report(c uuid,d date)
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
   pl.revenue_budget,pl.pv,coalesce(ar.rev,0) recognized,coalesce(ar.billed,0) billed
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
alter function ppm_summary(uuid,date,boolean) rename to ppm_operating;
create function agronova_private.ppm_summary(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 select ppm_operating(c,d,is_admin)||ppm_report(c,d)||jsonb_build_object('books',coalesce((select jsonb_agg(code)
  from finance_items where company_id=c and kind='book'),'[]'),'features',coalesce((select jsonb_agg(feature)
   from ppm_features where company_id=c),'[]'))
$$;
revoke all on function ppm_execute(ppm_events),ppm_capitalize(ppm_events),ppm_part(ppm_funding,numeric),
 ppm_report(uuid,date),ppm_summary(uuid,date,boolean) from public,anon,authenticated,service_role;
commit;
