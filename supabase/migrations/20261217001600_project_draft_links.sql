begin;
set local lock_timeout = '4s';
set local statement_timeout = '30s';

-- Organizational assignments only. A billable contract still requires the
-- original customer, site, positive amount and all original financial checks.
create table agronova_private.project_draft_links (
  company_id uuid not null, project_id uuid not null, contract_id uuid not null,
  primary key (company_id,contract_id),
  foreign key (company_id,project_id) references agronova_private.projects(company_id,id),
  foreign key (company_id,contract_id) references public.contracts(company_id,id)
);
create index project_pending_billing on agronova_private.project_draft_links(company_id,project_id);
alter table agronova_private.project_draft_links enable row level security;
revoke all on agronova_private.project_draft_links from public,anon,authenticated,service_role;

-- Retain the existing implementation and expose only the extended entry point.
alter function public.projects_workspace(uuid,text,jsonb) set schema agronova_private;
revoke all on function agronova_private.projects_workspace(uuid,text,jsonb)
  from public,anon,authenticated,service_role;

create function public.projects_workspace(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $body$
declare
  result_ jsonb; contracts_ jsonb; actor public.employees;
  p uuid; k uuid; key_ text; prior agronova_private.project_audit;
  pending agronova_private.project_draft_links;
begin
  if p_action is distinct from 'link_draft' then
    -- Original writes hold the same transaction-scoped company lock. Any
    -- exception here also rolls back the underlying operation and its audit.
    result_ := agronova_private.projects_workspace(p_company,p_action,p_data);
    if p_action='load' then
      select coalesce(jsonb_agg(case when d.contract_id is null then item
          else item || jsonb_build_object('project_id',d.project_id,'draft_link',true) end
          order by pos),'[]') into contracts_
        from jsonb_array_elements(result_->'contracts') with ordinality r(item,pos)
        left join agronova_private.project_draft_links d
          on d.company_id=p_company and d.contract_id=(item->>'id')::uuid;
      return jsonb_set(result_,'{contracts}',contracts_);
    elsif p_action='link_contract' then
      -- Convert in place only after the normal billing validation succeeded.
      select * into pending from agronova_private.project_draft_links
        where company_id=p_company and contract_id=(p_data->>'contract_id')::uuid for update;
      if found then
        if pending.project_id is distinct from (p_data->>'project_id')::uuid then
          raise exception 'project_contract';
        end if;
        delete from agronova_private.project_draft_links
          where company_id=p_company and contract_id=pending.contract_id;
      end if;
    elsif p_action='plan_approve' and exists (
      select from agronova_private.project_draft_links
        where company_id=p_company and project_id=(p_data->>'project_id')::uuid
    ) then raise exception 'project_billing_pending';
    end if;
    return result_;
  end if;

  select * into actor from public.employees where company_id=p_company
    and user_id=auth.uid() and active and role in ('admin','manager');
  if not found then raise exception 'access_denied'; end if;
  key_ := btrim(p_data->>'request_key');
  if (jsonb_typeof(p_data)='object' and length(p_data::text)<=1024
      and jsonb_typeof(p_data->'request_key')='string' and length(key_) between 1 and 160
      and (p_data - array['project_id','contract_id','request_key'])='{}'::jsonb)
      is not true then raise exception 'project_invalid'; end if;
  p := (p_data->>'project_id')::uuid;
  k := (p_data->>'contract_id')::uuid;
  perform pg_advisory_xact_lock(hashtextextended(p_company::text,119));
  perform agronova_private.require_role(p_company,array[actor.role]);
  select * into prior from agronova_private.project_audit
    where company_id=p_company and request_key=key_;
  if found then
    if prior.actor_id<>actor.id or prior.action<>p_action or prior.input<>p_data then
      raise exception 'project_key';
    end if;
    return prior.result;
  end if;
  perform 1 from agronova_private.projects where company_id=p_company and id=p and state='draft' for update;
  if not found then raise exception 'project_locked'; end if;
  if not exists(select from public.contracts where company_id=p_company and id=k)
    or exists(select from agronova_private.project_contracts where company_id=p_company and contract_id=k)
    then raise exception 'project_contract'; end if;
  insert into agronova_private.project_draft_links(company_id,project_id,contract_id)
    values(p_company,p,k) returning * into pending;
  update agronova_private.projects set version=version+1 where company_id=p_company and id=p;
  result_ := jsonb_build_object('id',k,'project_id',p,'draft_link',true);
  insert into agronova_private.project_audit(company_id,project_id,actor_id,request_key,action,input,result,current_data)
    values(p_company,p,actor.id,key_,p_action,p_data,result_,to_jsonb(pending));
  return result_;
exception
  when unique_violation then raise exception 'project_contract';
  when invalid_text_representation then raise exception 'project_invalid';
end $body$;

revoke all on function public.projects_workspace(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.projects_workspace(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
