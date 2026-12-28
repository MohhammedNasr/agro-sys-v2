-- Reversible catalog deletion. Keep identifiers reserved, with all revisions,
-- attachments, costs and warehouse settings still attached to the same IDs.
begin;
set local lock_timeout='5s';
set local search_path=pg_catalog,pg_temp;
alter table agronova_private.catalog_submissions
  add column deleted_at timestamptz,
  add column previous_state text;
alter table agronova_private.inv_catalog add column notes text;
create index catalog_deleted on agronova_private.catalog_submissions(company_id,kind,id desc)
  where deleted_at is not null;
create index inv_docs_catalog_ref on agronova_private.inv_docs(company_id,item);
create table agronova_private.catalog_lifecycle(
  submission bigint not null references agronova_private.catalog_submissions(id),
  version int not null, actor uuid not null,
  action text not null check(action in ('delete','restore')),
  occurred_at timestamptz not null default now(),
  primary key(submission,version)
);
alter table agronova_private.catalog_lifecycle enable row level security;
revoke all on agronova_private.catalog_lifecycle from public,anon,authenticated,service_role;

create function agronova_private.catalog_change_visibility(
  c uuid, actor_id uuid, action_ text, input jsonb
) returns jsonb language plpgsql set search_path='' as $$
declare
  r agronova_private.catalog_submissions;
  i agronova_private.inv_catalog;
  removing boolean:=action_='delete';
begin
  if (action_ in ('delete','restore') and input->>'kind' in ('item','asset')
      and input ?& array['id','version','kind'] and input-array['id','version','kind']='{}') is not true
    then raise exception 'invalid_fields' using errcode='22023'; end if;
  -- Serialize with stock, purchasing, catalog edits and fixed-asset linking.
  perform pg_advisory_xact_lock(hashtextextended(c::text,119));
  select * into r from agronova_private.catalog_submissions
    where company_id=c and kind=input->>'kind' and id=(input->>'id')::bigint
      and version=(input->>'version')::int and (deleted_at is null)=removing for update;
  if not found then raise exception 'stale'; end if;
  if r.asset is not null then raise exception 'catalog_accounting_link'; end if;
  if r.kind='item' then
    select * into strict i from agronova_private.inv_catalog where company_id=c and id=r.item for update;
    if removing and (exists(select from agronova_private.inv_docs d where d.company_id=c and d.item=i.id)
        or exists(select from agronova_private.inv_legs l where l.company_id=c and l.item=i.id))
      then raise exception 'catalog_stock_link'; end if;
    if removing and (i.account is not null or exists(select from agronova_private.finance_items f
        where f.company_id=c and f.body->>'stockItem'=i.id::text))
      then raise exception 'catalog_accounting_link'; end if;
    if removing and i.state='disabled' or not removing and (i.state<>'disabled' or r.previous_state is null)
      then raise exception 'stale'; end if;
    update agronova_private.inv_catalog
      set state=case when removing then 'disabled' else r.previous_state end,
          catalog_version=catalog_version+1 where id=i.id;
  end if;
  update agronova_private.catalog_submissions
    set version=version+1,updated_at=now(),deleted_at=case when removing then now() end,
        previous_state=case when removing then i.state end where id=r.id;
  insert into agronova_private.catalog_lifecycle(submission,version,actor,action)
    values(r.id,r.version+1,actor_id,action_);
  return jsonb_build_object('saved',true,'version',r.version+1);
end $$;
revoke all on function agronova_private.catalog_change_visibility(uuid,uuid,text,jsonb)
  from public,anon,authenticated,service_role;

-- Fail the whole transaction if a deployed function differs from the expected version.
create function pg_temp.catalog_patch(src text,needle text,replacement text) returns text
language plpgsql as $$
begin
 src:=replace(src,chr(13),'');
 if strpos(src,needle)=0 or strpos(substr(src,strpos(src,needle)+length(needle)),needle)>0
   then raise exception 'Unexpected catalog API at %',left(needle,80); end if;
 return replace(src,needle,replacement);
end $$;

