-- Run as the inventory manager inside the isolated catalog fixture.
savepoint before_tracking;
set local role authenticated;
do $test$
declare
 template jsonb:='{"description":"Tracking exercise","location":"Office","number":"T-GRP","units":"3","assetTracking":"quantity"}';
 grp jsonb; row_ jsonb; edit_ jsonb; labels_ jsonb; first_ uuid:=gen_random_uuid();
 invoice jsonb:='{"quantity":"3","price":"125.50","currency":"EGP","invoice":"TRACK","supplier":"Supplier","purchaseDate":"2026-12-20"}';
begin
 grp:=template||jsonb_build_object('key',gen_random_uuid(),'purchases',jsonb_build_array(invoice));
 perform public.catalog_entry('asset',grp);
 perform public.catalog_entry('asset',grp);
 row_:=public.catalog_entry('register','{"kind":"asset","search":"T-GRP"}');
 assert row_->>'count'='1' and row_->>'quantity'='3';
 row_:=row_#>'{rows,0}';
 edit_:=grp||jsonb_build_object('id',row_->'id','version',row_->'version','units','400','key',gen_random_uuid(),
    'purchases',jsonb_build_array(invoice||'{"quantity":"400"}'));
 perform public.catalog_entry('asset',edit_);
 assert public.catalog_entry('register','{"kind":"asset","search":"T-GRP"}')->>'quantity'='400';

 -- A legacy label becomes the shared barcode without being copied as a physical serial.
 perform public.catalog_entry('asset',(template-'assetTracking')||jsonb_build_object('number','T-OLD','key',gen_random_uuid(),
   'serial','SN-KEEP','serialOrigin','internal','units','1'));
 row_:=public.catalog_entry('register','{"kind":"asset","search":"SN-KEEP"}')#>'{rows,0}';
 edit_:=template||jsonb_build_object('number','T-OLD','key',gen_random_uuid(),'id',row_->'id','version',row_->'version',
   'sharedBarcode','SN-KEEP','purchases',jsonb_build_array(invoice));
 begin
  perform public.catalog_entry('asset',edit_-'sharedBarcode');
  raise exception 'lost an existing label';
 exception when raise_exception then assert sqlerrm='barcode_locked'; end;
 perform public.catalog_entry('asset',edit_);
 perform public.catalog_entry('asset',edit_);
 row_:=public.catalog_entry('register','{"kind":"asset","search":"SN-KEEP"}')#>'{rows,0}';
 assert row_#>>'{payload,sharedBarcode}'='SN-KEEP' and row_->>'quantity'='3' and row_->>'version'='2';
 begin
  perform public.catalog_entry('asset',template||jsonb_build_object('number','T-BAD','key',gen_random_uuid(),'sharedBarcode','sn-keep'));
  raise exception 'reused label';
 exception when unique_violation then assert sqlerrm='duplicate_serial'; end;
 labels_:=jsonb_build_array(jsonb_build_object('number','T-OLD','serial','SN-KEEP','key',first_),
   jsonb_build_object('number','T-A2','serial','SN-K2','key',gen_random_uuid()),
   jsonb_build_object('number','T-A3','serial','SN-K3','key',gen_random_uuid()));
 edit_:=(edit_-'sharedBarcode')||jsonb_build_object('version',2,'labels',labels_,'assetTracking','individual','key',first_);
 begin
  perform public.catalog_entry('asset_batch',jsonb_set(edit_,'{labels,2,serial}','"SN-K2"'));
  raise exception 'duplicate within batch';
 exception when unique_violation then assert sqlerrm='duplicate_serial'; end;
 assert public.catalog_entry('register','{"kind":"asset","search":"SN-K2"}')->>'count'='0';
 perform public.catalog_entry('asset_batch',edit_);
 perform public.catalog_entry('asset_batch',edit_);
 assert public.catalog_entry('register','{"kind":"asset","filters":{"invoice":"TRACK"}}')->>'quantity'='403';
 row_:=public.catalog_entry('register','{"kind":"asset","search":"SN-KEEP"}')#>'{rows,0}';
 assert row_->'id'=edit_->'id' and row_#>>'{payload,serial}'='SN-KEEP' and row_#>>'{purchases,0,quantity}'='1';
 begin
   perform public.catalog_entry('asset_batch',jsonb_set(edit_,'{labels,1,key}',to_jsonb(gen_random_uuid())));
   raise exception 'partial replay';
 exception when raise_exception then assert sqlerrm='stale'; end;

 -- Grow one existing serialized asset to three, leaving its original label attached.
 first_:=gen_random_uuid();
 select jsonb_agg(jsonb_build_object('number',case when i=1 then 'T-OLD' else 'T-N'||i end,
    'serial',case when i=1 then 'SN-KEEP' else 'SN-N'||i end,'key',case when i=1 then first_ else gen_random_uuid() end) order by i)
   into labels_ from generate_series(1,3)i;
 edit_:=edit_||jsonb_build_object('version',row_->'version','labels',labels_,'key',first_);
 perform public.catalog_entry('asset_batch',edit_);
 perform public.catalog_entry('asset_batch',edit_);
 assert public.catalog_entry('register','{"kind":"asset","search":"SN-N"}')->>'count'='2';
 assert public.catalog_entry('register','{"kind":"asset","search":"SN-KEEP"}')#>>'{rows,0,payload,number}'='T-OLD';
 assert public.catalog_entry('register','{"kind":"asset","filters":{"invoice":"TRACK"}}')->>'quantity'='405';
 row_:=public.catalog_entry('register','{"kind":"asset","search":"WOOD-3"}')#>'{rows,0}';
 assert (row_->>'linked')::boolean;
 begin
  perform public.catalog_entry('asset',(row_->'payload')||jsonb_build_object('key',gen_random_uuid(),'id',row_->'id','version',row_->'version','units','8'));
  raise exception 'changed a booked quantity';
 exception when raise_exception then assert sqlerrm='op_locked'; end;
end $test$;
rollback to before_tracking;
