-- Keep inv_load without a view for previously installed clients. The web app
-- and current clients send a view and only get the requested page + context.
begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;
create index inv_store_moves_page on agronova_private.inv_legs(company_id,store,id desc);
create index inv_store_documents_page on agronova_private.inv_docs(company_id,store,id desc);
create index inv_inbound_documents_page on agronova_private.inv_docs(company_id,dest,id desc) where dest is not null;
create index inv_store_stock on agronova_private.inv_legs(company_id,store,item);
create index inv_store_pending on agronova_private.inv_docs(company_id,store) where state in ('review','counting');

-- Label the three standard bins the same way as the Arabic search field.
create function agronova_private.inv_bin_search(v text) returns text
language sql immutable set search_path='' as $$
 select case v when 'MAIN' then 'الرئيسي (MAIN)' when 'RECEIVING' then 'الاستلام (RECEIVING)'
 when 'DISPATCH' then 'الشحن (DISPATCH)' else v end
$$;

create function agronova_private.inv_page(who public.employees, x jsonb)
returns jsonb language plpgsql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
declare
 c uuid:=who.company_id; admin_ boolean:=who.role in ('admin','inventory_manager');
 v text:=x->>'view'; sid bigint:=(x->>'store')::bigint; selected bigint:=(x->>'item')::bigint;
 action_ text:=x->>'action'; term text:=catalog_norm(coalesce(x->>'search','')); state_ text:=coalesce(x->>'state','');
 cursor_ jsonb:=x->'cursor'; n int:=least(20,greatest(1,coalesce((x->>'limit')::int,20)));
 cfg jsonb; r jsonb; w inv_stores; page_ jsonb; next_ jsonb;
 item_ids bigint[]:='{}'; doc_ids bigint[]:='{}'; store_ids bigint[]:='{}'; order_ids bigint[]:='{}';
 refs jsonb;
