begin;

create function agronova_private.install_report_rows(
  p_company uuid,
  p_contract uuid,
  p_report text,
  p_groups jsonb,
  p_from date,
  p_to date
) returns table (
  id uuid, code text, zone text, contractor text,
  installed_on date, dry_on date, wet_on date, foe_on date, coico_signed_on date,
  assigned boolean, received boolean, installed boolean, remaining boolean,
  dry boolean, wet boolean, handover boolean, coico_signed boolean,
  electricity_pending boolean, held boolean, undated_installation boolean
)
language sql stable
set search_path = ''
as $$
  select
    p.id, p.code, coalesce(nullif(btrim(p.zone), ''), 'زون غير محدد'),
    case
      when p_report <> 'handover' then raw.contractor
      when p_groups ->> raw.contractor = 'ug' then 'UG'
      when p_groups ->> raw.contractor = 'tanta' then 'طنطا'
      when p_groups ->> raw.contractor = 'eldeeb' then 'الديب'
      when p_groups ->> raw.contractor = 'international' then 'الدولية'
      when raw.contractor in ('UG', 'طنطا', 'الديب', 'الدولية')
        then raw.contractor || ' (اسم السجل)'
      else raw.contractor
    end,
    p.installed_on, p.dry_on, p.wet_on, p.foe_on, p.coico_signed_on,
    coalesce(lower(btrim(p.contractor)), '') not in ('', 'not assigned', 'غير مسند'),
    true,
    p.installed is true and period.installed,
    p.installed is not true,
    (p.dry_on is not null or coalesce(p.data -> 'dry_recorded' = 'true'::jsonb, false))
      and period.dry,
    (p.wet_on is not null or coalesce(p.data -> 'wet_recorded' = 'true'::jsonb, false))
      and period.wet,
    p.foe_on is not null and period.handover,
    p.coico_signed is true and period.coico_signed,
    p.installed is true and p.electrical is not true,
    p.held is true,
    p.installed is true and p.installed_on is null
  from agronova_private.install_pivots p
  cross join lateral (
    select case when coalesce(lower(name.value), '') in ('', 'not assigned', 'غير مسند')
      then 'غير مسند' else name.value end as contractor
    from (select btrim(coalesce(case when p.installed then p.installed_contractor end, p.contractor)) as value) name
  ) raw
  cross join lateral (
    select
      (p_from is null or p.installed_on >= p_from) and
        (p_to is null or p.installed_on <= p_to) as installed,
      (p_from is null or p.dry_on >= p_from) and
        (p_to is null or p.dry_on <= p_to) as dry,
      (p_from is null or p.wet_on >= p_from) and
        (p_to is null or p.wet_on <= p_to) as wet,
      (p_from is null or p.foe_on >= p_from) and
        (p_to is null or p.foe_on <= p_to) as handover,
      (p_from is null or p.coico_signed_on >= p_from) and
        (p_to is null or p.coico_signed_on <= p_to) as coico_signed
  ) period
  where p.company_id = p_company and p.contract_id = p_contract
$$;

create function public.installation_report(
  p_contract_id uuid,
  p_report text,
  p_zone text default null,
  p_contractor text default null,
  p_from date default null,
  p_to date default null
) returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_employee public.employees;
  v_settings agronova_private.install_settings;
  v_result jsonb;