do $migration$
declare f text:=pg_get_functiondef('public.catalog_entry(text,jsonb)'::regprocedure);
begin
 f:=pg_temp.catalog_patch(f,$a$'history','asset_batch') or x?'store'$a$,
   $b$'history','asset_batch','delete','restore') or x?'store'$b$);
 f:=pg_temp.catalog_patch(f,$a$'history','asset_batch') then$a$,
   $b$'history','asset_batch','delete','restore') then$b$);
 f:=pg_temp.catalog_patch(f,$a$if p_action='asset_batch' then$a$,$b$
 if p_action in ('delete','restore') then
   if a.inventory_manager is not true then raise exception 'access_denied' using errcode='42501'; end if;
   return agronova_private.catalog_change_visibility(a.company_id,a.user_id,p_action,x);
 end if;
 if p_action='asset_batch' then$b$);
 f:=pg_temp.catalog_patch(f,$a$'filters','paged'$a$,$b$'filters','paged','trash'$b$);
 f:=pg_temp.catalog_patch(f,$a$if p_action='register' then$a$,$b$if p_action='register' then
   if x?'trash' and (a.inventory_manager is not true or jsonb_typeof(x->'trash')<>'boolean')
     then raise exception 'access_denied' using errcode='42501'; end if;$b$);
 f:=pg_temp.catalog_patch(f,'and q.kind=k','and q.kind=k and (q.deleted_at is not null)=coalesce((x->>''trash'')::boolean,false)');
 f:=pg_temp.catalog_patch(f,'and s1.kind=k','and s1.kind=k and (s1.deleted_at is not null)=coalesce((x->>''trash'')::boolean,false)');
 f:=pg_temp.catalog_patch(f,'((q.asset is null or q.direct) and state.status','(q.deleted_at is null and (q.asset is null or q.direct) and state.status');
 f:=pg_temp.catalog_patch(f,'and q.version=v and (q.asset','and q.deleted_at is null and q.version=v and (q.asset');
 f:=pg_temp.catalog_patch(f,$a$and id=(x->>'id')::bigint for update;$a$,
   $b$and deleted_at is null and id=(x->>'id')::bigint for update;$b$);
 -- The legacy asset "description" is its name. Keep the optional free text
 -- separate. Omission by older clients preserves it, an empty string clears it.
 f:=pg_temp.catalog_patch(f,'term text; filter_ text;', 'notes_ text; term text; filter_ text;');
 f:=pg_temp.catalog_patch(f,$a$perform agronova_private.catalog_validate(x,lines,p_action='asset');$a$,$b$
 if x?'notes' and (jsonb_typeof(x->'notes')<>'string' or length(x->>'notes')>4000)
   then raise exception 'invalid_fields' using errcode='22023'; end if;
 notes_:=nullif(coalesce(x->>'notes',prior.payload->>'notes'),'');
 x:=x-'notes';
 perform agronova_private.catalog_validate(x,lines,p_action='asset');$b$);
 f:=pg_temp.catalog_patch(f,'color,specification,state)','color,specification,notes,state)');
 f:=pg_temp.catalog_patch(f,$a$btrim(x->>'specification'),case$a$,$b$btrim(x->>'specification'),notes_,case$b$);
 f:=pg_temp.catalog_patch(f,$a$specification=btrim(x->>'specification'),state=$a$,$b$specification=btrim(x->>'specification'),notes=notes_,state=$b$);
 f:=pg_temp.catalog_patch(f,'x:=x||detail;',$b$x:=x||detail;
 if notes_ is not null then x:=x||jsonb_build_object('notes',notes_); end if;$b$);
 execute f;

 f:=pg_get_functiondef('public.asset_inbox(uuid,text,jsonb)'::regprocedure);
 f:=pg_temp.catalog_patch(f,'and q.reviewed_at is null','and q.deleted_at is null and q.reviewed_at is null');
 f:=pg_temp.catalog_patch(f,'and reviewed_at is null and version','and deleted_at is null and reviewed_at is null and version');
 execute f;
 f:=pg_get_functiondef('agronova_private.inv_identity()'::regprocedure);
 f:=pg_temp.catalog_patch(f,'and asset is null and reviewed_at is null','and deleted_at is null and asset is null and reviewed_at is null');
 execute f;

 f:=pg_get_functiondef('agronova_private.inv_page(public.employees,jsonb)'::regprocedure);
 f:=pg_temp.catalog_patch(f,$a$q.company_id=c and q.kind='item'$a$,$b$q.company_id=c and q.deleted_at is null and q.kind='item'$b$);
 f:=pg_temp.catalog_patch(f,$a$q.company_id=c and q.kind='asset'$a$,$b$q.company_id=c and q.deleted_at is null and q.kind='asset'$b$);
 f:=pg_temp.catalog_patch(f,'z.store=sid and (cursor_ is null or i.code',$b$z.store=sid and i.state<>'disabled' and (cursor_ is null or i.code$b$);
 f:=pg_temp.catalog_patch(f,'i.color,i.specification,i.category','i.color,i.specification,i.notes,i.category');
 f:=pg_temp.catalog_patch(f,'i.category,i.color,i.specification','i.category,i.color,i.specification,i.notes');
 f:=pg_temp.catalog_patch(f,'i.company_id=c and i.id=any(item_ids)',$b$i.company_id=c and i.state<>'disabled' and i.id=any(item_ids)$b$);
 f:=pg_temp.catalog_patch(f,'where z.store=sid and z.item=any(item_ids)',$b$join inv_catalog ci on ci.id=z.item where ci.state<>'disabled' and z.store=sid and z.item=any(item_ids)$b$);
 execute f;
 f:=pg_get_functiondef('agronova_private.inv_snapshot(public.employees)'::regprocedure);
 f:=pg_temp.catalog_patch(f,$a$q.company_id=c and q.kind='item'$a$,$b$q.company_id=c and q.deleted_at is null and q.kind='item'$b$);
 f:=pg_temp.catalog_patch(f,$a$q.company_id=c and q.kind='asset'$a$,$b$q.company_id=c and q.deleted_at is null and q.kind='asset'$b$);
 f:=pg_temp.catalog_patch(f,'i.company_id=c and (admin_ or exists',$b$i.company_id=c and i.state<>'disabled' and (admin_ or exists$b$);
 f:=pg_temp.catalog_patch(f,'inv_stocking z where z.store=any(ids)',$b$inv_stocking z join agronova_private.inv_catalog ci on ci.id=z.item where ci.state<>'disabled' and z.store=any(ids)$b$);
 f:=pg_temp.catalog_patch(f,'inv_stocking t where t.store=w.id',$b$inv_stocking t join agronova_private.inv_catalog ci on ci.id=t.item where ci.state<>'disabled' and t.store=w.id$b$);
 execute f;
end $migration$;
notify pgrst,'reload schema';
commit;
