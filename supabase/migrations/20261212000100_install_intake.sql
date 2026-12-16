begin;

-- One submission owns the point, stage observations, follow-ups and certificate.
create or replace function public.install_intake(p_contract uuid, p_request uuid, p_fields jsonb, p_certificate jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor public.employees := agronova_private.install_access(p_contract, true);
  identities constant text[] := array['code','zone','sector','pad','contractor','serial'];
  flags constant text[] := array['transported','foe_inspected','check_dry','check_wet','zim_dry','zim_wet','foe_dry','foe_wet'];
  dates constant text[] := array['zim_dry_on','zim_wet_on','foe_dry_on','foe_wet_on'];
  extras constant text[] := flags || dates || array['zim_inspector','zim_notes','coico_batch'];
  today constant date := (now() at time zone 'Africa/Cairo')::date;
  item record;
  point jsonb;
  answer jsonb;
  patch jsonb;
  observations jsonb := '{}'::jsonb;
  test_kind text;
  first_test date;
  issue_title text;
  covered uuid[];
  certificate_summary jsonb;
  pid uuid;
begin
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' or octet_length(p_fields::text) > 65536 then
    raise exception 'Invalid intake fields.' using errcode = '22023';
  end if;
  if p_certificate is not null then
    if jsonb_typeof(p_certificate) <> 'object' or jsonb_typeof(p_certificate->'pivots') is distinct from 'array'
      or jsonb_typeof(p_certificate->'base64') is distinct from 'string' or length(p_certificate->>'base64') > 6990508
      or jsonb_array_length(p_certificate->'pivots') > 1999 then
      raise exception 'Invalid COICO certificate.' using errcode = '22023';
    end if;
    certificate_summary := (p_certificate - 'base64') || jsonb_build_object('checksum', md5(p_certificate->>'base64'));
  end if;
  answer := agronova_private.install_request(actor,p_contract,p_request,'intake',
    jsonb_build_object('fields',p_fields,'certificate',certificate_summary));
  if answer is not null then return answer; end if;
  for item in select * from jsonb_each(p_fields) where key = any(extras) loop
    if item.key = any(flags) and jsonb_typeof(item.value) <> 'boolean'
      or item.key = any(dates) and (jsonb_typeof(item.value) <> 'string' or (item.value #>> '{}') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$')
      or item.key in ('zim_inspector','zim_notes','coico_batch') and (jsonb_typeof(item.value) <> 'string' or length(item.value #>> '{}') > 4000) then
      raise exception 'Invalid inspection value.' using errcode = '22023';
    end if;
    if item.key = any(dates) then
      if (item.value #>> '{}')::date > today or p_fields->replace(item.key,'_on','') = 'false'::jsonb then
        raise exception 'Invalid completed test date.' using errcode = '22023';
      end if;
    end if;
    observations := observations || jsonb_build_object(item.key,item.value);
  end loop;
  if (p_fields->'transported' = 'true'::jsonb and p_fields->>'transport_on' is null)
    or (p_fields->'transported' = 'false'::jsonb and p_fields->>'transport_on' is not null) then
    raise exception 'Confirm transport and its date together.' using errcode = '22023';
  end if;
  if (nullif(p_fields->>'coico_status','') is not null or nullif(p_fields->>'coico_batch','') is not null or p_certificate is not null) and p_fields->>'foe_on' is null then
    raise exception 'COICO requires the signed FOE report date.' using errcode = '22023';
  end if;
  if p_fields->>'coico_status' = 'Sent' and p_fields->>'coico_sent_on' is null then
    raise exception 'COICO sent date required.' using errcode = '22023';
  end if;
  point := public.install_create(p_contract,gen_random_uuid(),p_fields->>'code',p_fields->>'zone',p_fields->>'sector',
    p_fields->>'pad',p_fields->>'contractor',p_fields->>'serial');
  pid := (point->>'id')::uuid;
  patch := p_fields - identities - extras - 'issues';
  foreach test_kind in array array['dry','wet'] loop
    first_test := least((p_fields->>('zim_'||test_kind||'_on'))::date,(p_fields->>('foe_'||test_kind||'_on'))::date);
    if first_test is not null then
      patch := patch || jsonb_build_object(test_kind||'_on',first_test);
    end if;
    if first_test is not null or p_fields->('check_'||test_kind) = 'true'::jsonb
      or p_fields->('zim_'||test_kind) = 'true'::jsonb or p_fields->('foe_'||test_kind) = 'true'::jsonb then
      observations := observations || jsonb_build_object(test_kind||'_recorded',true);
    end if;
  end loop;
  if patch <> '{}'::jsonb then
    perform public.install_save(p_contract,pid,(point->>'version')::integer,gen_random_uuid(),patch);
  end if;
  if observations <> '{}'::jsonb then
    update agronova_private.install_pivots set data=data || observations,version=version+1,updated_at=now()
    where company_id=actor.company_id and contract_id=p_contract and id=pid;
    perform agronova_private.install_event(actor,p_contract,pid,'updated',jsonb_build_object('after',observations));
  end if;
  if p_fields ? 'issues' then
    if jsonb_typeof(p_fields->'issues') <> 'string' then raise exception 'Invalid issue notes.' using errcode='22023'; end if;
    for issue_title in select distinct btrim(line) from regexp_split_to_table(p_fields->>'issues',E'\n') line where btrim(line) <> '' loop
      perform public.install_issue(p_contract,pid,gen_random_uuid(),null,issue_title,null,false,false);
    end loop;
  end if;
  if p_certificate is not null then
    select array_prepend(pid,array(select jsonb_array_elements_text(p_certificate->'pivots')::uuid)) into covered;
    perform public.install_attach(p_contract,gen_random_uuid(),'coico',covered,p_certificate->>'filename',
      p_certificate->>'mime',p_certificate->>'base64');
  end if;
  return agronova_private.install_result(actor,p_contract,p_request,jsonb_build_object('id',pid,'code',point->>'code'));
end $$;

revoke all on function public.install_intake(uuid,uuid,jsonb,jsonb) from public, anon, authenticated, service_role;
grant execute on function public.install_intake(uuid,uuid,jsonb,jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;
