begin;

-- AP and GL share finance_journals. A transfer records the exact source
-- version in a GL batch. Final posting updates that journal, never copies it.
create table agronova_private.ap_gl_requests(
  id bigint generated always as identity primary key,
  company_id uuid not null references agronova_private.finance_setup(company_id),
  actor uuid not null,
  created_at timestamptz not null default now(),
  parameters jsonb not null,
  batch text not null,
  report jsonb not null,
  unique(company_id,id)
);
create index ap_gl_requests_recent on agronova_private.ap_gl_requests(company_id,id desc);
create table agronova_private.ap_gl_items(
  company_id uuid not null,
  journal_id bigint not null references agronova_private.finance_journals(id),
  version int not null,
  document_hash bytea not null,
  request_id bigint not null,
  primary key(company_id,journal_id,version),
  foreign key(company_id,request_id) references agronova_private.ap_gl_requests(company_id,id)
);
alter table agronova_private.ap_gl_requests enable row level security;
alter table agronova_private.ap_gl_items enable row level security;
revoke all on agronova_private.ap_gl_requests,agronova_private.ap_gl_items from public,anon,authenticated;

create function public.finance_ap_gl(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor_id uuid:=auth.uid(); membership text; cfg jsonb; result jsonb; rec record;
  params jsonb:=p_data->'parameters'; mode_ text:=params->>'mode';
  category_ text:=params->>'category'; events_ text:=params->>'events';
  unit_ text:=params->>'unit'; end_ text:=params->>'end';
  target_batch text:=btrim(params->>'batch'); origin_batch text:=btrim(params->>'from_batch');
  post_ boolean:=(params->'post'='true'::jsonb); transfer_ boolean:=(params->'transfer'='true'::jsonb);
  items jsonb; snapshot jsonb; n int; blocked int; amount numeric; request_no bigint;
begin
  select role into membership from public.employees
    where company_id=p_company and user_id=actor_id and active;
  if actor_id is null or membership is null or membership not in ('admin','manager')
    then raise exception 'access_denied'; end if;

  if p_action='list' then
    -- Keep the existing register, filters, keyset pagination and AP invoice link.
    -- A changed draft must be transferred anew. Posting an unchanged draft
    -- from the register keeps its original batch.
    select coalesce(jsonb_agg(j.row_data||coalesce(x.tags,'{}'::jsonb) order by j.pos),'[]'::jsonb)
      into result
      from jsonb_array_elements(public.finance_workspace(p_company,'list',p_data)) with ordinality j(row_data,pos)
      left join lateral (
        select jsonb_build_object('gl_batch',r.batch,'gl_request_id',r.id) as tags
        from agronova_private.ap_gl_items i join agronova_private.ap_gl_requests r
          on r.company_id=i.company_id and r.id=i.request_id
        where i.company_id=p_company and i.journal_id=(j.row_data->>'id')::bigint
          and (i.version=(j.row_data->>'version')::int or (
            j.row_data->>'status'='final' and i.version=(j.row_data->>'version')::int-1
            and i.document_hash=sha256(convert_to((j.row_data->'document')::text,'UTF8'))))
        order by i.version desc limit 1
      ) x on true;
    return result;
  elsif p_action='ap_gl_history' then
    select coalesce(jsonb_agg(to_jsonb(t) order by t.id desc),'[]'::jsonb) into result from (
      select id,created_at,batch,parameters->>'mode' as mode,parameters->'transfer' as transfer,report->'count' as count
        from agronova_private.ap_gl_requests where company_id=p_company order by id desc limit 20
    ) t;
    return result;
  elsif p_action='ap_gl_report' then
    select report||jsonb_build_object('request_id',id,'batch',batch,'parameters',parameters,'created_at',created_at)
      into result from agronova_private.ap_gl_requests
      where company_id=p_company and id=(p_data->>'id')::bigint;
    if result is null then raise exception 'access_denied'; end if;
    return result;
  elsif p_action is null or p_action not in ('ap_gl_preview','ap_gl_submit') then
    raise exception 'unknown_action';
  end if;

  -- Serialize submission with all journal, setup and period writes. Preview
  -- is read-only. The user must review the precise set being submitted.
  if p_action='ap_gl_submit' then
    perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  end if;
  select config into cfg from agronova_private.finance_setup where company_id=p_company;
  if cfg is null then raise exception 'missing_setup'; end if;
  if (jsonb_typeof(params)='object' and length(params::text)<=6000
    and params->>'source'='AP' and params->>'ledger'=cfg#>>'{ledger,name}'
    and category_ in ('all','bill','payment','credit','opening')
    and (unit_='' or (cfg->'units') ? unit_)
    and end_ ~ '^(19[0-9]{2}|2[0-9]{3})-(0[1-9]|1[0-2])-[0-3][0-9]$'
    and mode_ in ('draft','final') and events_ in ('all','new','transferred')
    and params->>'report' in ('summary','detail')
    and jsonb_typeof(params->'transfer')='boolean' and jsonb_typeof(params->'post')='boolean'
    and jsonb_typeof(params->'identifiers')='boolean' and jsonb_typeof(params->'notify')='boolean'
    and jsonb_typeof(params->'batch')='string' and length(target_batch)<=100
    and jsonb_typeof(params->'from_batch')='string' and length(origin_batch)<=100
    and jsonb_typeof(params->'notes')='string' and length(params->>'notes')<=400
    and post_=(transfer_ and mode_='final')
    and (origin_batch='' or events_='transferred')
    and (not transfer_ or post_ or events_<>'transferred')
    ) is not true then raise exception 'invalid_ap_request'; end if;
  perform end_::date;
  if mode_='final' and membership<>'admin' then raise exception 'access_denied'; end if;

  with candidates as (
    select j.id,j.version,j.document as doc,r.id as previous_id,r.batch as previous_batch,
      (select sum((l->>'dr')::numeric) from jsonb_array_elements(j.document->'lines') l) as value_,
      case when exists(select from jsonb_array_elements(j.document->'lines') l,
          lateral jsonb_array_elements_text(l->'codes') with ordinality seg(code,pos)
          where (cfg->'disabled') ? ((seg.pos-1)::text||':'||seg.code)) then 'disabled_segment'
        when mode_='final' and not exists(select from agronova_private.finance_periods p
          where p.company_id=p_company and p.module='AP'
            and p.month_start=date_trunc('month',(j.document->>'day')::timestamp)::date) then 'period_closed'
        else '' end as issue
    from agronova_private.finance_journals j
    left join agronova_private.ap_gl_items i on i.company_id=j.company_id and i.journal_id=j.id and i.version=j.version
    left join agronova_private.ap_gl_requests r on r.company_id=i.company_id and r.id=i.request_id
    where j.company_id=p_company and j.status='draft' and j.document->>'source'='AP'
      and j.document->>'day'<=end_ and (category_='all' or j.document->>'kind'=category_)
      and (unit_='' or j.document->>'unit'=unit_)
      and (events_='all' or (events_='new' and r.id is null) or (events_='transferred' and r.id is not null))
      and (origin_batch='' or r.batch=origin_batch)
      and (not transfer_ or post_ or r.id is null)
  )
  select count(*),count(*) filter(where issue<>''),coalesce(sum(value_),0),
    coalesce(jsonb_agg(jsonb_build_object('id',id,'version',version,'day',doc->>'day','kind',doc->>'kind',
      'unit',doc->>'unit','amount',value_::text,'ref',doc->>'ref','issue',issue,'previous_batch',previous_batch)
      ||case when (params->>'identifiers')::boolean then
        jsonb_build_object('invoice',doc->>'ap_number','party',doc->>'party','invoice_id',doc->'ap_invoice_id')
      else '{}'::jsonb end order by id),'[]'::jsonb),
    coalesce(jsonb_agg(jsonb_build_array(id,version,previous_id,issue) order by id),'[]'::jsonb)
    into n,blocked,amount,items,snapshot from candidates;

  result:=jsonb_build_object('count',n,'blocked',blocked,'amount',amount::text,'rows',items);
  if p_action='ap_gl_preview' then
    return result||jsonb_build_object('expected',snapshot);
  end if;
  if snapshot is distinct from p_data->'expected' then raise exception 'ap_preview_changed'; end if;
  if n=0 then raise exception 'ap_no_entries'; end if;
  if blocked>0 and transfer_ then raise exception 'ap_blocked'; end if;

  insert into agronova_private.ap_gl_requests(company_id,actor,parameters,batch,report)
    values(p_company,actor_id,params,target_batch,result) returning id into request_no;
  if transfer_ and target_batch='' then
    target_batch:='AP-'||request_no::text;
    update agronova_private.ap_gl_requests set batch=target_batch where id=request_no;
  end if;
  if transfer_ then
    -- Reuse the single-entry posting path including period, version, role,
    -- linked invoice and enabled-code checks. The whole request is atomic.
    if post_ then
      for rec in select x.id,x.version from jsonb_to_recordset(items) x(id bigint,version int) loop
        perform public.finance_workspace(p_company,'post',jsonb_build_object('id',rec.id,'version',rec.version));
      end loop;
    end if;
    insert into agronova_private.ap_gl_items(company_id,journal_id,version,document_hash,request_id)
    select j.company_id,j.id,j.version,sha256(convert_to(j.document::text,'UTF8')),request_no
      from agronova_private.finance_journals j join jsonb_to_recordset(items) x(id bigint,version int)
        on x.id=j.id and j.version=x.version+case when post_ then 1 else 0 end
      where j.company_id=p_company and j.document->>'source'='AP';
    get diagnostics blocked=row_count;
    if blocked<>n then raise exception 'ap_preview_changed'; end if;
  end if;
  return result||jsonb_build_object('request_id',request_no,'batch',target_batch,'parameters',params);
exception when invalid_datetime_format or datetime_field_overflow then raise exception 'invalid_ap_request';
end $$;

revoke all on function public.finance_ap_gl(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_ap_gl(uuid,text,jsonb) to authenticated;

notify pgrst,'reload schema';
commit;