begin
  if p_report is null or p_report not in ('summary', 'matrix', 'handover') or
      p_from > p_to then
    raise exception 'Invalid installation report parameters' using errcode = '22023';
  end if;

  v_employee := agronova_private.install_access(p_contract_id, false);
  select * into v_settings
    from agronova_private.install_settings
    where company_id = v_employee.company_id and contract_id = p_contract_id;

  with points as materialized (
    select * from agronova_private.install_report_rows(
      v_employee.company_id, p_contract_id, p_report,
      coalesce(v_settings.contractor_groups, '{}'::jsonb), p_from, p_to
    )
  ), counts as materialized (
    select
      zone, contractor,
      grouping(zone) as all_zones, grouping(contractor) as all_contractors,
      count(*) filter (where assigned) as assigned,
      count(*) filter (where received) as received,
      count(*) filter (where installed) as installed,
      count(*) filter (where remaining) as remaining,
      count(*) filter (where dry) as dry,
      count(*) filter (where wet) as wet,
      count(*) filter (where handover) as handover,
      count(*) filter (where coico_signed) as coico_signed,
      count(*) filter (where electricity_pending) as electricity_pending,
      count(*) filter (where held) as held,
      count(*) filter (where undated_installation) as undated_installation
    from points
    where (p_zone is null or zone = p_zone) and
          (p_contractor is null or contractor = p_contractor)
    group by grouping sets ((zone, contractor), (zone), (contractor), ())
  )
  select jsonb_build_object(
    'report_date', (statement_timestamp() at time zone 'Africa/Cairo')::date,
    'source_as_of', v_settings.as_of,
    'zones', coalesce((select jsonb_agg(zone order by zone)
      from (select distinct zone from points) available), '[]'::jsonb),
    'contractors', coalesce((select jsonb_agg(contractor order by contractor)
      from (select distinct contractor from points
        union
        select candidate from unnest(array['UG','طنطا','الديب','الدولية']) candidate
        where p_report = 'handover') available), '[]'::jsonb),
    'can_map', p_report = 'handover' and
      agronova_private.install_can_edit(p_contract_id, v_employee),
    'group_mappings', case when p_report = 'handover' then v_settings.contractor_groups end,
    'unmapped_names', case when p_report = 'handover' then
      (select coalesce(jsonb_agg(name order by name), '[]'::jsonb)
        from (
          select distinct btrim(input.name) as name
          from agronova_private.install_pivots p
          cross join lateral (values (p.contractor), (p.installed_contractor)) input(name)
          where p.company_id = v_employee.company_id and p.contract_id = p_contract_id
            and lower(btrim(input.name)) not in ('', 'not assigned', 'غير مسند')
        ) names)
      end,
    'progress', jsonb_build_object(
      'target', v_settings.target,
      'registered', (select count(*) from points),
      'installed', (select count(*) from points where not remaining)
    ),
    'totals', (select to_jsonb(counts) - array['zone','contractor','all_zones','all_contractors']
      from counts where all_zones = 1 and all_contractors = 1),
    'zone_totals', coalesce((select jsonb_agg(
      jsonb_build_object('zone', zone, 'installed', installed, 'handover', handover) order by zone)
      from counts where all_zones = 0 and all_contractors = 1), '[]'::jsonb),
    'contractor_totals', coalesce((select jsonb_agg(
      to_jsonb(m) order by
        case when p_report = 'handover' then
          array_position(array['UG','طنطا','الديب','الدولية'], m.contractor)
        end, m.contractor)
      from (
        select contractor, installed, handover from counts
          where all_zones = 1 and all_contractors = 0
        union all
        select candidate, 0::bigint, 0::bigint
        from unnest(array['UG','طنطا','الديب','الدولية']) candidate
        where p_report = 'handover' and
          (p_contractor is null or p_contractor = candidate) and
          not exists (select 1 from counts where all_zones = 1 and all_contractors = 0
            and contractor = candidate)
      ) m), '[]'::jsonb),
    'cells', coalesce((select jsonb_agg(jsonb_build_object(
      'zone', zone, 'contractor', contractor, 'installed', installed, 'handover', handover))
      from counts where all_zones = 0 and all_contractors = 0), '[]'::jsonb)
  ) into v_result;
  return v_result;
end
$$;

create function public.installation_report_points(
  p_contract_id uuid,
  p_report text,
  p_metric text,
  p_zone text default null,
  p_contractor text default null,
  p_from date default null,
  p_to date default null,
  p_offset integer default 0,
  p_limit integer default 25
) returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_employee public.employees;
  v_groups jsonb;
  v_result jsonb;
begin
  if p_report is null or p_report not in ('summary', 'matrix', 'handover') or
      p_metric is null or p_metric not in (
        'assigned', 'received', 'installed', 'remaining', 'dry', 'wet',
        'handover', 'coico_signed', 'electricity_pending', 'held', 'undated_installation',
        'registered'
      ) or p_from > p_to or p_offset is null or p_offset < 0 or
      p_limit is null or p_limit not between 1 and 100 then
    raise exception 'Invalid installation report drill-down parameters' using errcode = '22023';
  end if;

  v_employee := agronova_private.install_access(p_contract_id, false);
  select contractor_groups into v_groups
    from agronova_private.install_settings
    where company_id = v_employee.company_id and contract_id = p_contract_id;

  with matches as materialized (
    select id, code, zone, contractor,
      case p_metric
        when 'installed' then installed_on
        when 'dry' then dry_on
        when 'wet' then wet_on
        when 'handover' then foe_on
        when 'coico_signed' then coico_signed_on
      end as event_on
    from agronova_private.install_report_rows(
      v_employee.company_id, p_contract_id, p_report,
      coalesce(v_groups, '{}'::jsonb), p_from, p_to
    )
    where (p_zone is null or zone = p_zone) and
          (p_contractor is null or contractor = p_contractor) and
          case p_metric
            when 'assigned' then assigned
            when 'received' then received
            when 'installed' then installed
            when 'remaining' then remaining
            when 'dry' then dry
            when 'wet' then wet
            when 'handover' then handover
            when 'coico_signed' then coico_signed
            when 'electricity_pending' then electricity_pending
            when 'held' then held
            when 'undated_installation' then undated_installation
            when 'registered' then true
          end
  )
  select jsonb_build_object(
    'total', (select count(*) from matches),
    'points', coalesce((select jsonb_agg(to_jsonb(page) order by page.code, page.id)
      from (
        select * from matches order by code, id offset p_offset limit p_limit
      ) page), '[]'::jsonb)
  ) into v_result;
  return v_result;
end
$$;

revoke all on function
  agronova_private.install_report_rows(uuid, uuid, text, jsonb, date, date)
  from public, anon, authenticated, service_role;
revoke all on function
  public.installation_report(uuid, text, text, text, date, date),
  public.installation_report_points(uuid, text, text, text, text, date, date, integer, integer)
  from public, anon, authenticated, service_role;
grant execute on function
  public.installation_report(uuid, text, text, text, date, date),
  public.installation_report_points(uuid, text, text, text, text, date, date, integer, integer)
  to authenticated;

commit;
