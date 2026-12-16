begin;
-- A repeated scan remains auditable without changing the times on the daily sheet.
create or replace view public.wf_days with(security_invoker=true) as
with ordered as (
 select e.*,lag(happened) over(partition by site_id,worker_id,day,direction order by happened,id) previous_same
 from public.wf_events e
), scans as (
 select *, previous_same is null or happened-previous_same>interval '2 minutes' as effective
 from ordered
), totals as (
 select company_id,site_id,worker_id,day,count(*) event_count,
 min(happened) filter(where direction='in' and effective) first_in,max(happened) filter(where direction='out' and effective) last_out,
 min(happened) filter(where direction='out' and effective) earliest_out,max(happened) filter(where direction='in' and effective) latest_in,
 count(*) filter(where not effective) repeats,
 count(*) filter(where direction='in' and effective) ins,
 count(*) filter(where direction='out' and effective) outs,
 bool_or(flagged) flagged from scans group by company_id,site_id,worker_id,day
), reviews as (
 select distinct on (site_id,worker_id,day) * from public.wf_reviews order by site_id,worker_id,day,reviewed_at desc,id desc
)
select w.company_id,w.site_id,w.id worker_id,w.name,w.code,coalesce(t.day,r.day) as day,concat_ws(' ',w.name,w.code) search_text,
case when r.event_count=coalesce(t.event_count,0) then r.first_in else t.first_in end first_in,
case when r.event_count=coalesce(t.event_count,0) then r.last_out else t.last_out end last_out,
coalesce(t.event_count,0) event_count,coalesce(t.repeats,0) repeats,
case when r.event_count=coalesce(t.event_count,0) then r.status
 when r.id is not null or t.flagged or t.ins>1 or t.outs>1 or t.earliest_out<t.latest_in or t.ins=0 then 'conflict'
 when t.outs=0 then 'open' else 'complete' end status, r.reason
from totals t full join reviews r using(company_id,site_id,worker_id,day)
join public.wf_workers w on w.id=coalesce(t.worker_id,r.worker_id);
notify pgrst,'reload schema';
commit;
