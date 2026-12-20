begin;
set local search_path=pg_catalog,agronova_private,pg_temp;
-- A transfer between two tasks on the same account carries the original
-- journal. Only a change in the accounting combination creates a new GL event.
create or replace function agronova_private.ppm_correct(e agronova_private.ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; src ppm_events; m ppm_movements; j bigint;
 t wbs_nodes; cfg jsonb; u text; lines_ jsonb:='[]'; dest jsonb; amt numeric:=0;
begin
 select * into src from ppm_events where company_id=c and id=(b->>'original')::uuid
 and kind in ('ap','labor','material','equipment','transport','subcontract','site','transfer')
 and stage='approved' and day<=e.day;
 if not found or src.body ? 'receipt' or coalesce(length(btrim(b->>'reason')),0)<3
  or exists(select from ppm_events where company_id=c and kind in ('reverse','transfer','material_return','capitalize','payroll')
    and id<>e.id and stage='approved' and (body->>'original')::uuid=src.id)
 then raise exception 'ppm_locked'; end if;
 select config into strict cfg from finance_setup where company_id=c;
 if e.kind='transfer' then t:=ppm_task(c,(b->>'task')::uuid,e.day); end if;
 for m in select * from ppm_movements where event_id=src.id and amount>0 loop
   if m.bucket not in ('actual','overhead') then raise exception 'ppm_locked'; end if;
   select unit into strict u from projects where company_id=c and id=m.project_id and state='active';
   if e.kind='transfer' then
     if t.id=m.task_id then raise exception 'ppm_locked'; end if;
     select jsonb_set(m.codes,'{4}',to_jsonb(segment)) into strict dest from projects
       where company_id=c and id=t.project_id and unit=u;
   elsif src.kind in ('ap','transfer') then
     dest:=b->'offset';
     perform ar_account(cfg,u,dest,'Expense');
     if dest=m.codes then raise exception 'ppm_locked'; end if;
   else dest:=m.details->'offset'; end if;
   amt:=amt+m.amount;
   if dest<>m.codes then lines_:=lines_||pf_lines(dest,m.codes,m.amount); end if;
 end loop;
 if amt<=0 then raise exception 'ppm_locked'; end if;
 if jsonb_array_length(lines_)>0 then j:=ppm_journal(e,u,lines_);
 else j:=(select journal_id from ppm_movements where event_id=src.id and amount>0 limit 1); end if;
 insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,
  quantity,resource,journal_id,codes,details)
 select c,e.id,project_id,task_id,e.day,category,expenditure,bucket,-amount,-quantity,resource,j,codes,
  details||jsonb_build_object('reversal_of',id) from ppm_movements where event_id=src.id and amount>0;
 if e.kind='transfer' then
   insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,
    quantity,resource,journal_id,codes,details)
   select c,e.id,t.project_id,t.id,e.day,category,expenditure,bucket,amount,quantity,resource,j,
    jsonb_set(codes,'{4}',to_jsonb(p.segment)),details||jsonb_build_object('transfer_of',m0.id)
    from ppm_movements m0 join projects p on p.id=t.project_id where m0.event_id=src.id and m0.amount>0;
 end if;
 return jsonb_build_object('journal',j,'amount',case when e.kind='reverse' then -amt else 0 end);
end $$;


-- Block re-import into a second commercial line, even by opening review.
create function agronova_private.ppm_ar_origin() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if exists(select from ppm_events where company_id=new.company_id and stage='approved'
   and kind in ('invoice','collect','credit','reverse_receipt') and result->>'document'=new.doc_id::text)
 then raise exception 'ppm_duplicate'; end if;
 return new;
end $$;
create trigger ppm_one_ar_source before insert on project_ar_sources
 for each row execute function ppm_ar_origin();

-- For a PO asset, use receipt transfer. The invoice reference must not
-- independently enter the PPM capitalization queue.
create function agronova_private.ppm_asset_origin() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if tg_table_name='finance_items' then
   if new.kind='receipt' and new.body->>'type'='asset' and length(btrim(new.body->>'invoice'))>0
    and exists(select from ppm_movements m join ppm_events e on e.id=m.event_id
      where m.company_id=new.company_id and m.bucket='cip' and e.kind='ap'
      and lower(m.details->>'number')=lower(btrim(new.body->>'invoice'))) then raise exception 'ppm_duplicate'; end if;
 elsif new.bucket='cip' and new.expenditure='ap' and exists(select from finance_items where company_id=new.company_id
    and kind='receipt' and body->>'type'='asset' and lower(btrim(body->>'invoice'))=lower(new.details->>'number'))
   then raise exception 'ppm_duplicate'; end if;
 return new;
end $$;
create trigger ppm_receipt_route before insert on finance_items for each row execute function ppm_asset_origin();
create trigger ppm_cip_route before insert on ppm_movements for each row execute function ppm_asset_origin();

-- When accrual and payable share a company, a supplier invoice remains
-- authoritative. Never allow the same source key in an external batch.
create function agronova_private.ppm_external_origin() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if exists(select from ppm_events where company_id=new.company_id and stage='approved'
  and kind in ('site','subcontract','transport','equipment','material') and lower(ref)=lower(btrim(new.body->>'number')))
   then raise exception 'ppm_duplicate'; end if;
 return new;
end $$;
create trigger ppm_external_source before insert or update of body on ap_invoices
 for each row execute function ppm_external_origin();

-- Reconcile by journal and account rather than counting every movement as
-- a separate accounting entry. Unassigned AP lines remain separately visible.
create view agronova_private.ppm_reconcile as
 with movements as (
 select company_id,journal_id,codes,sum(case when bucket='capitalized' then -amount else amount end) assigned
 from ppm_movements where journal_id is not null
 group by company_id,journal_id,codes)
 select m.company_id,m.journal_id,m.codes,j.document->>'ref' ref,j.document->>'day' as day,
 j.status,m.assigned,coalesce(g.net,0) booked,m.assigned-coalesce(g.net,0) difference
 from movements m join finance_journals j on j.company_id=m.company_id and j.id=m.journal_id
 left join lateral (select sum((row_->>'dr')::bigint-(row_->>'cr')::bigint) net
   from jsonb_array_elements(j.document->'lines') row_ where row_->'codes'=m.codes) g on true;
revoke all on ppm_reconcile from public,anon,authenticated,service_role;
alter function ppm_summary(uuid,date,boolean) rename to ppm_balances;
create function agronova_private.ppm_summary(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 with data as (select ppm_balances(c,d,is_admin) x)
 select case when is_admin then jsonb_set(x,'{exceptions}',(x->'exceptions')||
   coalesce((select jsonb_agg((to_jsonb(r)-'company_id')||jsonb_build_object('kind','GL','amount',difference))
      from ppm_reconcile r where company_id=c and day::date<=d and (difference<>0 or status<>'final')),'[]'))
   else x end from data
$$;
revoke all on function ppm_ar_origin(),ppm_asset_origin(),ppm_external_origin(),ppm_summary(uuid,date,boolean)
 from public,anon,authenticated,service_role;
commit;
