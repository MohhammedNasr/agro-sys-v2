begin;

-- Drafts belong to one administrator in one company. An approved snapshot is
-- never reconstructed from client input when the user elects to activate it.
create table agronova_private.finance_drafts (
  company_id uuid not null references public.companies(id),
  actor uuid not null,
  revision int not null,
  base_version int not null,
  state text not null check (state in ('draft','approved','activating','active')),
  body jsonb,
  config jsonb,
  approved_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key(company_id,actor)
);
alter table agronova_private.finance_drafts enable row level security;
revoke all on agronova_private.finance_drafts from public, anon, authenticated;

-- Reuse the same graph checks at approval and at actual activation.
create trigger check_draft_hierarchy after update of config on agronova_private.finance_drafts
  for each row when (new.config is not null)
  execute function agronova_private.finance_check_hierarchy();

create function agronova_private.finance_require_approval() returns trigger
language plpgsql set search_path='' as $$
begin
  if not exists (
    select from agronova_private.finance_drafts d
    where d.company_id=new.company_id and d.actor=auth.uid() and d.state='activating'
      and d.base_version=new.revision-1 and d.config=new.config
  ) then raise exception 'approval_required'; end if;
  return new;
end $$;
revoke all on function agronova_private.finance_require_approval() from public, anon, authenticated;

create trigger require_finance_approval after insert or update of config on agronova_private.finance_setup
  for each row execute function agronova_private.finance_require_approval();

create function public.finance_draft(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  uid_ uuid:=auth.uid();
  d agronova_private.finance_drafts%rowtype;
  current_setup jsonb;
  v int;
  result jsonb;
begin
  if uid_ is null or not exists (
    select from public.employees where user_id=uid_ and company_id=p_company
      and active and role='admin'
  ) then raise exception 'access_denied'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  select * into d from agronova_private.finance_drafts
    where actor=uid_ and company_id=p_company;
  select config,revision into current_setup,v from agronova_private.finance_setup
    where company_id=p_company;
  v:=coalesce(v,0);
  if p_action='draft_load' then
    return jsonb_build_object('revision',coalesce(d.revision,0),'base',coalesce(d.base_version,v),
      'state',d.state,'draft',d.body,'approved',d.config,'updated_at',d.updated_at,'version',v);
  end if;
  if (p_data->>'revision')::int is distinct from coalesce(d.revision,0)
    or (p_data->>'base')::int is distinct from v then raise exception 'stale'; end if;
  if p_action='draft_save' then
    if (jsonb_typeof(p_data->'draft')='object' and length((p_data->'draft')::text)<=6000000)
      is not true then raise exception 'invalid_draft'; end if;
    insert into agronova_private.finance_drafts(company_id,actor,revision,base_version,state,body)
      values(p_company,uid_,coalesce(d.revision,0)+1,v,'draft',p_data->'draft')
      on conflict(company_id,actor) do update set revision=excluded.revision,base_version=v,
        state='draft',body=excluded.body,config=null,approved_at=null,updated_at=now()
      returning * into d;
  elsif p_action='draft_approve' then
    if d.state is distinct from 'draft' or d.base_version<>v
      or d.body is distinct from p_data->'draft'
      then raise exception 'stale'; end if;
    if jsonb_typeof(p_data#>'{setup,hierarchy}') is distinct from 'object'
      then raise exception 'invalid_hierarchy'; end if;
    perform agronova_private.finance_validate(p_data->'setup',current_setup);
    if current_setup ? 'hierarchy' and exists(
      select from jsonb_each(current_setup->'hierarchy') s, lateral jsonb_each(s.value) p
      where ((p_data#>'{setup,hierarchy}')->s.key->p.key)-'parent' is distinct from p.value-'parent'
       or (p.value->>'parent'<>'' and (p_data#>'{setup,hierarchy}')->s.key->p.key is distinct from p.value)
    ) then raise exception 'setup_locked'; end if;
    update agronova_private.finance_drafts set revision=d.revision+1,state='approved',
      config=p_data->'setup',approved_at=now(),updated_at=now()
      where company_id=p_company and actor=uid_ returning * into d;
  elsif p_action='draft_activate' then
    if d.state is distinct from 'approved' or d.base_version<>v or d.config is null
      or p_data ? 'setup' or p_data ? 'draft' then raise exception 'approval_required'; end if;
    update agronova_private.finance_drafts set state='activating'
      where company_id=p_company and actor=uid_;
    result:=public.finance_workspace(p_company,'setup',jsonb_build_object('version',v,'setup',d.config));
    update agronova_private.finance_drafts set revision=d.revision+1,state='active',base_version=v+1,
      config=null,body=null,updated_at=now()
      where company_id=p_company and actor=uid_ returning * into d;
    return result||jsonb_build_object('revision',d.revision,'state',d.state);
  else raise exception 'unknown_action'; end if;
  return jsonb_build_object('revision',d.revision,'state',d.state,'updated_at',d.updated_at);
end $$;
revoke all on function public.finance_draft(uuid,text,jsonb) from public,anon;
grant execute on function public.finance_draft(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