begin
 if v is null or v not in ('catalog','stores','stock','positions','movements','docs','transfers','loans','purchases','reorder','form','lookup','import','periods')
    or length(term)>160 then raise exception 'inv_fields'; end if;
 select config into cfg from finance_setup where company_id=c;
 if cfg is null then raise exception 'missing_setup'; end if;
 r:=jsonb_build_object('paged',true,'admin',admin_,'employee',who.id,'currency',cfg#>>'{ledger,currency}','scale',cfg#>'{ledger,scale}');
 if v='stores' then
   select array_agg(t.id order by t.code) into store_ids from (
     select s.id,s.code from inv_stores s where s.company_id=c
       and (admin_ or exists(select from inv_access a where a.store=s.id and a.employee=who.id
         and current_date between coalesce(a.valid_from,'-infinity') and coalesce(a.valid_to,'infinity')))
       and (cursor_ is null or s.code>cursor_->>'code')
       and (term='' or strpos(catalog_norm(concat_ws(' ',s.code,s.name,s.site)),term)>0)
       order by s.code limit n+1) t;
   if cardinality(store_ids)>n then
     store_ids:=store_ids[1:n];
     select jsonb_build_object('code',code) into next_ from inv_stores where id=store_ids[n];
   end if;
   if admin_ and not coalesce((x->>'picker')::boolean,false) then
     r:=r||jsonb_build_object('access',(select jsonb_agg((to_jsonb(a)-'company_id')||jsonb_build_object('name',e.name))
       from inv_access a join public.employees e on e.id=a.employee and e.company_id=c where a.company_id=c and a.store=any(store_ids)));
   end if;
 else
   select s.* into w from inv_stores s where s.company_id=c and (sid is null or s.id=sid)
     and (admin_ or exists(select from inv_access a where a.store=s.id and a.employee=who.id
       and current_date between coalesce(a.valid_from,'-infinity') and coalesce(a.valid_to,'infinity')))
     order by (s.state='active') desc,s.code limit 1;
   if sid is not null and not found then raise exception 'access_denied' using errcode='42501'; end if;
   sid:=w.id;
   if sid is not null then store_ids:=array[sid]; end if;
 end if;
 r:=r||jsonb_build_object('stores',coalesce((select jsonb_agg((to_jsonb(s)-'company_id')||jsonb_build_object(
   'role',case when admin_ then 'admin' else a.role end,'approval_units',case when not admin_ then a.approval_units end) order by s.code)
   from inv_stores s left join inv_access a on a.store=s.id and a.employee=who.id where s.company_id=c and s.id=any(store_ids)),'[]'::jsonb));
 if v='catalog' or (sid is null and v not in ('stores','periods') and not (admin_ and v='form' and action_='store')) then return r; end if;
 if v='periods' then
   if not admin_ then raise exception 'access_denied'; end if;
   return jsonb_build_object('months',(select jsonb_agg(to_char(month_start,'YYYY-MM') order by month_start)
       from finance_periods where company_id=c and module='INV' and inv_close is null),
     'closed',(select jsonb_agg(inv_close order by month_start desc) from finance_periods
       where company_id=c and module='INV' and inv_close is not null));
 end if;
 if v='form' then
   -- Load reference data for the chosen action only. No documents or stock history.
   if who.role='inventory_manager' and action_ in ('activate','store','opening','import') then
     r:=r||jsonb_build_object('stockSetup',(select jsonb_object_agg(key,value) from jsonb_each(cfg)
       where key in ('units','values','ledger','hierarchy','widths')));
   end if;
   if selected is not null and exists(select from inv_stocking where store=sid and item=selected and company_id=c) then
     item_ids:=array[selected];
     -- Only a default source per bucket and a scalar preview are needed.
     -- A paged lot picker can select any other source, including serials.
     with stock as (
       select t.* from inv_positions t where t.company_id=c and t.store=sid and t.item=selected
     ), defaults as (
       select distinct on (t.bucket) t.* from stock t
       where t.bucket in ('free','hold') and action_ not in ('opening','receive','pr','delivery','return','loss','activate')
         and (action_<>'supplier_return' or t.lot=coalesce(x->>'originalLot',''))
       order by t.bucket,((t.bin=x->>'bin' and t.lot=x->>'lot' and t.expiry is not distinct from (x->>'expiry')::date) is true) desc,
                t.expiry,t.bin,t.lot)
     select r||jsonb_build_object('available',coalesce((select sum(t.available) from stock t where t.expiry is null or t.expiry>=current_date),0),
       'positions',(select jsonb_agg((to_jsonb(t)-'company_id')||
         case when t.expiry<current_date then '{"available":0}'::jsonb else '{}'::jsonb end) from defaults t)) into r;
     if action_='transfer' then
       r:=r||jsonb_build_object('hasDestination',exists(select from inv_stores s join inv_stocking z on z.store=s.id and z.item=selected
         where s.company_id=c and s.entity=w.entity and s.state='active' and s.id<>sid));
     elsif action_='receive' then
       select array_agg(t.id) into order_ids from (
         select f.id from finance_items f where f.company_id=c and f.kind='order' and f.body->>'type'='stock'
          and f.state='open' and (f.body->>'warehouse')::bigint=sid and (f.body->>'stockItem')::bigint=selected
          order by (f.id::text=x->>'order') desc,f.id desc limit 2)t;
     end if;
   end if;
 elsif v='lookup' then
   -- One bounded search per picker, including items outside the current grid.
   if action_ in ('employee','supplier','task','device','repair','dest','order','book') then
     with options as (
       select e.id::text id,e.name label,null::jsonb sites from public.employees e
        where action_='employee' and e.company_id=c and e.active
       union all select s.id::text,s.profile->>'name',s.profile->'sites' from ap_suppliers s
        where action_='supplier' and admin_ and s.company_id=c and s.profile->>'active'='true'
          and (x->>'supplier' is null or s.id::text=x->>'supplier')
       union all select t.id::text,p.code||' · '||t.name,null from projects p join wbs_nodes t on t.project_id=p.id
        where action_='task' and p.company_id=c and p.state='active' and p.unit=w.unit and t.kind='task'
       union all select di.id::text,di.code,null from projects p join wbs_nodes t on t.project_id=p.id
         join contract_lines l on l.id=coalesce(t.line_id,t.stage_line_id) join install_pivots di on di.contract_id=l.contract_id
        where action_='device' and p.company_id=c and p.state='active' and p.unit=w.unit and t.kind='task' and t.id::text=x->>'task'
       union all select a.id::text,a.vehicle||' · '||a.description,null from repairs a
        where action_='repair' and a.company_id=c and a.unit=w.unit and a.status in ('open','progress')
       union all select d.id::text,d.code,to_jsonb(d.bins) from inv_stores d join inv_stocking z on z.store=d.id and z.item=selected
        where action_='dest' and d.company_id=c and d.entity=w.entity and d.state='active' and d.id<>sid
          and exists(select from inv_stocking where store=sid and item=selected and company_id=c)
       union all select f.id::text,concat_ws(' · ',f.code,f.body->>'supplier',
          (f.body->>'units')::int-coalesce((f.body->>'receivedUnits')::int,0)),null
        from finance_items f where action_='order' and f.company_id=c and f.kind='order' and f.body->>'type'='stock'
          and f.state='open' and (f.body->>'warehouse')::bigint=sid and (f.body->>'stockItem')::bigint=selected
       union all select f.code,f.code,null from finance_items f
        where action_='book' and admin_ and f.company_id=c and f.kind='book' and f.state='active' and f.body->>'unit'=w.unit
     ) select jsonb_agg(t order by t.id) into page_ from (
       select * from options o where (term='' or strpos(catalog_norm(o.label),term)>0)
       and (cursor_ is null or o.id>cursor_->>'id') order by o.id limit n+1) t;
     return jsonb_build_object('options',coalesce(page_ - n,'[]'::jsonb),
       'next',case when jsonb_array_length(page_)>n then jsonb_build_object('id',page_->(n-1)->'id') end);
   end if;
   select array_agg(t.id order by t.code) into item_ids from (
    select i.id,i.code from inv_catalog i where i.company_id=c and i.entity=w.entity and i.state='active'
       and (cursor_ is null or i.code>cursor_->>'code')
       and (action_='enable') <> exists(select from inv_stocking z where z.store=sid and z.item=i.id)
       and case when action_='loan' then i.kind in ('tool','customer')
                when action_ in ('pr','project','repair_item','issue','capitalize') then i.kind in ('stock','consumable') else true end
       and (term='' or strpos(catalog_norm(concat_ws(' ',i.code,i.name,i.arabic,i.barcode,i.category,i.color,i.specification)),term)>0)
     order by i.code limit n+1) t;
   if cardinality(item_ids)>n then
     item_ids:=item_ids[1:n];
     select jsonb_build_object('code',code) into next_ from inv_catalog where id=item_ids[n];
   end if;
 elsif v='import' then
   if not admin_ or jsonb_array_length(x->'codes')>20 then raise exception 'inv_fields'; end if;
   select array_agg(i.id) into item_ids from inv_stocking z join inv_catalog i on i.id=z.item
     where z.company_id=c and z.store=sid and i.state='active' and i.code in (select jsonb_array_elements_text(x->'codes'));
 elsif v in ('stock','reorder') then
   if v='stock' then
     r:=r||jsonb_build_object('existing',exists(select from inv_catalog i where i.company_id=c and i.entity=w.entity and i.state='active'
       and not exists(select from inv_stocking z where z.store=sid and z.item=i.id)));
     if admin_ then
       r:=r||jsonb_build_object('catalogCounts',jsonb_build_object(
         'item',(select count(*) from catalog_submissions q where q.company_id=c and q.kind='item'),
         'asset',(select count(*) from catalog_submissions q where q.company_id=c and q.kind='asset')));
     end if;
   end if;
   select array_agg(t.id order by t.code) into item_ids from (
    select i.id,i.code from inv_stocking z join inv_catalog i on i.id=z.item
     where z.company_id=c and z.store=sid and (cursor_ is null or i.code>cursor_->>'code')
       and (term='' or strpos(catalog_norm(concat_ws(' ',i.code,i.name,i.arabic,i.color,i.specification,i.category,i.uom,i.barcode)),term)>0
         or exists(select from inv_positions b where b.company_id=c and b.store=sid and b.item=i.id
           and strpos(catalog_norm(concat_ws(' ',b.lot,inv_bin_search(b.bin))),term)>0))
       and (v<>'reorder' or (select tot.units<=z.minimum and tot.units<z.maximum from (
         select coalesce((select sum(case when t.bucket='transit' then t.qty when t.expiry<current_date then 0 else t.available end)
           from inv_positions t where t.company_id=c and t.store=sid and t.item=i.id),0)
         + coalesce((select sum((f.body->>'units')::int-coalesce((f.body->>'receivedUnits')::int,0))
           from finance_items f where f.company_id=c and f.kind in ('pr','order') and f.body->>'type'='stock' and f.state='open'
             and (f.body->>'warehouse')::bigint=sid and (f.body->>'stockItem')::bigint=i.id),0) units) tot))
     order by i.code limit n+1) t;
   if cardinality(item_ids)>n then
     item_ids:=item_ids[1:n];
     select jsonb_build_object('code',code) into next_ from inv_catalog where id=item_ids[n];
   end if;
   -- Aggregate on the server, never send all the lots for a stock page.
   r:=r||jsonb_build_object('balances',(select jsonb_object_agg(t.item,to_jsonb(t)-'item') from (
     select b.item,sum(b.qty) qty,sum(b.reserved) reserved,sum(case when b.expiry<current_date then 0 else b.available end) available,
       sum(b.qty) filter(where b.bucket='transit') transit,sum(b.qty) filter(where b.bucket='hold') hold
     from inv_positions b where b.company_id=c and b.store=sid and b.item=any(item_ids) group by b.item) t));
   if v='reorder' then
     r:=r||jsonb_build_object('expected',(select jsonb_object_agg(t.item,t.qty) from (
       select f.body->>'stockItem' item,sum((f.body->>'units')::int-coalesce((f.body->>'receivedUnits')::int,0)) qty
         from finance_items f where f.company_id=c and f.kind in ('pr','order') and f.body->>'type'='stock' and f.state='open'
         and (f.body->>'warehouse')::bigint=sid and (f.body->>'stockItem')::bigint=any(item_ids) group by 1)t));
   end if;
 elsif v='positions' then
   select jsonb_agg(t order by t.key) into page_ from (
     select b.item,b.store,b.bin,b.lot,b.bucket,b.qty,b.expiry,b.reserved,case when b.expiry<current_date then 0 else b.available end available,
       k.key
     from inv_positions b join inv_catalog i on i.id=b.item
     cross join lateral (select jsonb_build_array(coalesce(b.expiry::text,'~'),b.bin,b.lot,b.item,b.bucket) key) k
     where b.company_id=c and b.store=sid and (selected is null or b.item=selected)
       and (x->>'bucket' is null or b.bucket=x->>'bucket') and (x->>'originalLot' is null or b.lot=x->>'originalLot')
       and (cursor_ is null or k.key>cursor_)
       and (term='' or strpos(catalog_norm(concat_ws(' ',i.code,i.name,i.arabic,i.barcode,b.lot,inv_bin_search(b.bin))),term)>0)
     order by k.key limit n+1) t;
   if jsonb_array_length(page_)>n then next_:=page_->(n-1)->'key'; page_:=page_ - n; end if;
   if x->>'picker'='true' then return jsonb_build_object('positions',coalesce(page_,'[]'),'next',next_); end if;
   select array_agg(distinct (b->>'item')::bigint) into item_ids from jsonb_array_elements(page_) b;
   r:=r||jsonb_build_object('positions',coalesce(page_,'[]'));
 elsif v='movements' then
   select jsonb_agg(t.row_ order by t.id desc) into page_ from (
     select l.id,(to_jsonb(l)-'company_id'-'value_minor')||jsonb_build_object('value',case when admin_ then l.value_minor::text end) row_
     from inv_legs l join inv_catalog i on i.id=l.item join inv_docs d on d.id=l.doc
     where l.company_id=c and l.store=sid and (selected is null or l.item=selected)
       and (cursor_ is null or l.id<(cursor_->>'id')::bigint)
       and (term='' or strpos(catalog_norm(concat_ws(' ',i.code,i.name,i.arabic,i.barcode,l.lot,inv_bin_search(l.bin),d.ref)),term)>0)
     order by l.id desc limit n+1) t;
   if jsonb_array_length(page_)>n then next_:=jsonb_build_object('id',page_->(n-1)->'id'); page_:=page_ - n; end if;
   select array_agg(distinct (b->>'item')::bigint),array_agg(distinct (b->>'doc')::bigint)
     into item_ids,doc_ids from jsonb_array_elements(page_) b;
   r:=r||jsonb_build_object('movements',coalesce(page_,'[]'),'docs',(select jsonb_agg(jsonb_build_object(
     'id',d.id,'day',d.day,'ref',d.ref,'kind',d.kind,'journal_id',d.journal_id)) from inv_docs d where d.company_id=c and d.id=any(doc_ids)));
 elsif v in ('docs','loans','transfers','purchases') then
   -- Purchase orders and receipt documents share one page budget.
   with candidates as not materialized (
     select 0 grp,f.id,f.body->>'stockItem' sku,'' state from finance_items f
      join inv_catalog i on i.company_id=c and i.id=(f.body->>'stockItem')::bigint
      where v='purchases' and state_='' and f.company_id=c and f.kind in ('pr','order')
       and f.body->>'type'='stock' and f.state='open' and f.body->>'warehouse'=sid::text
       and (selected is null or i.id=selected)
       and (term='' or strpos(catalog_norm(concat_ws(' ',f.code,i.code,i.name,i.arabic,i.barcode,f.body->>'supplier')),term)>0)
     union all
     select 1,d.id,d.item::text,d.state from inv_docs d join inv_catalog i on i.id=d.item
      join inv_actors ia on ia.company_id=c and ia.id=d.actor left join public.employees e on e.id=ia.employee
      left join finance_items f on f.id=d.operation_id
      left join inv_stores src on src.id=d.store left join inv_stores dest on dest.id=d.dest
      left join inv_docs orig on orig.id=d.split_from
      where d.company_id=c and (d.store=sid or d.dest=sid) and (selected is null or d.item=selected)
       and case v when 'transfers' then d.kind='transfer' when 'purchases' then d.kind in ('pr','receive','supplier_return')
         when 'loans' then d.kind='loan' and d.state='posted' and d.qty>coalesce((select sum(z.qty) from inv_docs z
           where z.company_id=c and z.original=d.id and z.state='posted'),0) else true end
       and (term='' or strpos(catalog_norm(concat_ws(' ',i.code,i.name,i.arabic,i.barcode,d.ref,d.lot,d.body->>'note',
          case when admin_ then f.body->>'po' end,coalesce(e.name,ia.manager_name),src.code,dest.code,d.handover,orig.ref)),term)>0)
   ), chosen as (
     select * from candidates t where (state_='' or t.state=state_)
       and (cursor_ is null or t.grp>(cursor_->>'grp')::int or
         (t.grp=(cursor_->>'grp')::int and t.id<(cursor_->>'id')::bigint))
     order by grp,id desc limit n+1)
   select jsonb_agg(t order by grp,id desc),
     case when v='transfers' then (select jsonb_object_agg(z.state,z.qty) from (
       select state,count(*) qty from candidates group by state)z) end
     into page_,refs from chosen t;
   if jsonb_array_length(page_)>n then next_:=(page_->(n-1))-array['sku','state']; page_:=page_ - n; end if;
   select array_agg(distinct (b->>'sku')::bigint),array_agg((b->>'id')::bigint) filter(where b->>'grp'='1'),
     array_agg((b->>'id')::bigint) filter(where b->>'grp'='0')
     into item_ids,doc_ids,order_ids from jsonb_array_elements(page_) b;
   r:=r||jsonb_build_object('states',coalesce(refs,'{}'),'docs',(select jsonb_agg(
     (to_jsonb(d)-'company_id'-'body'-'amount')||jsonb_build_object(
       'actorName',coalesce(e.name,ia.manager_name),'note',d.body->>'note','direction',d.body->>'direction','hold',d.body->>'hold',
       'employee',d.body->>'employee','task',d.body->>'task','book',d.body->>'book','device',d.body->>'device',
       'order',d.body->>'order','due',d.body->>'due','sourceCode',src.code,'destCode',dest.code,'originalRef',orig.ref,
       'originalKind',orig.kind,'splitRef',split.ref,'custodian',cust.name,'taskLabel',p.code||' · '||t.name,
       'repairLabel',rep.vehicle||' · '||rep.description,
       'children',case when d.kind='transfer' then (select jsonb_agg(jsonb_build_object('ref',z.ref,'kind',z.kind,'qty',z.qty,'state',z.state))
         from inv_docs z where z.company_id=c and z.original=d.id and (z.store=sid or z.dest=sid)) end,
       'remaining',d.qty-coalesce((select sum(z.qty) from inv_docs z where z.company_id=c and z.original=d.id and z.state='posted'),0)
         -coalesce((select sum(m.qty) from inv_matches m where m.receipt=d.id),0))||
       case when admin_ then jsonb_build_object('amount',coalesce(d.amount::text,d.body->>'amount'),'price',coalesce(d.body->>'price',f.body->>'price'),
         'existingGL',d.body->>'existingGL','offset',d.body->'offset','status',j.status,'journalVersion',j.version,
         'supplier',f.body->>'supplier','po',f.body->>'po',
         'supplierSites',(select su.profile->'sites' from ap_suppliers su where su.company_id=c and su.id::text=f.body->>'stockSupplier' and su.profile->>'active'='true'),'supplierId',f.body->'stockSupplier','assetState',f.state,
         'matches',(select jsonb_agg(jsonb_build_object('invoice',a.body->>'number','qty',m.qty,'state',a.state,'journal',a.journal_id))
           from inv_matches m join ap_invoices a on a.id=m.invoice where m.receipt=d.id)) else '{}'::jsonb end order by d.id desc)
     from inv_docs d join inv_actors ia on ia.company_id=c and ia.id=d.actor left join public.employees e on e.id=ia.employee
       left join inv_stores src on src.id=d.store left join inv_stores dest on dest.id=d.dest
       left join inv_docs orig on orig.id=d.original and (orig.store=sid or orig.dest=sid)
       left join inv_docs split on split.id=d.split_from and (split.store=sid or split.dest=sid)
       left join public.employees cust on cust.id=(d.body->>'employee')::uuid and cust.company_id=c
       left join wbs_nodes t on t.id=(d.body->>'task')::uuid and t.company_id=c left join projects p on p.id=t.project_id
       left join repairs rep on rep.id=d.repair_id and rep.company_id=c
       left join finance_journals j on j.id=d.journal_id left join finance_items f on f.id=d.operation_id
     where d.company_id=c and d.id=any(doc_ids)));
 end if;
 if v not in ('lookup','form','import') then
   r:=r||jsonb_build_object('months',(select jsonb_agg(to_char(month_start,'YYYY-MM')) from finance_periods
      where company_id=c and module='INV' and inv_close is null),
     'pending',(select count(*) from inv_docs where company_id=c and store=sid and state in ('review','counting')),
     'hasActive',exists(select from inv_stocking z join inv_catalog i on i.id=z.item where z.store=sid and i.state='active'));
 end if;
 if selected is not null and v in ('positions','movements','purchases','docs','loans')
   and exists(select from inv_stocking z where z.store=sid and z.item=selected and z.company_id=c) then
   item_ids:=array_append(item_ids,selected);
 end if;
 if cardinality(order_ids)>0 then
   r:=r||jsonb_build_object('purchases',(select jsonb_agg(jsonb_build_object('id',f.id,'version',f.version,'code',f.code,'kind',f.kind,
     'store',f.body->'warehouse','item',f.body->'stockItem','supplier',f.body->>'supplier','supplierId',f.body->>'stockSupplier',
     'balance',(f.body->>'units')::int-coalesce((f.body->>'receivedUnits')::int,0),
     'price',case when admin_ then f.body->>'price' end) order by f.id desc) from finance_items f where f.company_id=c and f.id=any(order_ids)));
 end if;
 if cardinality(item_ids)>0 then
   r:=r||jsonb_build_object('items',(select jsonb_agg((to_jsonb(i)-'company_id'-'account'-'expense'-'variance'-'accrual')||
     case when admin_ and selected=i.id then jsonb_build_object('account',i.account,'accrual',i.accrual,'expense',i.expense,'variance',i.variance,
       'value',(select coalesce(sum(l.value_minor),0)::text from inv_legs l where l.company_id=c and l.item=i.id))
       when admin_ and v in ('stock','reorder') then jsonb_build_object('account',i.account) else '{}'::jsonb end order by i.code)
     from inv_catalog i where i.company_id=c and i.id=any(item_ids)),
     'links',(select jsonb_agg(to_jsonb(z)-'company_id') from inv_stocking z where z.store=sid and z.item=any(item_ids)));
 end if;
 return r||jsonb_build_object('next',next_);
end $$;
revoke all on function agronova_private.inv_page(public.employees,jsonb),agronova_private.inv_bin_search(text) from public,anon,authenticated,service_role;

-- Dispatch inside the existing authenticated RPC, after its employee/manager checks.
do $patch$
declare f text:=pg_get_functiondef('public.inventory_workspace(uuid,text,jsonb)'::regprocedure);
 needle text:='if a=''inv_load'' then return agronova_private.inv_snapshot(who); end if;';
begin
 -- Earlier deployments used the same function through the private search path.
 if strpos(f,needle)=0 then needle:=replace(needle,'agronova_private.',''); end if;
 if strpos(f,needle)=0 or strpos(substr(f,strpos(f,needle)+length(needle)),needle)>0 then
   raise exception 'Unexpected inventory workspace version';
 end if;
 execute replace(f,needle,'if a=''inv_load'' and x ? ''view'' then return agronova_private.inv_page(who,x); end if; '||needle);
end $patch$;
-- Keep the existing validation, price masking, scope and write paths. The
-- visible page is indexed by descending submission id. Only page one needs
-- exact record/unit totals. Older clients can continue to request totals.
do $catalog$
declare f text:=replace(pg_get_functiondef('public.catalog_entry(text,jsonb)'::regprocedure),chr(13),'');
 p int; q int;
begin
 p:=strpos(f,'n:=greatest(1,least(200,');
 q:=strpos(f,'select q.id,q.version,q.payload,q.submitted_at,q.updated_at,state.status,');
 if p=0 or q<p or strpos(f,'left join positions pos on pos.item=q.item')=0 then raise exception 'Unexpected register version'; end if;
 f:=replace(f,$a$'before','limit','filters'$a$,$b$'before','limit','filters','paged'$b$);
 p:=strpos(f,'n:=greatest(1,least(200,');
 q:=strpos(f,'select q.id,q.version,q.payload,q.submitted_at,q.updated_at,state.status,');
 f:=left(f,p-1)||$new$n:=greatest(1,least(20,coalesce((x->>'limit')::int,20)));
   with matches as not materialized (
     $new$||substr(f,q);
 f:=replace(f,'left join positions pos on pos.item=q.item',$new$left join lateral (
       select sum(j.qty) qty,sum(j.available) filter(where j.expiry is null or j.expiry>=current_date) available,
         sum(j.qty) filter(where j.expiry<current_date) expired,
         sum(j.qty) filter(where j.expiry between current_date and current_date+30) expiring,sum(j.reserved) reserved
       from agronova_private.inv_positions j where j.company_id=a.company_id and k='item' and j.item=q.item
         and (a.inventory_manager or j.store=s.id)
     ) pos on true$new$);
 f:=replace(f,$a$and agronova_private.catalog_match(q.payload,state.lines,filters-'stockDue',state.missing)$a$,
   $b$and (filters='{}' or agronova_private.catalog_match(q.payload,state.lines,filters-'stockDue',state.missing))$b$);
 f:=replace(f,$a$'count',(select count(*) from matches),
     'quantity',(select coalesce(sum(quantity),0) from matches)$a$,$b$'count',case when not (x?'paged' and x?'before') then
       case when term='' and filters='{}' and filter_='' then (select count(*) from agronova_private.catalog_submissions s1
         where s1.company_id=a.company_id and s1.kind=k and (a.inventory_manager or (s1.store=s.id and s1.actor=a.user_id)))
       else (select count(*) from matches) end end,
     'quantity',case when not (x?'paged' and (x?'before' or k='item')) then (select coalesce(sum(quantity),0) from matches) end$b$);
 if strpos(f,'s1.company_id')=0 or strpos(f,$a$'filters','paged'$a$)=0 then raise exception 'Unexpected register totals'; end if;
 -- Page change history with a unique tie breaker for revisions in one transaction.
 p:=strpos(f,$a$if p_action='history' then$a$);
 q:=strpos(f,$a$elsif p_action='document' then$a$);
 if p=0 or q<p then raise exception 'Unexpected history version'; end if;
 f:=left(f,p-1)||$new$if p_action='history' then
     with revisions as (
       select v.saved_at,coalesce(ca.display_name,(select e.name from public.employees e where e.company_id=a.company_id and e.user_id=v.actor)) author,
         v.request->>'location' location,v.request->>'room' room,v.request->>'department' department,v.request->>'employee' employee,
         v.request->>'units' units,v.request->>'condition' condition,v.request->'purchases' purchases
       from agronova_private.catalog_versions v left join agronova_private.catalog_access ca on v.actor=ca.user_id and ca.company_id=a.company_id
       where v.submission=prior.id order by v.saved_at desc,v.actor,v.token limit 21 offset greatest(0,coalesce((x->>'offset')::int,0)))
     select jsonb_build_object('rows',coalesce(jsonb_agg(t)-20,'[]'::jsonb),'more',count(*)>20) into result from revisions t;
     return result;
   $new$||substr(f,q);
 -- New pickers read one field, scoped to the relevant type or category.
 -- Old versions still call choices without a field.
 if strpos(f,$a$if p_action='option' then$a$)=0 then raise exception 'Unexpected options version'; end if;
 f:=replace(f,$a$if p_action='option' then$a$,$new$if p_action='choices' and f is not null then
     term:=agronova_private.catalog_norm(coalesce(x->>'search',''));
     if length(term)>160 then raise exception 'invalid_fields'; end if;
     with options as (
       select o.field,o.label,o.scope from agronova_private.catalog_choices o
       where o.company_id=a.company_id and o.kind=k and o.field=f
         and (a.inventory_manager or o.field not in ('supplier','employee','location','room','building','bin'))
         and (not x?'scope' or o.scope in ('',scope_)) and (term='' or strpos(o.normalized,term)>0)
       order by (o.normalized=term) desc,o.normalized,o.scope
       limit 21 offset greatest(0,coalesce((x->>'offset')::int,0)))
     select jsonb_build_object('rows',coalesce(jsonb_agg(t)-20,'[]'::jsonb),'more',count(*)>20) into result from options t;
     return result;
   end if;
   if p_action='option' then$new$);
 execute f;
end $catalog$;
notify pgrst,'reload schema';
commit;
