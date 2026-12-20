begin;

-- Keep the original journal allowlist (values) strictly detail-only.
-- The existing RPC freezes prior values and checks every journal line
-- against that list, including drafts, recurring entries and subledgers.
-- AFTER runs once for either outcome of the setup upsert, in the same transaction.
create function agronova_private.finance_check_hierarchy()
returns trigger language plpgsql set search_path = '' as $$
declare
  tree jsonb := new.config->'hierarchy';
  previous jsonb;
  segment int;
  nodes jsonb;
  details jsonb;
  code text;
  node jsonb;
  ancestor text;
  path text[];
begin
  if tg_op = 'UPDATE' then previous := old.config->'hierarchy'; end if;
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
    if exists(select from jsonb_object_keys(details) d(k)
              where nodes->d.k->>'type' is distinct from 'Detail')
      then raise exception 'invalid_hierarchy'; end if;
    -- Existing codes, roles and assigned links survive every full upload.
    -- A top-level code may acquire its first parent.
    if previous is not null and exists (
      select from jsonb_each(previous->(segment::text)) p
      where (nodes->p.key)-'parent' is distinct from p.value-'parent'
         or (p.value->>'parent' <> '' and nodes->p.key is distinct from p.value)
    ) then raise exception 'setup_locked'; end if;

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

revoke all on function agronova_private.finance_check_hierarchy() from public, anon, authenticated;
create trigger finance_setup_hierarchy
  after insert or update of config on agronova_private.finance_setup
  for each row execute function agronova_private.finance_check_hierarchy();

commit;
