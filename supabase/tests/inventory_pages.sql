-- Executed in the isolated catalog transaction with an active warehouse.
reset role;
savepoint before_page_test;
do $seed$
declare c uuid:=current_setting('agronova.test_company')::uuid; sid bigint:=current_setting('agronova.test_store')::bigint;
 actor_ uuid:='00000000-0000-0000-0000-000000000006'; i bigint; d bigint; code_ text;
begin
 assert not has_function_privilege('authenticated','agronova_private.inv_page(public.employees,jsonb)','execute');
 for n in 1..43 loop
  code_:='PAGE-'||lpad(n::text,3,'0');
  insert into agronova_private.inv_catalog(company_id,entity,code,name,category,kind,uom,pack,tracking,expires,state)
    values(c,'01',code_,code_,'water','stock','EA',1,'none',false,'active') returning id into i;
  insert into agronova_private.inv_stocking(company_id,store,item,minimum,maximum) values(c,sid,i,2,5);
  insert into agronova_private.inv_docs(company_id,ref,kind,store,item,bin,day,qty,state,actor,body)
    values(c,code_,'opening',sid,i,'MAIN',current_date,1,'posted',actor_,'{}') returning id into d;
  insert into agronova_private.inv_legs(company_id,doc,store,item,bin,lot,bucket,qty,value_minor) values(c,d,sid,i,'MAIN','','free',1,0);
  insert into agronova_private.inv_stores(company_id,code,name,site,unit,entity,state) values(c,code_,code_,'site','BU01','01','active');
  perform public.catalog_entry('option',jsonb_build_object('kind','asset','field','brand','label',code_));
  perform public.catalog_entry('asset',jsonb_build_object('key',gen_random_uuid(),'number',code_,'description',code_,'units','1','location','Office'));
 end loop;
end $seed$;
set local role authenticated;
do $test$
declare v text; inp jsonb; r jsonb; ids text[]; n int; seen text[]; sid bigint:=current_setting('agronova.test_store')::bigint;
begin
 r:=public.catalog_entry('choices','{"kind":"asset","field":"brand","search":"PAGE-"}');
 assert jsonb_array_length(r->'rows')=20 and r->>'more'='true' and r#>>'{rows,0,label}'='PAGE-001';
 r:=public.catalog_entry('choices','{"kind":"asset","field":"brand","search":"PAGE-","offset":40}');
 assert jsonb_array_length(r->'rows')=3 and r->>'more'='false' and r#>>'{rows,0,label}'='PAGE-041';
 r:=public.catalog_entry('choices','{"kind":"asset","field":"brand","search":"page-043"}');
 assert jsonb_array_length(r->'rows')=1 and r#>>'{rows,0,label}'='PAGE-043';
 foreach v in array array['stock','positions','movements','docs','reorder','lookup','stores','register'] loop
   inp:=jsonb_build_object('view',v,'store',sid,'search','PAGE-','limit',1000,'action','issue');
   if v='register' then inp:='{"kind":"asset","paged":true,"limit":200,"search":"PAGE-"}'; end if;
   seen:='{}';
   for n in 1..3 loop
     if v='register' then
       r:=public.catalog_entry('register',inp);
       assert n<>1 or (r->>'count'='43' and r->>'quantity'='43');
       assert (r->>'more')::boolean=(n<3);
       inp:=inp||jsonb_build_object('before',r#>'{rows,-1,id}');
     else
       r:=public.catalog_entry('inv_load',inp);
       assert (r->>'next' is not null)=(n<3),v;
       inp:=inp||jsonb_build_object('cursor',r->'next');
       assert not r ?| array['devices','tasks','suppliers','staff','closed','stockSetup'];
     end if;
     select array_agg(coalesce(t->>'id',t->>'item')) into ids from jsonb_array_elements(r->case v
       when 'stock' then 'items' when 'reorder' then 'items' when 'lookup' then 'items' when 'register' then 'rows' else v end)t;
     assert cardinality(ids) is not distinct from (case when n=3 then 3 else 20 end),v;
     assert not (ids && seen),v;
     seen:=seen||ids;
   end loop;
 end loop;
 foreach v in array array['transfers','purchases','loans','form','catalog','periods','import'] loop
    r:=public.catalog_entry('inv_load',jsonb_build_object('view',v,'store',sid,'action','store','codes',jsonb_build_array('PAGE-043')));
    assert v<>'catalog' or not r ?| array['items','positions','docs','movements','stockSetup','catalogCounts'];
    assert v<>'import' or r#>>'{items,0,code}'='PAGE-043';
 end loop;
 foreach v in array array['task','employee','repair','supplier','device','book','order','dest'] loop
   perform public.catalog_entry('inv_load',jsonb_build_object('view','lookup','store',sid,'action',v));
 end loop;
end $test$;
reset role;
do $lots$
declare c uuid:=current_setting('agronova.test_company')::uuid; sid bigint:=current_setting('agronova.test_store')::bigint; i bigint; d bigint;
begin
 select id,item into strict d,i from agronova_private.inv_docs where company_id=c and store=sid and ref='PAGE-043';
 -- A single item with more than two pages of serials.
 for n in 1..42 loop
   insert into agronova_private.inv_legs(company_id,doc,store,item,bin,lot,bucket,qty,value_minor)
     values(c,d,sid,i,'MAIN','SER-'||lpad(n::text,3,'0'),'free',1,0);
 end loop;
end $lots$;
set local role authenticated;
do $test$
declare sid bigint:=current_setting('agronova.test_store')::bigint; r jsonb; inp jsonb; v text;
begin
 r:=public.catalog_entry('inv_load',jsonb_build_object('view','stock','search','PAGE-043','store',sid));
 assert jsonb_array_length(r->'items')=1 and r->>'next' is null;
 assert r#>>array['balances',r#>>'{items,0,id}','available']='43';
 inp:=jsonb_build_object('store',sid,'item',r#>'{items,0,id}');
 r:=public.catalog_entry('inv_load',inp||'{"view":"form","action":"issue","bin":"MAIN","lot":"SER-042"}');
 assert r->>'available'='43' and jsonb_array_length(r->'positions')=1 and r#>>'{positions,0,lot}'='SER-042';
 r:=public.catalog_entry('inv_load',inp||'{"view":"positions","picker":true,"bucket":"free"}');
 assert jsonb_array_length(r->'positions')=20 and r->>'next' is not null and not r?'items';
 r:=public.catalog_entry('inv_load',inp||'{"view":"positions","picker":true,"bucket":"free","search":"SER-042"}');
 assert jsonb_array_length(r->'positions')=1 and r#>>'{positions,0,lot}'='SER-042';
 foreach v in array array['transfer','receive','capitalize'] loop
   perform public.catalog_entry('inv_load',inp||jsonb_build_object('view','form','action',v));
 end loop;
 begin perform public.catalog_entry('inv_load','{"view":"stock","store":-111}'); raise exception 'inaccessible warehouse'; exception when insufficient_privilege then null; end;
end $test$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $$ declare c uuid:=current_setting('agronova.test_company')::uuid; r jsonb;
begin
 r:=public.inventory_workspace(c,'inv_load',jsonb_build_object('view','stock','store',current_setting('agronova.test_store'),'search','PAGE-'));
 assert jsonb_array_length(r->'items')=20 and not r ?| array['movements','positions','docs','devices'];
end $$;
rollback to before_page_test;
reset role;
