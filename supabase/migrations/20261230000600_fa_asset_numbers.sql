-- Number new FA records inside the existing per-company operations lock.
-- No reservation on preview or cancelled forms. Historical imports retain
-- explicit identifiers. The original warehouse label remains on its source.
do $numbering$
declare
  f text:=pg_get_functiondef('agronova_private.finance_operations_base(uuid,text,jsonb)'::regprocedure);
  anchor text;
  allocate text:=$a$
    if fa_next_number is null then
      select coalesce(max((i.body->>'number')::numeric),0)+1 into fa_next_number
      from agronova_private.finance_items i
      where i.company_id=p_company and i.kind='asset' and i.body->>'number' ~ '^[0-9]{1,60}$';
    end if;
    attrs:=attrs||jsonb_build_object('number',fa_next_number::text);
    fa_next_number:=fa_next_number+1;
  $a$;
begin
  perform set_config('lock_timeout','5s',true);
  if strpos(f,'fa_next_number numeric')>0 then return; end if;
  if strpos(f,'perform pg_advisory_xact_lock(hashtextextended(p_company::text,119))')=0
     or strpos(f,'fa_warehouse_changed')=0 then raise exception 'Unexpected FA version'; end if;
  anchor:=$a$actor uuid:=auth.uid();$a$;
  if cardinality(string_to_array(f,anchor))<>2 then raise exception 'Unexpected declarations'; end if;
  f:=replace(f,anchor,anchor||' fa_next_number numeric; ');
  anchor:=$a$'origin','PO');$a$;
  if cardinality(string_to_array(f,anchor))<>2 then raise exception 'Unexpected PO asset logic'; end if;
  f:=replace(f,anchor,anchor||allocate);
  anchor:=$a$if attrs->'costAccount'=attrs->'clearing'$a$;
  if cardinality(string_to_array(f,anchor))<>2 then raise exception 'Unexpected FA validation'; end if;
  f:=replace(f,anchor,$a$
    if a='op_prepare' and nullif(r.body->>'number','') is not null then
      attrs:=attrs||jsonb_build_object('number',r.body->>'number');
    end if;
    if coalesce(attrs->>'number','')='' then
      $a$||allocate||$a$
    elsif a='op_upload' and (attrs->>'number') ~ '^[0-9]{1,60}$' and fa_next_number is not null then
      fa_next_number:=greatest(fa_next_number,(attrs->>'number')::numeric+1);
    end if;
    if exists(select from agronova_private.finance_items i
        where i.company_id=p_company and i.kind='asset' and (a<>'op_prepare' or i.id<>r.id)
          and nullif(btrim(i.body->>'serial'),'') is not null
          and upper(btrim(i.body->>'serial')) in (upper(attrs->>'serial'),upper(attrs->>'number'))) then
      raise exception 'fa_serial_conflict' using detail=n::text;
    end if;
  $a$||anchor);
  anchor:=$a$'journal_id',journal,'count',n);$a$;
  if cardinality(string_to_array(f,anchor))<>2 then raise exception 'Unexpected FA response'; end if;
  f:=replace(f,anchor,$a$'journal_id',journal,'count',n)||case when a in ('op_add','op_transfer')
    then jsonb_build_object('assetNumber',r.body->>'number') else '{}'::jsonb end;$a$);
  execute f;
end $numbering$;
