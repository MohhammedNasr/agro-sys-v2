-- The company admin and inventory manager must see and edit the same records.
reset role;
select set_config('agronova.test_store',id::text,true) from agronova_private.inv_stores
 where company_id=current_setting('agronova.test_company')::uuid and code='W1';
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $admin$
declare c uuid:=current_setting('agronova.test_company')::uuid;
 scope jsonb:=jsonb_build_object('_company',c,'_store',current_setting('agronova.test_store')::bigint);
 payload jsonb:=scope||jsonb_build_object('key',gen_random_uuid())||
 '{"code":"SAME-01","name":"Filter","kind":"stock","category":"فلاتر ومستلزمات تشغيل","tracking":"none","uom":"قطعة","purchases":[{"currency":"EGP","price":"125.40","supplier":"Supply","invoice":"Q15","purchaseDate":"2026-12-23","quantity":"2"}]}'::jsonb;
 r jsonb;
begin
 assert public.catalog_entry('context') is null;
 assert public.catalog_entry('register',scope||'{"kind":"asset","search":"WOOD-3"}')#>>'{rows,0,purchases,0,price}'='482.34';
 perform public.catalog_entry('item',payload);
 perform public.catalog_entry('item',payload);
 r:=public.catalog_entry('register',scope||'{"kind":"item","search":"SAME-01"}');
 assert r->>'count'='1' and r#>>'{rows,0,status}'='active';
 assert public.inventory_workspace(c,'inv_load')#>>'{catalogCounts,asset}' is not null;
 begin perform public.catalog_entry('register',scope||jsonb_build_object('_company',gen_random_uuid(),'kind','asset'));
  raise exception 'wrong company';exception when insufficient_privilege then null;end;
 begin perform public.catalog_entry('inv_load',scope);raise exception 'unexpected action';exception when insufficient_privilege then null;end;
end $admin$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000002';
do $$ begin
 begin perform public.catalog_entry('register',jsonb_build_object('_company',current_setting('agronova.test_company'),'_store',current_setting('agronova.test_store'),'kind','asset'));
  raise exception 'not an admin';exception when insufficient_privilege then null;end;
end $$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';
do $$ declare r jsonb; begin
 r:=public.catalog_entry('register','{"kind":"item","search":"SAME-01"}');
 assert r->>'count'='1' and r#>>'{rows,0,purchases,0,price}'='125.40' and r#>>'{rows,0,editable}'='true';
end $$;
reset role;

\ir inventory_pages.sql
\ir catalog_deletion.sql
