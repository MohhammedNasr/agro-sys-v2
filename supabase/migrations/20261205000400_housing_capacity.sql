begin;
create function public.wf_edit_unit(p_company uuid,p_site uuid,p_unit uuid,p_request uuid,p_name text,p_capacity int,p_old_name text,p_old_capacity int)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform agronova_private.require_role(p_company,array['admin','manager'],true);
 if not agronova_private.accept_create('wf.edit_unit',p_request,jsonb_build_array(p_company,p_site,p_unit,p_name,p_capacity,p_old_name,p_old_capacity))
 then return jsonb_build_object('id',p_unit);end if;
 if p_capacity is not null and p_capacity<(select count(*) from public.wf_stays where unit_id=p_unit and company_id=p_company and exited is null)
 then raise exception 'unit_full'; end if;
 update public.wf_units set name=trim(p_name),capacity=p_capacity where company_id=p_company and site_id=p_site and id=p_unit
 and name=p_old_name and capacity is not distinct from p_old_capacity;
 if not found then raise exception 'stale_version'; end if;
 return jsonb_build_object('id',p_unit);
end $$;
revoke all on function public.wf_edit_unit(uuid,uuid,uuid,uuid,text,int,text,int) from public,anon,authenticated;
grant execute on function public.wf_edit_unit(uuid,uuid,uuid,uuid,text,int,text,int) to authenticated;
notify pgrst,'reload schema';
commit;
