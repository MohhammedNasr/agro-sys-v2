-- Loaded in the manager fixture, rolled back with the rest of asset_books.sql.
reset role;
do $$ begin
 assert not has_table_privilege('authenticated','agronova_private.catalog_documents','select');
 assert not has_table_privilege('authenticated','agronova_private.catalog_choices','select');
end $$;
set local role authenticated;
do $details$
declare
 base jsonb:='{"description":"Oak desk","category":"أثاث مكتبي","type":"مكتب","material":"خشب","location":"Main","condition":"مستعمل","width":"1","length":"1","measure":"m","units":"3","number":"WOOD-3","extra:العمر المتوقع|number|سنة":"4.5","extra:تنجيد|text|":"قماش"}';
 invoice jsonb:='{"price":"457.29","quantity":"3","currency":"EGP","invoice":"ABC93","supplier":"Vendor91","purchaseDate":"2026-01-01"}';
 r jsonb; q jsonb; v jsonb; id_ bigint; token uuid:=gen_random_uuid();
begin

 perform public.catalog_entry('option','{"kind":"asset","field":"property","scope":"مكتب","label":"extra:تنجيد|text|"}');
 perform public.catalog_entry('option','{"kind":"asset","field":"category","label":"  اثاث مكتبي  "}');
 perform public.catalog_entry('asset',base||jsonb_build_object('key',token,'purchases',jsonb_build_array(invoice)));
 perform public.catalog_entry('asset',base||jsonb_build_object('key',token,'purchases',jsonb_build_array(invoice)));
 perform public.catalog_entry('asset',base||jsonb_build_object('key',gen_random_uuid(),'units','2','width','100','length','100','measure','cm','number','WOOD-2'));
 q:=public.catalog_entry('register','{"kind":"asset","filters":{"type":"مكتب","material":"خشب","length":"1000","width":"1000","measure":"mm"},"limit":1}');
 assert q->>'count'='2' and q->>'quantity'='5' and (q->>'more')::boolean;
 assert public.catalog_entry('register','{"kind":"asset","filters":{"missing":"true"},"search":"WOOD"}')->>'quantity'='2';
 q:=public.catalog_entry('choices','{"kind":"asset"}');
 assert (select count(*) from jsonb_array_elements(q->'rows') l where l->>'field'='category' and l->>'label' in ('أثاث مكتبي','اثاث مكتبي'))=1;
 assert q::text like '%Vendor91%' and q::text like '%extra:تنجيد%';
 r:=public.catalog_entry('register','{"kind":"asset","filters":{"supplier":"Vendor91","from":"2026-01-01","to":"2026-01-31"}}')#>'{rows,0}';
 id_:=(r->>'id')::bigint;
 assert r#>>'{purchases,0,price}'='457.29';
 assert r#>>'{payload,extra:العمر المتوقع|number|سنة}'='4.5' and not (r->'payload' ? 'life');
 v:=base||jsonb_build_object('id',id_,'version',1,'key',gen_random_uuid(),'purchases',jsonb_build_array(invoice||'{"price":"482.34"}'));
 perform public.catalog_entry('asset',v);
 assert public.catalog_entry('register','{"kind":"asset","search":"WOOD-3"}')#>>'{rows,0,purchases,0,price}'='482.34';
 assert jsonb_array_length(public.catalog_entry('history',jsonb_build_object('id',id_))->'rows')=2;
 begin perform public.catalog_entry('asset',v||jsonb_build_object('key',gen_random_uuid(),'version',2,'life','12'));
   raise exception 'life injection';exception when invalid_parameter_value then null;end;
 begin perform public.catalog_entry('asset',v||jsonb_build_object('key',gen_random_uuid(),'version',2,'purchases',jsonb_build_array(invoice||'{"price":"-20"}')));
   raise exception 'negative price';exception when invalid_parameter_value then null;end;
 begin perform public.catalog_entry('asset',v||jsonb_build_object('key',gen_random_uuid(),'version',2,'purchases',jsonb_build_array(invoice-'invoice')));
   raise exception 'missing invoice';exception when invalid_parameter_value then null;end;
 perform public.catalog_entry('attach',jsonb_build_object('id',id_,'version',2,'category','invoice','data','JVBERi0xLjQK'));
 assert public.catalog_entry('document',jsonb_build_object('id',id_,'category','invoice'))->>'data'='JVBERi0xLjQK';
 perform set_config('agronova.test_id',id_::text,true);
 r:=public.catalog_entry('register','{"kind":"item","search":"Spanner"}')#>'{rows,0}';
 v:=(r->'payload')||jsonb_build_object('id',r->'id','version',r->'version','key',gen_random_uuid(),'purchases',
   jsonb_build_array(invoice||'{"quantity":"250","lot":"F1"}',invoice||'{"quantity":"150","lot":"F2","price":"94.10"}'));
 perform public.catalog_entry('item',v);
 assert public.catalog_entry('register','{"kind":"item","filters":{"lot":"F2"}}')#>>'{rows,0,quantity}'=r->>'quantity';
 v:=base||jsonb_build_object('key',gen_random_uuid(),'units','2','labels',jsonb_build_array(
   jsonb_build_object('key',gen_random_uuid(),'number','FA-U1','serial','SN-U1'),
   jsonb_build_object('key',gen_random_uuid(),'number','FA-U2','serial','SN-U2')));
 perform public.catalog_entry('asset_batch',v);
 perform public.catalog_entry('asset_batch',v);
 assert public.catalog_entry('register','{"kind":"asset","search":"FA-U"}')->>'quantity'='2';
end $details$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $link$
declare c uuid:=current_setting('agronova.test_company')::uuid; r jsonb; v jsonb;
begin
 assert public.asset_inbox(c,'list')='[]';
 select l into r from jsonb_array_elements(public.asset_inbox(c,'unlinked')) l where l#>>'{payload,number}'='WOOD-3';
 assert r is not null;
 v:=jsonb_build_object('version',r->'version','id',r->'id','book','AgroNova Book');
 perform public.asset_inbox(c,'link',v);
 begin perform public.asset_inbox(c,'link',v);raise exception 'duplicate link';exception when raise_exception then assert sqlerrm='stale';end;
end $link$;
reset role;
do $$ begin
 assert exists(select from agronova_private.finance_items where kind='asset' and body->>'number'='WOOD-3' and state='new' and body->>'cost'='144702');
end $$;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000006';

\ir asset_tracking.sql
\ir warehouse_catalog.sql
