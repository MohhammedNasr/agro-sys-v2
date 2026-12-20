-- Read-only deployment check. On a new installation the last three columns should be zero.
select has_function_privilege('authenticated','public.inventory_workspace(uuid,text,jsonb)','execute') as signed_in,
 not has_function_privilege('anon','public.inventory_workspace(uuid,text,jsonb)','execute') as anon_blocked,
 (select count(*) from pg_class where relnamespace='agronova_private'::regnamespace and relkind='r' and relrowsecurity and left(relname,4)='inv_') as private_tables,
 (select count(*) from agronova_private.inv_stores) as warehouses,
 (select count(*) from agronova_private.inv_docs) as documents,
 (select count(*) from agronova_private.inv_legs) as stock_legs;
