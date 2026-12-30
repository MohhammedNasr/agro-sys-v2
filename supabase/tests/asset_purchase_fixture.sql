-- Synthetic active catalog item for the rollback-only purchasing fixtures.
create function pg_temp.purchase_item(c uuid, pr jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare item_id bigint;
begin
  insert into agronova_private.inv_catalog(company_id,entity,code,name,category,kind,uom,pack,tracking,expires,state)
    values(c,'01','PUMP-1','Pump','Equipment','stock','EA',1,'none',false,'active') returning id into item_id;
  return jsonb_set(pr,'{body}',pr->'body'||jsonb_build_object('assetItem',item_id,'sku','PUMP-1'));
end $$;
