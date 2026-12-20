begin;
set local lock_timeout = '4s';

-- Existing admin draft, review and activation checks still apply. For segments
-- 1 through 6, the first detail field mirrors the description in the tree.
-- Segment 0 uses its own display description and a separate legal entity.
create or replace function agronova_private.finance_validate(s jsonb, previous jsonb)
returns void language plpgsql set search_path='' as $$
declare
  seg integer; dict jsonb; v jsonb; k text; digits int; seen text[]:='{}';
begin
  if not coalesce(jsonb_typeof(s)='object' and length(s::text)<=4000000
    and jsonb_typeof(s->'ledger')='object'
    and jsonb_typeof(s#>'{ledger,name}')='string'
    and length(btrim(s#>>'{ledger,name}')) between 1 and 140
    and (s#>>'{ledger,currency}') ~ '^[A-Z]{3}$'
    and jsonb_typeof(s#>'{ledger,scale}')='number'
    and (s#>>'{ledger,scale}') ~ '^[0-3]$'
    and jsonb_typeof(s#>'{ledger,start}')='number'
    and (s#>>'{ledger,start}') ~ '^([1-9]|1[0-2])$'
    and jsonb_typeof(s->'units')='object'
    and jsonb_typeof(s->'values')='object'
    and jsonb_array_length(s->'widths')=7,false)
    then raise exception 'invalid_ledger'; end if;
  if previous is not null and (s->'ledger'<>previous->'ledger'
      or s->'widths'<>previous->'widths') then raise exception 'setup_locked'; end if;
  for seg in 0..7 loop
    if seg=7 then
      dict:=s->'units';
    else
      dict:=s->'values'->(seg::text);
      if (jsonb_typeof(s->'widths'->seg)='number'
          and (s->'widths'->>seg) ~ '^([1-9]|1[0-8])$') is not true
        then raise exception 'invalid_width'; end if;
      digits:=(s->'widths'->>seg)::int;
    end if;
    if (jsonb_typeof(dict)='object' and dict<>'{}'::jsonb) is not true
        then raise exception 'missing_values'; end if;
    if previous is not null and exists(
      select from jsonb_each(case when seg=7 then previous->'units'
          else previous->'values'->(seg::text) end) old
      where dict->old.key is distinct from old.value
        and not coalesce(
          seg between 1 and 6
          and jsonb_typeof(dict->old.key)='array'
          and (dict->old.key)->1 = old.value->1
          and s#>array['hierarchy',seg::text,old.key,'name'] = (dict->old.key)->0,
          false)
        and (dict ? old.key or (seg=7 and (s#>'{values,0}') ? (old.value->>1))))
      then raise exception 'setup_locked'; end if;
    if seg=2 and (select count(*) from jsonb_object_keys(dict))<2
      then raise exception 'missing_accounts'; end if;
    for k,v in select * from jsonb_each(dict) loop
      if (jsonb_typeof(v)='array' and length(btrim(v->>0)) between 1 and 250
        and jsonb_array_length(v)=case when seg=0 then 8 else 2 end) is not true
        or exists(select from jsonb_array_elements(v) t(item)
            where jsonb_typeof(item)<>'string' or length(item#>>'{}')>250)
        then raise exception 'invalid_value'; end if;
      if seg<7 and (length(k)<>digits or k !~ '^[0-9]+$') then raise exception 'invalid_code'; end if;
      if seg=0 then
        if btrim(v->>1)='' or btrim(v->>2)='' or btrim(v->>3)=''
          or lower(v->>1)=any(seen)
          or not exists(select from jsonb_each(s->'units') u where u.value->>1=k)
          then raise exception 'invalid_entity'; end if;
        seen:=array_append(seen,lower(v->>1));
      elsif seg=7 then
        if k !~ '^[A-Za-z0-9_-]{1,30}$' or not ((s#>'{values,0}') ? (v->>1))
          then raise exception 'invalid_unit'; end if;
      elsif seg=2 then
        if v->>1 not in ('Asset','Liability','Equity','Revenue','Expense')
          then raise exception 'invalid_account_type'; end if;
      elsif v->>1<>'' then raise exception 'invalid_type'; end if;
    end loop;
  end loop;
end $$;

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
    -- itself is being removed. Only the description of a retained node can change.
    if exists (
      select from jsonb_each(previous->(segment::text)) p
      where nodes ? p.key and (
        (nodes->p.key)-'parent'-'name' is distinct from p.value-'parent'-'name'
        or (p.value->>'parent'<>'' and nodes ? (p.value->>'parent') and nodes->p.key->'parent' is distinct from p.value->'parent'))
    ) then raise exception 'setup_locked'; end if;

    if exists(select from jsonb_object_keys(details) d(k)
              where nodes->d.k->>'type' is distinct from 'Detail')
      then raise exception 'invalid_hierarchy'; end if;
    for code, node in select * from jsonb_each(nodes) loop
      if (code ~ '^[0-9]+$' and length(code) = (new.config->'widths'->>segment)::int
          and jsonb_typeof(node) = 'object'
          and jsonb_typeof(node->'name') = 'string'
          and length(btrim(node->>'name')) between 1 and 250
          and node->>'name' ~ '[^[:space:]]'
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

commit;
