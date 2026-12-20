begin;

-- An acquisition uses cost and clearing now, and expense and reserve later.
-- Validate all four combinations before the asset leaves the editable queue.
create or replace function agronova_private.op_validate_asset(cfg jsonb,b jsonb)
returns void language plpgsql set search_path='' as $$
begin
  if (length(btrim(b->>'number')) between 1 and 60 and length(btrim(b->>'description')) between 1 and 160
    and length(btrim(b->>'location')) between 1 and 120 and length(btrim(b->>'category')) between 1 and 60
    and b->>'units' ~ '^[1-9][0-9]{0,5}$' and b->>'life' ~ '^[1-9][0-9]{0,2}$'
    and b->>'day' ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$'
    and b->>'cost' ~ '^[1-9][0-9]{0,14}$' and b->>'residual' ~ '^(0|[1-9][0-9]{0,14})$'
    -- Every monthly journal needs at least one minor currency unit.
    and (b->>'cost')::bigint-(b->>'residual')::bigint >= (b->>'life')::int
    and (not b ? 'received' or (b->>'day')::date>=(b->>'received')::date)) is not true
    then raise exception 'op_asset'; end if;
  perform (b->>'day')::date;
  perform agronova_private.ar_account(cfg,b->>'unit',b->'costAccount','Asset');
  perform agronova_private.ar_account(cfg,b->>'unit',b->'clearing','Asset');
  perform agronova_private.ar_account(cfg,b->>'unit',b->'reserve','Asset');
  perform agronova_private.ar_account(cfg,b->>'unit',b->'expense','Expense');
end $$;

-- Final posting can come from either FA or GL. The GL line checks already
-- cover cost and clearing. Recheck the two accounts absent from those lines.
create function agronova_private.asset_final_guard() returns trigger
language plpgsql set search_path='' as $$
begin
  perform agronova_private.ar_account(s.config,i.body->>'unit',i.body->'reserve','Asset'),
          agronova_private.ar_account(s.config,i.body->>'unit',i.body->'expense','Expense')
    from agronova_private.finance_items i
    join agronova_private.finance_setup s on s.company_id=i.company_id
    where i.company_id=new.company_id and i.kind='asset' and i.journal_id=new.id;
  return new;
end $$;
create trigger asset_final_guard before update of status on agronova_private.finance_journals
  for each row when (old.status='draft' and new.status='final'
    and new.document->>'source'='FA' and new.document ? 'operation_id')
  execute function agronova_private.asset_final_guard();

-- The operation RPC holds the company lock and updates the asset before
-- adding the event. Check the last committed schedule, including prior events.
create function agronova_private.asset_event_guard() returns trigger
language plpgsql set search_path='' as $$
declare
  used int := (old.body->>'months')::int;
  remaining int := (old.body->>'life')::int-used;
begin
  if exists (
    select from agronova_private.finance_items e
    left join agronova_private.finance_journals j
      on j.company_id=e.company_id and j.id=e.journal_id
    where e.company_id=old.company_id and e.kind='event' and e.parent_id=old.id
      and e.body->>'action' is distinct from 'move' and j.status is distinct from 'final'
  ) then raise exception 'op_locked'; end if;

  -- Moving lastDay beyond a due month makes its depreciation impossible.
  -- Allow changes and retirement during the due month, including month end.
  if remaining>0 and (new.body->>'lastDay')::date >=
      date_trunc('month',(old.body->>'day')::timestamp)+make_interval(months=>used+1)
    then raise exception 'op_sequence'; end if;
  if new.body->>'cost' is distinct from old.body->>'cost' and
      (new.body->>'cost')::bigint-(old.body->>'accumulated')::bigint-(old.body->>'residual')::bigint < remaining
    then raise exception 'op_asset'; end if;
  return new;
end $$;
create trigger asset_event_guard before update of body on agronova_private.finance_items
  for each row when (old.kind='asset' and old.state='posted')
  execute function agronova_private.asset_event_guard();

revoke all on function agronova_private.op_validate_asset(jsonb,jsonb),
  agronova_private.asset_final_guard(),agronova_private.asset_event_guard()
  from public,anon,authenticated;

commit;
