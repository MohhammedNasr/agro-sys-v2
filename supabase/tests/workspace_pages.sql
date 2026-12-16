begin;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

do $$
declare
  company uuid := (select id from public.companies where code = 'MAIN');
  selected uuid := gen_random_uuid();
  contract uuid := gen_random_uuid();
  entry uuid := gen_random_uuid();
  page jsonb;
begin
  perform public.create_company(selected, 'شركة مَزارِع', 'SPEED-DEMO');
  page := public.workspace_snapshot(selected,true);
  if page->'company'->>'id' is distinct from selected::text or page->'member'->>'role' <> 'admin'
      or page->>'multiple' is distinct from 'true' then raise exception 'Invalid workspace snapshot'; end if;
  if (select count(*) from public.search_companies('مزارع') where id=selected) <> 1
    then raise exception 'Wrong company search'; end if;
  perform public.create_contract(contract,company,'FILTER-1','موقع رقم ١٠','العميل','installation','active','نطاق','2026-11-19',null);
  perform public.create_contract(gen_random_uuid(),company,'FILTER-2','موقع رقم ١٠','العميل','installation','draft','',null,null);
  page := public.list_contract_register(company,'FILTER-',null,'reference',false,0,30,'2026-11-19','2026-11-19');
  if page->>'total' <> '1' or page->'records'->0->>'id' <> contract::text or (page->'records'->0) ? 'scope'
    then raise exception 'Wrong bounded register or heavy payload'; end if;
  perform public.add_contract_goal(entry,contract,'هَدَف مخطط','', '2026-11-20');
  perform public.add_contract_history(gen_random_uuid(),contract,'محضر','', '2026-11-18','SRC-007');
  if (select count(*) from public.search_contract_goals(company,contract,'هدف','2026-11-20','2026-11-20'))<>1
    or (select count(*) from public.search_contract_history(company,contract,'SRC-007',null,'2026-11-17'))<>0
    or (select count(*) from public.search_contract_history(company,contract,'SRC-007','2026-11-18',null))<>1
    then raise exception 'Wrong contract entry filters'; end if;
  if not exists(select from public.search_employees(selected,'','admin',true,null,null))
    or exists(select from public.search_employees(selected,'','admin',true,current_date+2,null))
    then raise exception 'Wrong employee filters'; end if;
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
  if public.workspace_snapshot(selected,false) is not null
    or exists(select from public.search_employees(company,'',null,null,null,null))
    or exists(select from public.search_contract_goals(company,contract,'',null,null))
    or exists(select from public.search_contract_history(company,contract,'',null,null))
    or exists(select from public.search_companies(''))
    then raise exception 'Workspace read crossed a company boundary'; end if;
end
$$;
rollback;
