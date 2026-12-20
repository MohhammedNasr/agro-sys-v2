begin;

-- A requisition proposes a supplier. The buyer confirms or replaces the
-- name on the PO. Existing orders and asset receipts already use body.supplier.
-- A dedicated RPC prevents an older server from silently dropping the name.
create or replace function public.procurement_requisition(p_company uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  suggested jsonb := p_data #> '{body,supplier}';
  supplier_name text := nullif(btrim(p_data #>> '{body,supplier}'), '');
  saved jsonb;
begin
  if (suggested is not null and jsonb_typeof(suggested) not in ('string','null'))
     or length(supplier_name) > 160 then
    raise exception 'invalid_pr_supplier';
  end if;
  -- Reuse the authorization, company lock, period and line validations.
  -- Both writes are part of this transaction. There is no intermediate draft.
  saved := public.finance_operations(p_company, 'op_pr', p_data #- '{body,supplier}');
  if supplier_name is not null then
    update agronova_private.finance_items
       set body = jsonb_set(body, '{supplier}', to_jsonb(supplier_name))
     where company_id = p_company and kind = 'pr' and state = 'open'
       and id = (saved->>'id')::bigint and created_by = auth.uid();
    if not found then raise exception 'op_invalid'; end if;
  end if;
  return saved;
end $$;
revoke all on function public.procurement_requisition(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.procurement_requisition(uuid,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
