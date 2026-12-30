-- Only new book saves and editable additions use the new defaults.
-- Leave existing books, posted asset lives, journals and permissions unchanged.
-- Retain the installed operations and inventory logic around these expressions.
do $life$
declare
  books regprocedure := coalesce(
    to_regprocedure('agronova_private.finance_operations_pre_conversion(uuid,text,jsonb)'),
    'public.finance_operations(uuid,text,jsonb)'::regprocedure);
  ops regprocedure := 'agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure;
  stock regprocedure := 'agronova_private.inv_apply(agronova_private.inv_docs,public.employees,boolean)'::regprocedure;
  patch record;
  f text;
  last_fn regprocedure;
begin
  perform set_config('lock_timeout','5s',true);
  -- A live book can receive this change ahead of the historical import
  -- migration. Recognize the completed change after that function is renamed.
  if position('if cat.id is null and next_state=''ready''' in pg_get_functiondef(ops)) > 0
     and position('raise exception ''fa_life''' in pg_get_functiondef(ops)) > 0
     and position($a$coalesce(nullif(attrs->>'life',''),cat.body->>'life','')$a$ in pg_get_functiondef(ops)) > 0
     and position($a$book.body->>'life'$a$ in pg_get_functiondef(ops)) = 0
     and position($a$book.body->>'life'$a$ in pg_get_functiondef(stock)) = 0
     and position('life_' in pg_get_functiondef(books)) = 0
     and position($a$if activate and descr=''$a$ in pg_get_functiondef(books)) > 0
  then
    return;
  end if;
  for patch in
    select * from (values
      (books, $a$life_ text:=coalesce(b->>'life','');$a$, ''),
      (books, $a$if (life_<>'' and life_ !~ '^[1-9][0-9]{0,2}$') or (activate and (life_='' or descr=''))$a$,
              $a$if activate and descr=''$a$),
      (books, $a$'description',descr,'life',life_,'minCost'$a$, $a$'description',descr,'minCost'$a$),
      (ops, $a$'life',book.body->>'life','residual','0'$a$, $a$'residual','0'$a$),
      (ops, $a$next_state:=coalesce(x->>'queue','ready');$a$,
            $a$next_state:=coalesce(x->>'queue','ready');
            if cat.id is null and next_state='ready' then raise exception 'fa_category' using detail=n::text; end if;
            if nullif(btrim(x->>'life'),'') is not null and btrim(x->>'life') !~ '^[1-9][0-9]{0,2}$'
              then raise exception 'fa_life' using detail=n::text; end if;$a$),
      (ops, $a$coalesce(nullif(attrs->>'life',''),coalesce(cat.body,book.body)->>'life')$a$,
            $a$coalesce(nullif(attrs->>'life',''),cat.body->>'life','')$a$),
      (stock, $a$'life',book.body->>'life','residual','0'$a$, $a$'residual','0'$a$)
    ) as p(fn,needle,substitute) order by fn::oid
  loop
    if last_fn is distinct from patch.fn then
      if last_fn is not null then execute f; end if;
      last_fn:=patch.fn;
      f:=pg_get_functiondef(last_fn);
    end if;
    if cardinality(string_to_array(f,patch.needle))<>2 then
      raise exception 'Unexpected asset logic in % at %',last_fn,left(patch.needle,40);
    end if;
    f:=replace(f,patch.needle,patch.substitute);
  end loop;
  execute f;
end $life$;
