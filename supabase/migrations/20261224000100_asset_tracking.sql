-- Keep catalog_entry as the only write path. No existing label is rewritten.
begin;
set local lock_timeout = '5s';
set local search_path = pg_catalog, pg_temp;
create or replace function pg_temp.asset_patch(src text,needle text,replacement text) returns text
language plpgsql as $$
begin
 if strpos(src,needle)=0 or strpos(substr(src,strpos(src,needle)+length(needle)),needle)>0 then raise exception 'Unexpected asset API version at %',left(needle,65); end if;
 return replace(src,needle,replacement);
end $$;

do $migration$
declare f text:=replace(pg_get_functiondef('public.catalog_entry(text,jsonb)'::regprocedure),chr(13),'');
begin
 -- Keep a saved barcode separate from a physical serial when converting to a group.
 f:=pg_temp.asset_patch(f,$a$'comments','units','serialOrigin'$a$,$b$'comments','units','serialOrigin','assetTracking','sharedBarcode'$b$);
 f:=pg_temp.asset_patch(f,$a$num:=x->>'number'; serial_:=nullif(upper(btrim(x->>'serial')),'');$a$,$b$
   num:=x->>'number';
   if (x?'assetTracking' and (not a.inventory_manager or x->>'assetTracking' not in ('quantity','individual')))
      or (x?'sharedBarcode' and (x->>'assetTracking' is distinct from 'quantity' or nullif(btrim(x->>'sharedBarcode'),'') is null))
      or (x->>'assetTracking'='quantity' and nullif(btrim(x->>'serial'),'') is not null)
      or (x->>'assetTracking'='individual' and x->>'units' is distinct from '1')
   then raise exception 'invalid_fields' using errcode='22023'; end if;
   if prior.id is not null and (x?'assetTracking' or prior.payload?'assetTracking' or x->>'units' is distinct from prior.payload->>'units')
      and (num is distinct from prior.payload->>'number' or
        coalesce(x->>'sharedBarcode',nullif(btrim(x->>'serial'),''),num) is distinct from
        coalesce(prior.payload->>'sharedBarcode',nullif(btrim(prior.payload->>'serial'),''),prior.payload->>'number'))
      then raise exception 'barcode_locked'; end if;
   if prior.asset is not null and x->>'assetTracking' is distinct from prior.payload->>'assetTracking' then raise exception 'op_locked'; end if;
   serial_:=nullif(upper(btrim(x->>'serial')),'');$b$);
 f:=pg_temp.asset_patch(f,$a$if serial_ is not null and ($a$,$b$
   -- Codes are also scannable when a physical serial was never supplied.
   serial_:=coalesce(serial_,upper(btrim(x->>'sharedBarcode')),case when x?'assetTracking' then upper(num) end);
   if serial_ is not null and ($b$);
 f:=pg_temp.asset_patch(f,$a$and q.id is distinct from sid and upper(btrim(q.payload->>'serial'))=serial_$a$,
    $b$and q.id is distinct from sid and (upper(btrim(q.payload->>'serial'))=serial_
       or upper(q.payload->>'sharedBarcode')=serial_ or upper(q.payload->>'number')=serial_)$b$);
 f:=pg_temp.asset_patch(f,$a$and upper(btrim(q.payload->>'serial')) in (bar,sku)$a$,
    $b$and (upper(btrim(q.payload->>'serial')) in (bar,sku) or upper(q.payload->>'sharedBarcode') in (bar,sku)
       or (q.payload?'assetTracking' and upper(q.payload->>'number') in (bar,sku)))$b$);
 -- A split is a single transaction. A retry must replay the entire original set.
 f:=pg_temp.asset_patch(f,$a$if x?'id' and not exists(select from agronova_private.catalog_versions where actor=a.user_id and token=(x#>>'{labels,0,key}')::uuid)$a$,$b$
   select count(*) into n from jsonb_array_elements(x->'labels') l
     join agronova_private.catalog_versions cv on cv.actor=a.user_id and cv.token=(l->>'key')::uuid;
   if n<>0 and n<>jsonb_array_length(x->'labels') then raise exception 'stale'; end if;
   if x?'assetTracking' and (x->>'assetTracking' is distinct from 'individual' or x?'sharedBarcode'
       or x#>>'{labels,0,number}' is distinct from x->>'number'
       or x#>>'{labels,0,key}' is distinct from x->>'key') then raise exception 'invalid_fields' using errcode='22023'; end if;
   if x?'id' and n=0$b$);
 f:=pg_temp.asset_patch(f,$a$and q.version=(x->>'version')::int and q.payload->>'units'=x->>'units'$a$,
    $b$and q.version=(x->>'version')::int
       and ((x->>'assetTracking'='individual' and (q.payload->>'units')::int<=(x->>'units')::int)
         or q.payload->>'units'=x->>'units')
       and q.payload->>'number'=x#>>'{labels,0,number}'
       and coalesce(q.payload->>'sharedBarcode',nullif(btrim(q.payload->>'serial'),''),q.payload->>'number')=x#>>'{labels,0,serial}'$b$);
 -- Keep every new unit in the original warehouse even when the editor opened elsewhere.
 f:=pg_temp.asset_patch(f,$a$for detail in select value from jsonb_array_elements(x->'labels') loop$a$,$b$
     if x?'id' then
       select q.store into a.store from agronova_private.catalog_submissions q
         where q.id=(x->>'id')::bigint and q.company_id=a.company_id and q.kind='asset';
       if not found then raise exception 'stale'; end if;
     end if;
     for detail in select value from jsonb_array_elements(x->'labels') loop$b$);
 f:=pg_temp.asset_patch(f,$a$if n>0 then result:=result-array['id','version']; end if;$a$,$b$
     if n>0 then
       result:=result-array['id','version'];
       if x?'id' and not p_data?'_company' then result:=result||jsonb_build_object('store',a.store); end if;
     end if;$b$);
 execute f;
end $migration$;
notify pgrst, 'reload schema';
commit;
