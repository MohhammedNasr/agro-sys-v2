-- Reuse the same catalog, scoped to the signed-in administrator's company.
-- Do not grant a second login, create employees or change warehouse balances.
begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;
create function pg_temp.warehouse_patch(src text,needle text,replacement text) returns text
language plpgsql as $$
begin
 src:=replace(src,chr(13)||chr(10),chr(10));
 needle:=replace(needle,chr(13)||chr(10),chr(10));
 if strpos(src,needle)=0 or strpos(substr(src,strpos(src,needle)+length(needle)),needle)>0 then
  raise exception 'Unexpected catalog version at %',left(needle,70);
 end if;
 return replace(src,needle,replacement);
end $$;

do $migration$
declare f text:=pg_get_functiondef('public.catalog_entry(text,jsonb)'::regprocedure);
begin
 f:=pg_temp.warehouse_patch(f,$old$select * into a from agronova_private.catalog_access where user_id=auth.uid() for share;
 if not found then
   if p_action='context' then return null; end if;
   raise exception 'access_denied' using errcode='42501';
 end if;$old$,$new$if x?'_company' then
   if p_action not in ('register','choices','option','item','asset','document','attach','history','asset_batch') or x?'store'
     then raise exception 'access_denied' using errcode='42501'; end if;
   select e.user_id,e.company_id,e.name,w.id,true
   into a.user_id,a.company_id,a.display_name,a.store,a.inventory_manager
   from public.employees e join agronova_private.inv_stores w on w.company_id=e.company_id
   where e.company_id=(x->>'_company')::uuid and w.id=(x->>'_store')::bigint
     and e.user_id=auth.uid() and e.active and e.role='admin' for share of e;
   if not found then raise exception 'access_denied' using errcode='42501'; end if;
   x:=x-array['_company','_store'];
 else
   select * into a from agronova_private.catalog_access where user_id=auth.uid() for share;
   if not found then
     if p_action='context' then return null; end if;
     raise exception 'access_denied' using errcode='42501';
   end if;
 end if;$new$);
 f:=pg_temp.warehouse_patch(f,$old$perform public.catalog_entry('asset',result);$old$,$new$perform public.catalog_entry('asset',result||
     case when p_data?'_company' then jsonb_build_object('_company',a.company_id,'_store',a.store) else '{}'::jsonb end);$new$);
 f:=pg_temp.warehouse_patch(f,'ca.display_name author',
   'coalesce(ca.display_name,(select e.name from public.employees e where e.company_id=a.company_id and e.user_id=v.actor)) author');
 execute f;
 f:=pg_get_functiondef('agronova_private.inv_snapshot(public.employees)'::regprocedure);
 f:=pg_temp.warehouse_patch(f,'return r;',$new$if admin_ then
   r:=r||jsonb_build_object('catalogCounts',jsonb_build_object(
     'item',(select count(*) from agronova_private.catalog_submissions q where q.company_id=c and q.kind='item'),
     'asset',(select count(*) from agronova_private.catalog_submissions q where q.company_id=c and q.kind='asset')));
 end if;
 return r;$new$);
 execute f;
end $migration$;
notify pgrst, 'reload schema';
commit;
