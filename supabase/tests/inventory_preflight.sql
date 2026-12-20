-- Read-only compatibility check. Returns schema flags only.
with defs as (
 select pg_get_functiondef(to_regprocedure('public.finance_periods(uuid,text,jsonb)')) p,
 pg_get_functiondef(to_regprocedure('agronova_private.ppm_field(agronova_private.ppm_events)')) m
)
select coalesce(position('selected_module not in (''GL'',''AR'',''AP'',''FA'',''CM'')' in p)>0
 and position('''first'',p.is_first)' in p)>0,false) as periods_ready,
 coalesce(position('rate_:=ppm_positive(b->>''rate''); cost:=round(rate_*qty);' in m)>0,false) as project_cost_ready,
 exists(select 1 from pg_trigger where tgrelid=to_regclass('agronova_private.finance_items')
  and tgname='asset_book_guard' and tgenabled='O' and tgfoid=to_regprocedure('agronova_private.asset_book_guard()')) as asset_guard_ready,
 exists(select 1 from pg_constraint where conrelid=to_regclass('agronova_private.finance_periods')
  and conname='finance_periods_module_check') as module_check_ready,
 not exists(select 1 from unnest(array['repairs','finance_setup','finance_journals','ap_suppliers','ap_invoices','wbs_nodes',
 'install_pivots','projects','contract_lines','ppm_events']) t(n) where to_regclass('agronova_private.'||n) is null) as tables_ready,
 not exists(select 1 from unnest(array['finance_workspace','finance_operations','finance_ap','projects_ppm']) t(n)
  where to_regprocedure('public.'||n||'(uuid,text,jsonb)') is null) as apis_ready,
 to_regclass('agronova_private.inv_stores') is null and to_regprocedure('public.inventory_workspace(uuid,text,jsonb)') is null as new_install
from defs;
