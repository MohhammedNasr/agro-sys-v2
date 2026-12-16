begin;

create function public.install_operator(p_contract uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_actor public.employees := agronova_private.install_access(p_contract);
  v_operator jsonb;
begin
  select jsonb_build_object('id', e.id, 'name', e.name) into v_operator
  from agronova_private.install_settings s
  join public.employees e on (e.company_id, e.id) = (s.company_id, s.operator_id)
  where s.company_id = v_actor.company_id and s.contract_id = p_contract and e.active and e.role <> 'viewer';
  return v_operator;
end
$$;
revoke all on function public.install_operator(uuid) from public, anon, authenticated, service_role;
grant execute on function public.install_operator(uuid) to authenticated;

-- The database owner opts in each contract and supplies the name of a Vault secret.
create table agronova_private.install_digest_config (
  contract_id uuid primary key references agronova_private.install_settings (contract_id),
  sender text not null check (btrim(sender) <> '' and sender !~ '[[:cntrl:]]'),
  vault_secret_name text not null check (btrim(vault_secret_name) <> ''),
  enabled boolean not null default false,
  starts_at time not null default '08:00' check (starts_at >= '05:00' and starts_at < '12:00'),
  workdays smallint[] not null default array[1,2,3,4,5,6,7]::smallint[]
    check (cardinality(workdays) > 0 and workdays <@ array[1,2,3,4,5,6,7]::smallint[])
);

create table agronova_private.install_digest_deliveries (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  contract_id uuid not null,
  operator_id uuid not null,
  local_day date not null,
  recipient text not null,
  payload jsonb,
  status text not null default 'pending'
    check (status in ('pending', 'sending', 'accepted', 'failed', 'cancelled')),
  attempts integer not null default 0 check (attempts between 0 and 5),
  retry_at timestamptz not null,
  requested_at timestamptz,
  request_id bigint,
  provider_id text,
  last_http_status integer,
  finished_at timestamptz,
  unique (company_id, contract_id, operator_id, local_day),
  foreign key (company_id, contract_id) references public.contracts (company_id, id),
  foreign key (company_id, operator_id) references public.employees (company_id, id)
);
create index install_digest_pending_idx on agronova_private.install_digest_deliveries (retry_at, id)
where status in ('pending', 'sending');
create index install_digest_deliveries_operator_idx on agronova_private.install_digest_deliveries (company_id, operator_id);

alter table agronova_private.install_digest_config enable row level security;
alter table agronova_private.install_digest_deliveries enable row level security;
revoke all on agronova_private.install_digest_config, agronova_private.install_digest_deliveries
from public, anon, authenticated, service_role;

create function agronova_private.install_digest_recipients()
returns table (company_id uuid, contract_id uuid, operator_id uuid, email text, contract_title text)
language sql stable set search_path = '' as $$
  select s.company_id, s.contract_id, e.id, lower(btrim(e.email)), c.title
  from agronova_private.install_digest_config cfg
  join agronova_private.install_settings s on s.contract_id = cfg.contract_id
  join public.contracts c on (c.company_id, c.id) = (s.company_id, s.contract_id)
  join public.employees e on (e.company_id, e.id) = (s.company_id, s.operator_id)
  join auth.users u on u.id = e.user_id
  where cfg.enabled and c.status = 'active' and c.kind = 'installation' and e.active and e.role <> 'viewer'
    and u.email_confirmed_at is not null and lower(btrim(u.email)) = lower(btrim(e.email))
    and btrim(e.email) ~ '^[^@[:space:]<>;,]+@[^@[:space:]<>;,]+$'
$$;

create function agronova_private.install_digest_payload(
  p_company uuid, p_contract uuid, p_title text, p_day date, p_email text, p_sender text
) returns jsonb language sql stable set search_path = '' as $$
  with due as materialized (
    select i.id, p.code, i.title, i.due_on, i.blocking, i.due_on < p_day as overdue
    from agronova_private.install_issues i
    join agronova_private.install_pivots p on (p.company_id, p.contract_id, p.id) =
      (i.company_id, i.contract_id, i.pivot_id)
    where i.company_id = p_company and i.contract_id = p_contract
      and i.resolved_at is null and i.due_on <= p_day
  ), lines as (
    select * from due order by overdue desc, blocking desc, due_on, id limit 20
  ), summary as (
    select count(*) as total, count(*) filter (where overdue) as overdue from due
  )
  select case when summary.total = 0 then null else jsonb_build_object(
    'from', p_sender,
    'to', jsonb_build_array(p_email),
    'subject', 'متابعات تركيبات AgroNova — ' || p_day::text,
    'text', concat_ws(chr(10) || chr(10),
      p_title,
      format('المستحق اليوم %s، والمتأخر %s.', summary.total - summary.overdue, summary.overdue),
      (select string_agg(format('%s · %s · %s%s', code, due_on, left(title, 300),
        case when blocking then ' · يعطّل العمل' end), chr(10) order by overdue desc, blocking desc, due_on, id)
        from lines),
      case when summary.total > 20 then format('وتوجد %s متابعات أخرى.', summary.total - 20) end,
      'افتح «متابعاتي» في عقد التركيبات لمراجعة آخر حالة.'
    )
  ) end
  from summary
$$;

create function agronova_private.install_digest_run(p_now timestamptz default now())
returns void language plpgsql set search_path = '' as $$
declare
  v_local timestamp := p_now at time zone 'Africa/Cairo';
  v_contract record;
  v_recipient record;
  v_config agronova_private.install_digest_config;
  v_delivery agronova_private.install_digest_deliveries;
  v_payload jsonb;
  v_secret text;
  v_status integer;
  v_body text;
  v_provider_id text;
  v_request bigint;
  v_retry boolean;
begin
  -- Cron may overlap with an owner-run invocation. Only one dispatch may enqueue at a time.
  if not pg_try_advisory_xact_lock(1529325123, 20261206) then
    return;
  end if;
  if to_regclass('vault.decrypted_secrets') is null or to_regclass('net._http_response') is null
    or to_regclass('net.http_request_queue') is null
    or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
    return;
  end if;
  -- pg_net briefly stores the authorization header with the queued request.
  if exists (select 1 from agronova_private.install_digest_config where enabled) and exists (
    select 1 from unnest(array['anon', 'authenticated']) role_name
    where has_any_column_privilege(role_name, 'net.http_request_queue', 'SELECT')
       or has_any_column_privilege(role_name, 'vault.decrypted_secrets', 'SELECT')
  ) then
    raise exception 'Restrict HTTP queue and Vault reads before enabling installation email.' using errcode = '42501';
  end if;

  for v_delivery in
    select * from agronova_private.install_digest_deliveries where status = 'sending' order by requested_at, id
  loop
    execute 'select status_code, content from net._http_response where id = $1 order by created desc limit 1'
      into v_status, v_body using v_delivery.request_id;
    if v_status is null and v_delivery.requested_at + interval '2 minutes' > p_now then
      continue;
    end if;
    v_provider_id := null;
    if v_status between 200 and 299 and v_body is not null then
      begin
        v_provider_id := v_body::jsonb ->> 'id';
      exception when invalid_text_representation then null;
      end;
    end if;
    v_retry := v_delivery.attempts < 5 and v_delivery.local_day = v_local::date and v_local::time < '12:00'
      and (v_status is null or v_status between 200 and 299 or v_status in (408, 429) or v_status >= 500
        or (v_status = 409 and strpos(coalesce(v_body, ''), 'concurrent_idempotent_requests') > 0));
    update agronova_private.install_digest_deliveries
    set status = case when v_provider_id is not null then 'accepted' when v_retry then 'pending' else 'failed' end,
      provider_id = v_provider_id, last_http_status = v_status,
      retry_at = p_now + interval '5 minutes' * (2 ^ greatest(v_delivery.attempts - 1, 0)),
      payload = case when v_provider_id is not null or not v_retry then null else payload end,
      finished_at = case when v_provider_id is not null or not v_retry then p_now end
    where id = v_delivery.id;
  end loop;

  update agronova_private.install_digest_deliveries
  set status = 'failed', payload = null, finished_at = p_now
  where status = 'pending' and (local_day < v_local::date or (local_day = v_local::date and v_local::time >= '12:00'));

  if v_local::time < '05:00' or v_local::time >= '12:00' then
    return;
  end if;
  for v_contract in
    select c.company_id, c.id from agronova_private.install_digest_config cfg
    join public.contracts c on c.id = cfg.contract_id
    where cfg.enabled and c.status = 'active' and cfg.starts_at <= v_local::time
      and extract(isodow from v_local)::smallint = any(cfg.workdays)
    order by c.company_id, c.id
  loop
    -- Match the company-before-settings lock order used by operator assignment and edits.
    perform 1 from public.companies where id = v_contract.company_id for share;
    perform 1 from public.contracts where id = v_contract.id for share;
    perform 1 from agronova_private.install_settings where contract_id = v_contract.id for share;
    select * into v_recipient from agronova_private.install_digest_recipients() r where r.contract_id = v_contract.id;
    if not found then
      continue;
    end if;
    select * into v_config from agronova_private.install_digest_config c where c.contract_id = v_contract.id for share;
    if not found or not v_config.enabled then
      continue;
    end if;
    execute 'select decrypted_secret from vault.decrypted_secrets where name = $1'
      into v_secret using v_config.vault_secret_name;
    if coalesce(v_secret, '') !~ '^re_[A-Za-z0-9_]+$' then
      continue;
    end if;

    select * into v_delivery from agronova_private.install_digest_deliveries d
    where d.company_id = v_recipient.company_id and d.contract_id = v_recipient.contract_id
      and d.operator_id = v_recipient.operator_id and d.local_day = v_local::date;
    if not found then
      v_payload := agronova_private.install_digest_payload(v_recipient.company_id, v_recipient.contract_id,
        v_recipient.contract_title, v_local::date, v_recipient.email, v_config.sender);
      if v_payload is null then
        continue;
      end if;
      insert into agronova_private.install_digest_deliveries
        (company_id, contract_id, operator_id, local_day, recipient, payload, retry_at)
      values (v_recipient.company_id, v_recipient.contract_id, v_recipient.operator_id, v_local::date,
        v_recipient.email, v_payload, p_now)
      returning * into v_delivery;
    elsif v_delivery.status <> 'pending' or v_delivery.retry_at > p_now then
      continue;
    elsif v_delivery.recipient is distinct from v_recipient.email
        or agronova_private.install_digest_payload(v_recipient.company_id, v_recipient.contract_id,
          v_recipient.contract_title, v_local::date, v_recipient.email, v_config.sender) is null then
      update agronova_private.install_digest_deliveries
      set status = 'cancelled', payload = null, finished_at = p_now where id = v_delivery.id;
      continue;
    end if;

    -- Resend requires an identical body on retries under the same idempotency key.
    execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := 10000)'
      into v_request using 'https://api.resend.com/emails', v_delivery.payload, jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || v_secret,
        'Idempotency-Key', 'agronova-installation-digest/' || v_delivery.id::text);
    update agronova_private.install_digest_deliveries
    set status = 'sending', attempts = attempts + 1, request_id = v_request, requested_at = p_now
    where id = v_delivery.id;
  end loop;
end
$$;

revoke all on function agronova_private.install_digest_recipients(),
  agronova_private.install_digest_payload(uuid, uuid, text, date, text, text),
  agronova_private.install_digest_run(timestamptz) from public, anon, authenticated, service_role;

do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    execute 'select cron.schedule($1, $2, $3)'
      using 'agronova-installation-digest', '*/5 * * * *', 'select agronova_private.install_digest_run()';
  end if;
end
$$;

commit;
