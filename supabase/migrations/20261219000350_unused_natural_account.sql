begin;
-- One correction per explicitly enabled administrator and company. Approve a single exact
-- rename, then use the existing separate activation and concurrency checks.
create table agronova_private.recode_access(
 company_id uuid not null, actor uuid not null, expires_at timestamptz not null,
 primary key(company_id,actor)
);
alter table agronova_private.recode_access enable row level security;
revoke all on agronova_private.recode_access from public,anon,authenticated;
create table agronova_private.account_corrections(
 company_id uuid not null, actor uuid not null, base int not null, prior_code text not null,
 next_code text not null, approved_at timestamptz not null, activated_at timestamptz,
 primary key(company_id,actor)
);
alter table agronova_private.account_corrections enable row level security;
revoke all on agronova_private.account_corrections from public,anon,authenticated;

create function agronova_private.unused_recode(c uuid,s jsonb,a text,b text)
returns jsonb language plpgsql set search_path='' as $$
declare v jsonb:=s#>array['values','2',a]; node jsonb:=s#>array['hierarchy','2',a];
begin
 if (a ~ '^[0-9]+$' and b ~ '^[0-9]+$' and length(b)=(s#>>'{widths,2}')::int
     and node->>'type' in ('Detail','Parent') and not ((s#>'{hierarchy,2}') ? b)
     and not ((s#>'{values,2}') ? b)) is not true then raise exception 'invalid_code'; end if;
 if exists(select from jsonb_each(s#>'{hierarchy,2}') x where x.value->>'parent'=a)
   or exists(select from agronova_private.finance_journals j,jsonb_array_elements(j.document->'lines') l
     where j.company_id=c and l#>>'{codes,2}' in (a,b))
   or exists(select from agronova_private.ap_suppliers x where x.company_id=c and x.profile->>'liability'=a)
   or exists(select from agronova_private.ap_invoices x where x.company_id=c and
     (x.body->>'taxAccount'=a or exists(select from jsonb_array_elements(x.accounting->'lines') l where l#>>'{codes,2}'=a)))
   or exists(select from (
     select profile as doc from agronova_private.ar_customers where company_id=c
     union all select to_jsonb(d) from agronova_private.ar_documents d where company_id=c
     union all select body from agronova_private.finance_items where company_id=c
     union all select to_jsonb(r) from agronova_private.project_rules r where company_id=c
     union all select snapshot from agronova_private.project_proposals where company_id=c
     union all select body from agronova_private.ppm_events where company_id=c
     union all select to_jsonb(m) from agronova_private.ppm_movements m where company_id=c
   ) refs where strpos(doc::text,to_jsonb(a)::text)>0)
   then raise exception 'segment_in_use'; end if;
 -- The project lifecycle extension is optional. PL/pgSQL resolves this
 -- statement only if the extension's table exists.
 if to_regclass('agronova_private.pc_wip') is not null then
   if exists(select from agronova_private.pc_wip w where company_id=c
     and (w.asset->>2=a or w.expense->>2=a)) then raise exception 'segment_in_use'; end if;
 end if;
 s:=jsonb_set(s #- array['hierarchy','2',a],array['hierarchy','2',b],node);
 if v is not null then s:=jsonb_set(s #- array['values','2',a],array['values','2',b],v); end if;
 if s->'disabled' ? ('2:'||a) then
   s:=jsonb_set(s #- array['disabled','2:'||a],array['disabled','2:'||b],'true');
 end if;
 return s;
end $$;
revoke all on function agronova_private.unused_recode(uuid,jsonb,text,text) from public,anon,authenticated;

create function public.finance_recode(p_company uuid,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d jsonb; cfg jsonb; a text:=p_data->>'old'; b text:=p_data->>'new'; result jsonb;
begin
 d:=public.finance_draft(p_company,'draft_load');
 if p_action is null or p_action not in ('recode_status','recode_approve') then raise exception 'unknown_action'; end if;
 if not exists(select from agronova_private.recode_access w
    where w.company_id=p_company and w.actor=auth.uid() and w.expires_at>clock_timestamp())
    or exists(select from agronova_private.account_corrections where company_id=p_company and actor=auth.uid()
      and activated_at is not null) then
   if p_action='recode_status' then return '{"enabled":false}'::jsonb; end if;
   raise exception 'recode_used';
 end if;
 if p_action='recode_status' then return '{"enabled":true}'::jsonb; end if;
 if d->>'state' in ('draft','approved','activating') then raise exception 'recode_draft'; end if;
 select config into cfg from agronova_private.finance_setup where company_id=p_company;
 cfg:=agronova_private.unused_recode(p_company,cfg,a,b);
 insert into agronova_private.account_corrections values(p_company,auth.uid(),(d->>'version')::int,a,b,clock_timestamp(),null)
 on conflict(company_id,actor) do update set prior_code=a,next_code=b,base=excluded.base,approved_at=excluded.approved_at;
 result:=public.finance_draft(p_company,'draft_save',p_data);
 result:=public.finance_draft(p_company,'draft_approve',p_data||jsonb_build_object('revision',result->'revision','setup',cfg));
 return result||jsonb_build_object('approved',cfg);
end $$;
revoke all on function public.finance_recode(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_recode(uuid,text,jsonb) to authenticated;

-- Retain all existing hierarchy checks. For this one exact change only,
-- compare against the freshly revalidated equivalent prior chart.
create or replace function agronova_private.finance_check_hierarchy()
returns trigger language plpgsql set search_path = '' as $$
declare
  correction agronova_private.account_corrections%rowtype;
  tree jsonb := new.config->'hierarchy';
  previous jsonb; prior jsonb;
  locked boolean; disabled jsonb:=coalesce(new.config->'disabled','{}'::jsonb);
  segment int;
  nodes jsonb;
  details jsonb;
  code text;
  node jsonb;
  ancestor text;
  path text[];
begin
  -- The same rule is checked twice. A first journal or AP dependency may
  -- have appeared after draft approval and before activation.
  if tg_table_name='finance_drafts' then
    select config into prior from agronova_private.finance_setup where company_id=new.company_id;
  elsif tg_op='UPDATE' then prior:=old.config; end if;
  if prior is not null then
    select * into correction from agronova_private.account_corrections
      where company_id=new.company_id and actor=auth.uid() and activated_at is null;
    if found and (prior#>'{hierarchy,2}') ? correction.prior_code
       and not ((new.config#>'{hierarchy,2}') ? correction.prior_code)
       and new.config=agronova_private.unused_recode(new.company_id,prior,correction.prior_code,correction.next_code) then
      if tg_table_name='finance_setup' then
        if old.revision<>correction.base then raise exception 'stale'; end if;
        if not exists(select from agronova_private.recode_access w
            where w.company_id=new.company_id and w.actor=auth.uid() and w.expires_at>clock_timestamp())
          then raise exception 'recode_used'; end if;
        update agronova_private.account_corrections set activated_at=clock_timestamp()
          where company_id=new.company_id and actor=auth.uid();
      end if;
      prior:=new.config;
    end if;
  end if;
  previous:=prior->'hierarchy';
  locked:=exists(select from agronova_private.finance_journals where company_id=new.company_id);
  if jsonb_typeof(disabled)<>'object' or exists (
    select from jsonb_each(disabled) d
    where d.key !~ '^[0-6]:[0-9]+$' or d.value<>'true'::jsonb
      or (tree->left(d.key,1) ? substr(d.key,3)) is not true
  ) then raise exception 'invalid_disabled'; end if;
  if prior is not null and locked and exists(
    select from jsonb_each(prior->'values') v,lateral jsonb_object_keys(v.value) k(code)
      where not (new.config->'values'->v.key ? k.code)
  ) then raise exception 'deletion_locked'; end if;
  if prior is not null and not locked then
    if exists(select from agronova_private.ap_suppliers s where s.company_id=new.company_id
         and not ((new.config#>'{values,2}') ? (s.profile->>'liability')))
       or exists(select from agronova_private.ap_invoices i,
         lateral jsonb_array_elements(i.accounting->'lines') l,
         lateral generate_series(0,6) n where i.company_id=new.company_id
           and not ((new.config->'values'->(n::text)) ? (l->'codes'->>n)))
      then raise exception 'segment_in_use'; end if;
  end if;
  if tree is null then
    if previous is not null then raise exception 'setup_locked'; end if;
    return new; -- older flat workbooks
  end if;
  if jsonb_typeof(tree) is distinct from 'object' then raise exception 'invalid_hierarchy'; end if;
  if (select count(*) from jsonb_object_keys(tree)) <> 7 then raise exception 'invalid_hierarchy'; end if;

  for segment in 0..6 loop
    nodes := tree->(segment::text);
    details := new.config->'values'->(segment::text);
    if jsonb_typeof(nodes) is distinct from 'object' then raise exception 'invalid_hierarchy'; end if;
    if locked and exists(select from jsonb_object_keys(previous->(segment::text)) k(code)
         where not (nodes ? k.code)) then raise exception 'deletion_locked'; end if;
    -- Only detach an assigned link before the first journal when the parent
    -- itself is being removed. Retained codes keep their metadata.
    if exists (
      select from jsonb_each(previous->(segment::text)) p
      where nodes ? p.key and (
        (nodes->p.key)-'parent' is distinct from p.value-'parent'
        or (p.value->>'parent'<>'' and nodes ? (p.value->>'parent') and nodes->p.key is distinct from p.value))
    ) then raise exception 'setup_locked'; end if;

    if exists(select from jsonb_object_keys(details) d(k)
              where nodes->d.k->>'type' is distinct from 'Detail')
      then raise exception 'invalid_hierarchy'; end if;
    for code, node in select * from jsonb_each(nodes) loop
      if (code ~ '^[0-9]+$' and length(code) = (new.config->'widths'->>segment)::int
          and jsonb_typeof(node) = 'object'
          and jsonb_typeof(node->'name') = 'string'
          and length(btrim(node->>'name')) between 1 and 250
          and jsonb_typeof(node->'parent') = 'string'
          and node->>'type' in ('Parent','Detail')
          and ((node->>'type' = 'Detail') = (details ? code))
          and (segment = 0 or node->>'type' = 'Parent'
               or details->code = jsonb_build_array(node->'name',node->'account'))
          and (case when segment = 2
                    then node->>'account' in ('Asset','Liability','Equity','Revenue','Expense')
                    else node->>'account' = '' end)
      ) is not true then raise exception 'invalid_hierarchy'; end if;

      ancestor := node->>'parent';
      if ancestor<>'' and disabled ? (segment::text||':'||ancestor)
        and previous->(segment::text)->code->>'parent' is distinct from ancestor
        then raise exception 'disabled_segment'; end if;
      path := array[code];
      while ancestor <> '' loop
        if ancestor = any(path) or cardinality(path) >= 64
           or nodes->ancestor->>'type' is distinct from 'Parent'
           or nodes->ancestor->>'account' is distinct from node->>'account'
          then raise exception 'invalid_hierarchy'; end if;
        path := array_append(path,ancestor);
        ancestor := nodes->ancestor->>'parent';
      end loop;
    end loop;
  end loop;
  return new;
end $$;

notify pgrst,'reload schema';
commit;
