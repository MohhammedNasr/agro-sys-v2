-- Show the originating project on AR invoices without rewriting documents.
begin;
set local lock_timeout = '4s';
set local statement_timeout = '30s';

create function agronova_private.ar_invoice_project(c uuid, doc_id_ bigint)
returns jsonb language plpgsql stable security invoker set search_path='' as $origin$
declare
  line_ uuid;
begin
  -- A manually entered opening item may be linked later for reconciliation.
  -- Only a generated document takes Projects as its source.
  select p.line_id into line_
  from agronova_private.project_ar_sources s
  join agronova_private.project_proposals p on p.company_id=s.company_id and p.id=s.proposal_id
  where s.company_id=c and s.doc_id=doc_id_
    and p.kind in ('invoice','settlement') and p.snapshot->>'opening' is distinct from 'true';

  -- The optional funding workflow creates its own approved AR invoices.
  if line_ is null and to_regclass('agronova_private.ppm_events') is not null then
    select (e.result->>'line')::uuid into line_
    from agronova_private.ppm_events e
    where e.company_id=c and e.stage='approved' and e.kind='invoice'
      and e.result->>'document'=doc_id_::text;
  end if;
  if line_ is null then return null; end if;

  return (
    select jsonb_build_object('project_code',p.code,'project_name',p.name,
      'contract',k.reference,'line_code',l.code,'line_name',l.name)
    from agronova_private.contract_lines l
    join agronova_private.projects p on p.company_id=l.company_id and p.id=l.project_id
    join public.contracts k on k.company_id=l.company_id and k.id=l.contract_id
    where l.company_id=c and l.id=line_
  );
end $origin$;
revoke all on function agronova_private.ar_invoice_project(uuid,bigint)
  from public,anon,authenticated,service_role;

-- Extend only the ar_documents projection. Keep the deployed role checks,
-- pagination, grants and all writes in the existing finance_ar RPC intact.
do $upgrade$
declare
  rpc regprocedure:='public.finance_ar(uuid,text,jsonb)'::regprocedure;
  definition text:=pg_get_functiondef(rpc);
  original constant text:='reversed,applications from agronova_private.ar_items';
  enriched constant text:=$fields$reversed,applications,
        case when kind='invoice' then agronova_private.ar_invoice_project(p_company,id) end as project_origin
        from agronova_private.ar_items$fields$;
begin
  if cardinality(string_to_array(definition,original))<>2 or position('project_origin' in definition)>0 then
    raise exception 'Unexpected AR document query. Review before applying.';
  end if;
  execute replace(definition,original,enriched);
end $upgrade$;
commit;
