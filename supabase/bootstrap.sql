-- Run as the database owner (for example, postgres in the Supabase SQL Editor)
-- after applying the migration and creating the first verified Auth user.
-- Replace the four example values below with the operator's real information.
-- The script succeeds only on an empty Agronova database.
begin isolation level read committed;

lock table public.companies in share row exclusive mode;

do $bootstrap$
declare
  v_email text := 'replace-me@example.invalid';
  v_admin_name text := 'Replace with administrator name';
  v_company_name text := 'Replace with company name';
  v_company_code text := 'REPLACE-ME';
  v_user_id uuid;
  v_company_id uuid := gen_random_uuid();
begin
  if exists (select 1 from public.companies) then
    raise exception 'Agronova already has a company. Bootstrap is only for the first one.';
  end if;

  v_email := lower(agronova_private.trim_text(v_email));
  if v_email = 'replace-me@example.invalid' or v_company_code = 'REPLACE-ME' then
    raise exception 'Set the first administrator and company details before running bootstrap.';
  end if;

  select u.id into strict v_user_id
  from auth.users u
  where lower(agronova_private.trim_text(u.email)) = v_email
    and u.email_confirmed_at is not null
  for share;

  insert into public.companies (id, name, code)
  values (v_company_id, agronova_private.trim_text(v_company_name),
    agronova_private.trim_text(v_company_code));

  insert into public.employees (id, company_id, user_id, name, email, role)
  values (gen_random_uuid(), v_company_id, v_user_id,
    agronova_private.trim_text(v_admin_name), v_email, 'admin');

  raise notice 'Created company % with its first administrator.', v_company_id;
exception
  when no_data_found then
    raise exception 'No verified Auth user matches %.', v_email;
  when too_many_rows then
    raise exception 'More than one verified Auth user matches %.', v_email;
end
$bootstrap$;

commit;
