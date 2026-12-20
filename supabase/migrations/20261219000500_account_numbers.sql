begin;
set local lock_timeout = '4s';

-- Codes embedded in booked transactions are stable account keys. The public
-- number is versioned separately. Never update a posted document to renumber it.
create table agronova_private.account_number_history (
 seq bigint generated always as identity primary key,
 company_id uuid not null references public.companies(id),
 stable_code text not null, previous_code text not null, current_code text not null,
 actor uuid not null, changed_at timestamptz not null default clock_timestamp(),
 reason text not null check(length(btrim(reason)) between 1 and 240),
 check(previous_code<>current_code)
);
create index account_number_latest on agronova_private.account_number_history(company_id,stable_code,seq desc);
alter table agronova_private.account_number_history enable row level security;
revoke all on agronova_private.account_number_history from public,anon,authenticated,service_role;

-- Enforce uniqueness on subsequent Excel imports and on the older unused-code
-- correction route as well. A historical number can only return to its owner.
create function agronova_private.guard_account_numbers()
returns trigger language plpgsql set search_path='' as $$
begin
 if exists(select from agronova_private.account_number_history h
   where h.company_id=new.company_id and
   ((new.config#>'{hierarchy,2}' ? h.stable_code) is not true or
    (h.current_code<>h.stable_code and new.config#>'{hierarchy,2}' ? h.current_code)))
 then raise exception 'number_reserved'; end if;
 return new;
end $$;
revoke all on function agronova_private.guard_account_numbers() from public,anon,authenticated;
create trigger guard_account_numbers after insert or update of config on agronova_private.finance_setup
 for each row execute function agronova_private.guard_account_numbers();
create trigger guard_approved_numbers after update of config on agronova_private.finance_drafts
 for each row when (new.config is not null) execute function agronova_private.guard_account_numbers();

create function public.finance_numbering(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 role_ text; actor_ uuid:=auth.uid(); cfg jsonb; rev int; last_seq bigint;
 code_ text; old_ text:=p_data->>'old'; next_ text:=p_data->>'new';
 reason_ text:=btrim(p_data->>'reason'); deadline timestamptz;
 numbers jsonb; history jsonb; journal_count bigint;
begin
 select e.role into role_ from public.employees e where e.company_id=p_company
  and e.user_id=actor_ and e.active and e.role in ('admin','manager');
 if role_ is null then raise exception 'access_denied'; end if;
 if p_action is null or p_action not in ('number_list','number_preview','number_apply')
   then raise exception 'unknown_action'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
 select config,revision into cfg,rev from agronova_private.finance_setup where company_id=p_company;
 select coalesce(max(seq),0) into last_seq from agronova_private.account_number_history where company_id=p_company;
 select expires_at into deadline from agronova_private.recode_access
  where company_id=p_company and actor=actor_ and role_='admin' and expires_at>clock_timestamp();

 if p_action<>'number_list' then
   if deadline is null then raise exception 'number_expired'; end if;
   if rev is null or (p_data->>'base')::int is distinct from rev
     or (p_data->>'sequence')::bigint is distinct from last_seq then raise exception 'stale'; end if;
   if exists(select from agronova_private.finance_drafts where company_id=p_company
       and state in ('draft','approved','activating')) then raise exception 'recode_draft'; end if;
   -- Only accept the current published number, never a stale alias.
   select k into code_ from jsonb_object_keys(cfg#>'{hierarchy,2}') as t(k)
    where coalesce((select current_code from agronova_private.account_number_history h
                    where h.company_id=p_company and h.stable_code=k order by seq desc limit 1),k)=old_;
   if (code_ is not null and next_ ~ '^[0-9]+$' and next_<>old_
     and length(next_)=(cfg#>>'{widths,2}')::int
     and jsonb_typeof(p_data->'new')='string' and jsonb_typeof(p_data->'old')='string')
     is not true then raise exception 'invalid_code'; end if;
   if (next_<>code_ and cfg#>'{hierarchy,2}' ? next_) or exists(
      select from agronova_private.account_number_history h where h.company_id=p_company
       and h.stable_code<>code_ and h.current_code=next_)
     then raise exception 'number_reserved'; end if;
   if (jsonb_typeof(p_data->'reason')='string' and length(reason_) between 1 and 240) is not true
     then raise exception 'number_reason'; end if;
   if p_action='number_preview' then
     select count(*) into journal_count from agronova_private.finance_journals j where company_id=p_company
       and exists(select from jsonb_array_elements(j.document->'lines') l where l#>>'{codes,2}'=code_);
     return jsonb_build_object('name',cfg#>>array['hierarchy','2',code_,'name'],
       'journals',journal_count,'original',code_,'expires',deadline);
   end if;
   if p_data->'confirmed' is distinct from 'true'::jsonb then raise exception 'approval_required'; end if;
   insert into agronova_private.account_number_history(company_id,stable_code,previous_code,current_code,actor,reason)
     values(p_company,code_,old_,next_,actor_,reason_) returning seq into last_seq;
 end if;
 select coalesce(jsonb_object_agg(stable_code,current_code),'{}'::jsonb) into numbers
 from (select distinct on (stable_code) stable_code,current_code from agronova_private.account_number_history
       where company_id=p_company order by stable_code,seq desc) n where stable_code<>current_code;
 if role_='admin' then
   select coalesce(jsonb_agg(jsonb_build_object('original',h.stable_code,'old',h.previous_code,
     'new',h.current_code,'time',h.changed_at,'reason',h.reason,'actor',e.name) order by h.seq desc),'[]'::jsonb)
    into history from agronova_private.account_number_history h left join public.employees e
      on e.company_id=h.company_id and e.user_id=h.actor where h.company_id=p_company;
 end if;
 return jsonb_build_object('numbers',numbers,'sequence',last_seq,'expires',deadline,'history',history,
   'reserved',coalesce((select jsonb_agg(distinct current_code) from agronova_private.account_number_history
                       where company_id=p_company and current_code<>stable_code),'[]'::jsonb))
   ||case when p_action='number_apply' then jsonb_build_object('setup',cfg,'version',rev) else '{}'::jsonb end;
end $$;
revoke all on function public.finance_numbering(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_numbering(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
