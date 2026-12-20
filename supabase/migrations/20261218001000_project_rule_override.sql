-- An administrator can replace the latest line rule on its effective date.
begin;
set local lock_timeout = '4s';
set local statement_timeout = '30s';

alter table agronova_private.project_rules
  drop constraint project_rules_state_check,
  add constraint project_rules_state_check check(state in ('draft','approved','superseded')),
  add column superseded_by uuid,
  add column override_reason text,
  add foreign key(company_id,superseded_by) references agronova_private.project_rules(company_id,id),
  add check ((state='superseded')=(superseded_by is not null)
    and (state='superseded')=(override_reason is not null));

-- Called only within the admin approval transaction, after the company lock
-- and the standard policy, document and opening balance checks.
create function agronova_private.pf_supersede(
  candidate agronova_private.project_rules, payload jsonb, actor_id uuid
) returns date[] language plpgsql security invoker set search_path='' as $supersede$
declare
  prior agronova_private.project_rules;
  reason text:=btrim(payload->>'override_reason');
  pending jsonb;
  affected date[];
begin
  if coalesce(length(reason),0) not between 1 and 500 or jsonb_typeof(payload->'override_reason')<>'string'
    then raise exception 'pf_override_reason'; end if;
  select * into prior from agronova_private.project_rules
    where company_id=candidate.company_id and project_id=candidate.project_id and line_id=candidate.line_id
      and id=(payload->>'override_id')::uuid and state='approved'
      and effective=candidate.effective and version<candidate.version for update;
  if not found then raise exception 'pf_stale'; end if;

  -- Compare the exact set the approver saw, including proposal revisions.
  select coalesce(jsonb_object_agg(id::text,version),'{}'),array_agg(distinct day order by day)
    into pending,affected from agronova_private.project_proposals
    where company_id=prior.company_id and line_id=prior.line_id and rule_id=prior.id
      and state in ('reserved','review');
  if pending is distinct from payload->'pending' then raise exception 'pf_stale'; end if;

  update agronova_private.project_rules
    set state='superseded',superseded_by=candidate.id,override_reason=reason
    where company_id=prior.company_id and id=prior.id;
  update agronova_private.project_proposals
    set state='cancelled',version=version+1,updated_at=clock_timestamp(),
        snapshot=snapshot||jsonb_build_object('reviewer',actor_id,'review_note',reason,'replacement_rule',candidate.id)
    where company_id=prior.company_id and line_id=prior.line_id and rule_id=prior.id
      and state in ('reserved','review');
  return coalesce(affected,'{}'::date[]);
end $supersede$;
revoke all on function agronova_private.pf_supersede(agronova_private.project_rules,jsonb,uuid)
  from public,anon,authenticated,service_role;

-- Keep the existing RPC, idempotency log, authorization and all other actions.
-- Abort the deployment on an unexpected approval implementation.
do $upgrade$
declare
  rpc regprocedure:='public.projects_finance(uuid,text,jsonb)'::regprocedure;
  definition text:=pg_get_functiondef(rpc);
  original text;
  patch record;
begin
  for patch in select * from (values
    ('opening_ jsonb; linked uuid; prior_ jsonb;',
     'opening_ jsonb; linked uuid; prior_ jsonb; override_days date[];'),
    ($a$and state='approved' and (effective>=r.effective or version>=r.version)$a$,
     $b$and state='approved' and (effective>=r.effective or version>=r.version)
       and id is distinct from (b->>'override_id')::uuid$b$),
    ($a$for prior_ in select * from jsonb_array_elements(r.opening) loop$a$,
     $b$if b ? 'override_id' then
      override_days:=agronova_private.pf_supersede(r,b,actor.id);
    end if;
    for prior_ in select * from jsonb_array_elements(r.opening) loop$b$),
    ($a$set state='approved',approved_by=actor.id,approved_at=clock_timestamp()
      where id=r.id returning * into r;$a$,
     $b$set state='approved',approved_by=actor.id,approved_at=clock_timestamp()
      where id=r.id returning * into r;
    if override_days is not null then
      foreach d in array override_days loop
        perform agronova_private.pf_reserve(c,l,d,actor.id);
      end loop;
    end if;$b$)
  ) changes(before_text,after_text) loop
    original:=patch.before_text;
    if cardinality(string_to_array(definition,original))<>2 then
      raise exception 'Unexpected Projects approval code. Review before applying.';
    end if;
    definition:=replace(definition,original,patch.after_text);
  end loop;
  execute definition;
end $upgrade$;
commit;
