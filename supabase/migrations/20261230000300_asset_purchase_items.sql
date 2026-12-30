-- An asset purchase references an item definition, never on-hand stock.
-- Keep posted inventory history and allow cancellation of old pending requests.
-- Reuse the existing operation authorization, posting gates and company lock.
do $purchase$
declare
  finance regprocedure := 'agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure;
  inventory regprocedure := 'public.inventory_workspace(uuid,text,jsonb)'::regprocedure;
  p record;
  f text;
begin
  perform set_config('lock_timeout','5s',true);
  for p in select * from (values
    (finance, $a$if a='op_tasks' then$a$, $a$if a='op_asset_items' then
      if length(p_data->>'search')>160 then raise exception 'op_invalid'; end if;
      select s.config#>>array['units',b1.body->>'unit','1'] into u
      from agronova_private.finance_items b1 join agronova_private.finance_setup s on s.company_id=b1.company_id
      where b1.company_id=p_company and b1.kind='book' and b1.state='active' and b1.code=p_data->>'book';
      if u is null then raise exception 'op_book'; end if;
      with page as (
        select i.id,i.code,i.name,i.uom from agronova_private.inv_catalog i
        where i.company_id=p_company and i.entity=u and i.state='active' and i.kind<>'customer'
          and (membership='admin' or exists (
            select from agronova_private.inv_stocking z
            join agronova_private.inv_access v on v.store=z.store and v.company_id=z.company_id
            join public.employees e on e.company_id=v.company_id and e.id=v.employee
            where z.company_id=p_company and z.item=i.id and e.active and e.user_id=actor
              and current_date between coalesce(v.valid_from,'-infinity') and coalesce(v.valid_to,'infinity')))
          and i.code>coalesce(p_data->>'cursor','')
          and strpos(agronova_private.catalog_norm(concat_ws(' ',i.code,i.name,i.arabic,i.barcode,i.category)),
             agronova_private.catalog_norm(coalesce(p_data->>'search','')))>0
        order by i.code limit 21
      ), shown as (select * from page order by code limit 20)
      select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(shown) order by code),'[]'),
        'next',case when (select count(*) from page)>20 then max(code) end) into res from shown;
      return res;
    end if;
    if a='op_tasks' then$a$),
    (finance, $a$if book.id is null then attrs:=attrs||jsonb_build_object('expense',b->'expense'); end if;$a$,
     $a$if book.id is null then attrs:=attrs||jsonb_build_object('expense',b->'expense');
    else
      select jsonb_build_object('assetItem',i.id,'sku',i.code,'itemName',i.name,'itemUnit',i.uom) into x
        from agronova_private.inv_catalog i where i.company_id=p_company and i.entity=cfg#>>array['units',u,'1']
        and i.code=b->>'sku' and i.id::text=b->>'assetItem' and i.state='active' and i.kind<>'customer'
        and (membership='admin' or exists (
          select from agronova_private.inv_stocking z
          join agronova_private.inv_access v on v.store=z.store and v.company_id=z.company_id
          join public.employees e on e.company_id=v.company_id and e.id=v.employee
          where z.company_id=p_company and z.item=i.id and e.active and e.user_id=actor
            and current_date between coalesce(v.valid_from,'-infinity') and coalesce(v.valid_to,'infinity')))
        for share;
      if not found then raise exception 'op_asset_item'; end if;
      attrs:=attrs||x;
    end if;$a$),
    ('agronova_private.catalog_change_visibility(uuid,uuid,text,jsonb)'::regprocedure,
      $a$f.body->>'stockItem'=i.id::text$a$,
      $a$i.id::text in (f.body->>'stockItem',f.body->>'assetItem')$a$),
    (inventory, $a$if a='inv_close' then$a$, $a$if (a='inv_new' and k='capitalize') or (a='inv_approve' and d.kind='capitalize')
      then raise exception 'inv_asset_purchase'; end if;
    if a='inv_close' then$a$)
  ) patches(fn,needle,substitute)
  loop
    f:=pg_get_functiondef(p.fn);
    if strpos(regexp_replace(f,'[[:space:]]+',' ','g'),
              regexp_replace(p.substitute,'[[:space:]]+',' ','g'))>0 then continue; end if;
    if cardinality(string_to_array(f,p.needle))<>2 then
      raise exception 'Unexpected procurement logic in % at %',p.fn,left(p.needle,40);
    end if;
    execute replace(f,p.needle,p.substitute);
  end loop;
end $purchase$;
