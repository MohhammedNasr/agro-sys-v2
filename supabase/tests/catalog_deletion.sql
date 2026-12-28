savepoint before_catalog_delete;
reset role;
do $$ begin
 assert not has_table_privilege('authenticated','agronova_private.catalog_lifecycle','select');
 assert not has_function_privilege('authenticated','agronova_private.catalog_change_visibility(uuid,uuid,text,jsonb)','execute');
end $$;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';
do $checks$
declare
 first_label uuid:=gen_random_uuid();
 k text; fields jsonb; lookup_ jsonb; rec jsonb; command_ jsonb; edited jsonb;
 panel_msg text:=repeat('شاشة مكتب HDMI ',30);
 msg text:=E'وصف عربي ١٢، موديل XYZ 123\n' || repeat('أبيض / أبيض ',30);
 stock jsonb:=jsonb_build_object('view','stock','store',current_setting('agronova.test_store'),'search','SAME-01');
 c uuid:=current_setting('agronova.test_company')::uuid;
begin
 -- A full free-text description belongs to every newly labelled unit.
 perform public.catalog_entry('asset_batch',jsonb_build_object(
   'key',first_label,'number','PANEL-01','description','Panel','location','Office','units','2',
   'notes',panel_msg,'assetTracking','individual','labels',jsonb_build_array(
     jsonb_build_object('number','PANEL-01','serial','SN-PANEL-01','key',first_label),
     jsonb_build_object('number','PANEL-02','serial','SN-PANEL-02','key',gen_random_uuid()))));
 rec:=public.catalog_entry('register','{"kind":"asset","search":"SN-PANEL"}');
 assert rec->>'count'='2' and rec#>>'{rows,0,payload,notes}'=panel_msg and rec#>>'{rows,1,payload,notes}'=panel_msg;
 foreach k in array array['asset','item'] loop
   lookup_:=jsonb_build_object('kind',k,'search',case when k='item' then 'SAME-01' else 'WOOD-2' end);
   rec:=public.catalog_entry('register',lookup_)#>'{rows,0}';
   assert rec is not null;
   fields:=rec->'payload';
   perform public.catalog_entry(k,fields||jsonb_build_object('key',gen_random_uuid(),'id',rec->'id','version',rec->'version','notes',msg));
   edited:=public.catalog_entry('register',jsonb_build_object('kind',k,'search','موديل XYZ'))#>'{rows,0}';
   assert edited#>>'{payload,notes}'=msg;
   -- Clients unaware of the description must not erase it.
   perform public.catalog_entry(k,fields||jsonb_build_object('key',gen_random_uuid(),'id',rec->'id','version',edited->'version'));
   rec:=public.catalog_entry('register',lookup_)#>'{rows,0}';
   assert rec->'payload'=fields||jsonb_build_object('notes',msg);
   command_:=jsonb_build_object('kind',k,'id',rec->'id','version',rec->'version');
   if k='item' then
     assert public.catalog_entry('inv_load',stock||'{"search":"موديل XYZ"}')#>>'{items,0,notes}'=msg;
   end if;
   perform public.catalog_entry('delete',command_);
   begin perform public.catalog_entry('delete',command_);raise exception 'double delete';exception when raise_exception then assert sqlerrm='stale';end;
   assert public.catalog_entry('register',lookup_)->>'count'='0';
   assert public.catalog_entry('register',jsonb_build_object('kind',k,'trash',true))->>'count'='1';
   if k='item' then
     assert public.catalog_entry('inv_load',stock)#>>'{items,0,id}' is null;
     assert not exists(select from jsonb_array_elements(public.catalog_entry('inv_load')->'items') i where i->>'code'='SAME-01');
   end if;
   edited:=public.catalog_entry('register',lookup_||'{"trash":true}')#>'{rows,0}';
   assert edited->>'editable'='false' and edited->'payload'=rec->'payload';
   begin perform public.catalog_entry(k,fields||jsonb_build_object('key',gen_random_uuid(),'id',rec->'id','version',edited->'version'));
     raise exception 'edited deleted record';exception when raise_exception then assert sqlerrm='stale';end;
   command_:=command_||jsonb_build_object('version',edited->'version');
   if k='asset' then
     perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
     assert not exists(select from jsonb_array_elements(public.asset_inbox(c,'unlinked')) i where i->'id'=rec->'id');
     perform public.catalog_entry('restore',command_||jsonb_build_object('_company',c,'_store',current_setting('agronova.test_store')));
     perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
   else
     perform public.catalog_entry('restore',command_);
     assert public.catalog_entry('inv_load',stock)#>>'{items,0,state}'='active';
   end if;
   edited:=public.catalog_entry('register',lookup_)#>'{rows,0}';
   assert edited->'id'=rec->'id' and edited->'payload'=rec->'payload' and edited->'purchases'=rec->'purchases';
   perform public.catalog_entry(k,fields||jsonb_build_object('key',gen_random_uuid(),'id',rec->'id','version',edited->'version','notes',''));
   assert public.catalog_entry('register',lookup_)#>'{rows,0,payload}'=fields;
 end loop;
 rec:=public.catalog_entry('register','{"kind":"asset","search":"WOOD-3"}')#>'{rows,0}';
 begin perform public.catalog_entry('delete',jsonb_build_object('kind','asset','id',rec->'id','version',rec->'version'));
   raise exception 'deleted a booked asset';exception when raise_exception then assert sqlerrm='catalog_accounting_link';end;
 select r into strict rec from jsonb_array_elements(public.catalog_entry('register','{"kind":"item"}')->'rows') r
   where (r->>'quantity')::numeric>0 limit 1;
 begin perform public.catalog_entry('delete',jsonb_build_object('kind','item','id',rec->'id','version',rec->'version'));
   raise exception 'deleted stock';exception when raise_exception then assert sqlerrm='catalog_stock_link';end;
end $checks$;
reset role;
do $$ begin assert (select count(*) from agronova_private.catalog_lifecycle where actor=auth.uid())=3; end $$;
update agronova_private.catalog_access set inventory_manager=false where user_id=auth.uid();
set local role authenticated;
do $$ declare a text; begin
 foreach a in array array['delete','restore','register'] loop
   begin perform public.catalog_entry(a,'{"kind":"asset","trash":true}'); raise exception 'unauthorized action %',a;
   exception when insufficient_privilege then null;end;
 end loop;
end $$;
rollback to before_catalog_delete;
reset role;
