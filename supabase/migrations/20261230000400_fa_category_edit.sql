-- Reuse op_category's administrator check, company lock, account and life
-- validations. Assets hold their own accounting and depreciation snapshots.
do $edit$
declare
  ops regprocedure := 'agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure;
  f text := pg_get_functiondef(ops);
  anchor text := $a$'expense',b->'expense','book',book.code);$a$;
  change text := $a$
    if a='op_category' and (p_data ? 'id' or p_data ? 'version') then
      if (jsonb_typeof(b->'description')='string' and length(btrim(b->>'description')) between 1 and 160)
        is not true then raise exception 'fa_category_description'; end if;
      update agronova_private.finance_items
        set body=body||attrs,version=version+1,updated_at=now(),updated_by=actor
        where company_id=p_company and kind='category' and state='active'
          and id=(p_data->>'id')::bigint and version=(p_data->>'version')::int
          and code=code_ and parent_id=book.id and book.state='active'
          and body->>'book'=book.code and body->>'unit'=u
        returning * into r;
      if not found then raise exception 'stale'; end if;
      return jsonb_build_object('id',r.id,'version',r.version);
    end if;
  $a$;
begin
  perform set_config('lock_timeout','5s',true);
  if strpos(regexp_replace(f,'[[:space:]]+',' ','g'),btrim(regexp_replace(change,'[[:space:]]+',' ','g')))>0 then return; end if;
  if cardinality(string_to_array(f,anchor))<>2 or strpos(f,'fa_category_description')>0 then
    raise exception 'Unexpected asset category logic in %',ops;
  end if;
  execute replace(f,anchor,anchor||change);
end $edit$;
