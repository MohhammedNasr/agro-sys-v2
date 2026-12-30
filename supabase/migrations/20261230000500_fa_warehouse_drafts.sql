-- A physical register link is neither a purchase nor a capitalization.
-- Keep the existing authorization, version, company and posting checks.
do $warehouse$
declare
  f text:=pg_get_functiondef('agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure);
  anchor text:=$a$else attrs:=attrs||jsonb_build_object('origin',r.body->>'origin'); end if;$a$;
  extra text:=$a$
    if r.body->>'origin'='Warehouse' then
      if (attrs->>'number',attrs->>'units',attrs->>'serial') is distinct from
        (r.body->>'number',r.body->>'units',coalesce(r.body->>'serial',''))
        then raise exception 'fa_warehouse_changed'; end if;
      attrs:=attrs||jsonb_build_object('sourceSubmission',r.body->'sourceSubmission','stagedBy',r.body->'stagedBy');
      if next_state in ('new','hold') then
        if coalesce(x->>'day','')<>'' then perform (x->>'day')::date; end if;
        if coalesce(x->>'depreciationStart','')<>'' then perform (x->>'depreciationStart')::date; end if;
        attrs:=attrs||jsonb_build_object('life',btrim(coalesce(x->>'life','')),
          'residual',btrim(coalesce(x->>'residual','')),
          'depreciationStart',btrim(coalesce(x->>'depreciationStart',r.body->>'depreciationStart','')));
      elsif coalesce(nullif(x->>'depreciationStart',''),nullif(r.body->>'depreciationStart','')) is not null then
        raise exception 'fa_use_migration';
      end if;
    end if;
  $a$;
begin
  perform set_config('lock_timeout','5s',true);
  if strpos(f,'fa_warehouse_changed')>0 then return; end if;
  if array_length(string_to_array(f,anchor),1)<>2 then raise exception 'Unexpected preparation logic'; end if;
  execute replace(f,anchor,anchor||extra);
  f:=pg_get_functiondef('agronova_private.asset_book_guard()'::regprocedure);
  anchor:=$a$if dt is not null and dt::date <$a$;
  if array_length(string_to_array(f,anchor),1)<>2 then raise exception 'Unexpected asset date logic'; end if;
  execute replace(f,anchor,$a$if new.kind='asset' and new.body->>'origin'='Warehouse' and new.state in ('new','hold')
    then return new; end if; $a$||anchor);
end $warehouse$;
