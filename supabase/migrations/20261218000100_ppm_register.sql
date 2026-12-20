begin;
set local search_path=pg_catalog,agronova_private,pg_temp;

-- Append-only business events. A retry key identifies a request, not a
-- distribution. Source uniqueness also applies across users and fresh keys.
create table agronova_private.ppm_requests(
 company_id uuid not null, actor uuid not null, token text not null,
 action text not null, payload jsonb not null, result jsonb not null,
 created_at timestamptz not null default clock_timestamp(),
 primary key(company_id,actor,token),
 foreign key(company_id,actor) references public.employees(company_id,id));
create table agronova_private.ppm_events(
 id uuid primary key default gen_random_uuid(), company_id uuid not null,
 kind text not null, ref text not null check(length(btrim(ref)) between 1 and 120),
 day date not null, body jsonb not null, stage text not null check(stage in ('review','approved','rejected')),
 version int not null default 1, actor uuid not null, created_at timestamptz not null default clock_timestamp(),
 reviewer uuid, reviewed_at timestamptz, reason text, result jsonb,
 unique(company_id,id),
 foreign key(company_id,actor) references public.employees(company_id,id),
 foreign key(company_id,reviewer) references public.employees(company_id,id));
create unique index ppm_business_key on agronova_private.ppm_events(company_id,kind,lower(ref)) where stage='approved';
create index ppm_history on agronova_private.ppm_events(company_id,kind,day);
create table agronova_private.ppm_movements(
 id bigint generated always as identity primary key, company_id uuid not null,
 event_id uuid not null, project_id uuid not null, task_id uuid not null,
 day date not null, category text not null, expenditure text not null,
 bucket text not null check(bucket in ('actual','overhead','reserved','committed','cip','capitalized')),
 amount bigint not null check(abs(amount)<1000000000000000),
 quantity numeric, resource text, journal_id bigint references agronova_private.finance_journals(id),
 codes jsonb, details jsonb not null default '{}',
 foreign key(company_id,event_id) references agronova_private.ppm_events(company_id,id),
 foreign key(company_id,project_id,task_id) references agronova_private.wbs_nodes(company_id,project_id,id),
 check(bucket in ('reserved','committed') or journal_id is not null));
create index ppm_distribution on agronova_private.ppm_movements(company_id,task_id,category,day);
create index ppm_source on agronova_private.ppm_movements(company_id,event_id);
alter table agronova_private.ppm_events enable row level security;
alter table agronova_private.ppm_requests enable row level security;
alter table agronova_private.ppm_movements enable row level security;
revoke all on ppm_events,ppm_requests,ppm_movements from public,anon,authenticated,service_role;

create function agronova_private.ppm_task(c uuid,t uuid,d date)
returns agronova_private.wbs_nodes language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare n wbs_nodes;
begin
 select w.* into n from wbs_nodes w join projects p on w.company_id=p.company_id and w.project_id=p.id
 where w.company_id=c and w.id=t and w.kind='task' and p.state='active'
 and d between greatest(w.start_date,p.cutover) and w.end_date;
 if not found then raise exception 'ppm_task'; end if;
 return n;
end $$;

create function agronova_private.ppm_positive(x text)
returns bigint language plpgsql immutable set search_path='' as $$
begin
 if (x ~ '^[1-9][0-9]{0,14}$') is not true then raise exception 'ppm_amount'; end if;
 return x::bigint;
end $$;

create function agronova_private.ppm_journal(e agronova_private.ppm_events,u text,lines_ jsonb)
returns bigint language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare j bigint;
begin
 j:=(public.finance_workspace(e.company_id,'save',jsonb_build_object('final',true,'document',
   jsonb_build_object('source','GL','kind','manual','party','','unit',u,'day',e.day,
    'ref','PPM/'||e.id,'description',e.kind||' '||e.ref,'lines',
    (select jsonb_agg(line||jsonb_build_object('note',e.ref) order by pos)
      from jsonb_array_elements(lines_) with ordinality l(line,pos)))))->>'id')::bigint;
 if not exists(select from finance_journals where company_id=e.company_id and id=j and status='final')
 then raise exception 'ppm_post'; end if;
 return j;
end $$;

create function agronova_private.ppm_ap(e agronova_private.ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; inv ap_invoices; j finance_journals; part jsonb;
 dist jsonb; net bigint; x bigint; cfg jsonb; t wbs_nodes; total numeric:=0; pos int:=(b->>'distribution')::int;
 source_ text; po ppm_events; received finance_items; accrual bigint:=0; new_j bigint; u text;
begin
 select * into inv from ap_invoices where company_id=c and id=(b->>'invoice')::bigint
 and state='approved' and version=(b->>'invoice_version')::int for update;
 if not found or pos is null or pos<1 or inv.body->>'day'<>e.day::text then raise exception 'stale'; end if;
 dist:=inv.body->'lines'->(pos-1);
 net:=ppm_positive(dist->>'net'); u:=inv.body->>'unit';
 source_:=inv.id||'/'||pos;
 if exists(select from ppm_events where company_id=c and kind='ap' and id<>e.id and stage='approved'
 and (body->>'invoice')::bigint=inv.id and (body->>'distribution')::int=pos)
 then raise exception 'ppm_duplicate'; end if;
 select * into strict j from finance_journals where company_id=c and id=inv.journal_id for update;
 select config into strict cfg from finance_setup where company_id=c;
 if b ? 'receipt' then
   select * into po from ppm_events where company_id=c and id=(b->>'receipt')::uuid and kind='receive' and stage='approved';
   select * into received from finance_items where company_id=c and id=(po.result->>'item')::bigint and kind='receipt';
   if not found or received.body->>'unit'<>u or received.body->'offset' is distinct from dist->'codes'
     or po.day>e.day or not exists(select from ap_suppliers where company_id=c and id=inv.supplier_id
       and lower(profile->>'name')=lower(received.body->>'supplier'))
     or exists(select from ppm_events where company_id=c and id<>e.id and stage='approved'
       and ((kind='ap' and (body->>'receipt')::uuid=po.id) or (kind='return' and (body->>'original')::uuid=po.id)))
     then raise exception 'ppm_match'; end if;
   accrual:=(received.body->>'cost')::bigint;
   if net<>accrual then
     new_j:=ppm_journal(e,u,pf_lines(case when net>accrual then received.body->'expense' else dist->'codes' end,
       case when net>accrual then dist->'codes' else received.body->'expense' end,abs(net-accrual)));
   end if;
   insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,journal_id,codes,details)
    select c,e.id,project_id,task_id,e.day,category,'variance','actual',net-accrual,coalesce(new_j,j.id),codes,
     jsonb_build_object('distribution',source_,'matched',accrual,'invoice_journal',j.id)
     from ppm_movements where event_id=po.id and bucket='actual';
   if not found then raise exception 'ppm_match'; end if;
 else
   perform ar_account(cfg,u,dist->'codes',case when b->>'capital'='true' then 'Asset' else 'Expense' end);
   for part in select * from jsonb_array_elements(b->'splits') loop
     t:=ppm_task(c,(part->>'task')::uuid,e.day);
     if not exists(select from projects where company_id=c and id=t.project_id and unit=u and segment=dist#>>'{codes,4}')
       then raise exception 'project_segment'; end if;
     x:=ppm_positive(part->>'amount'); total:=total+x;
     insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,
       journal_id,codes,details) values(c,e.id,t.project_id,t.id,e.day,coalesce(nullif(btrim(b->>'category'),''),'Direct'),
       'ap',case when b->>'capital'='true' then 'cip' else 'actual' end,x,j.id,dist->'codes',
       jsonb_build_object('distribution',source_,'number',inv.body->>'number','net',net,'description',dist->>'note',
        'billable',coalesce((b->>'billable')::boolean,false),'currency',cfg#>>'{ledger,currency}'));
   end loop;
   if total<>net or exists(select from ppm_movements where event_id=e.id group by task_id having count(*)>1)
     then raise exception 'ppm_split'; end if;
 end if;
 if j.status='draft' then
   perform public.finance_workspace(c,'post',jsonb_build_object('id',j.id,'version',j.version));
 elsif j.status<>'final' then raise exception 'ppm_post'; end if;
 return jsonb_build_object('journal',j.id,'source',source_,'amount',net-accrual,'variance_journal',new_j);
end $$;
create unique index ppm_invoice_line on agronova_private.ppm_events(company_id,((body->>'invoice')::bigint),((body->>'distribution')::int))
 where kind='ap' and stage='approved';

-- AP corrections reclassify to an approved non-project expense combination.
-- They never cancel a supplier invoice or change the payable.
create function agronova_private.ppm_correct(e agronova_private.ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; src ppm_events; m ppm_movements; j bigint;
 t wbs_nodes; cfg jsonb; u text; lines_ jsonb:='[]'; dest jsonb; amt numeric:=0;
begin
 select * into src from ppm_events where company_id=c and id=(b->>'original')::uuid
 and kind in ('ap','labor','material','equipment','transport','subcontract','site','transfer')
 and stage='approved' and day<=e.day;
 if not found or src.body ? 'receipt' or coalesce(length(btrim(b->>'reason')),0)<3
  or exists(select from ppm_events where company_id=c and kind in ('reverse','transfer','material_return','capitalize','payroll')
    and id<>e.id and stage='approved' and (body->>'original')::uuid=src.id)
 then raise exception 'ppm_locked'; end if;
 select config into strict cfg from finance_setup where company_id=c;
 if e.kind='transfer' then t:=ppm_task(c,(b->>'task')::uuid,e.day); end if;
 for m in select * from ppm_movements where event_id=src.id and amount>0 loop
   if m.bucket not in ('actual','overhead') then raise exception 'ppm_locked'; end if;
   select unit into strict u from projects where company_id=c and id=m.project_id and state='active';
   if e.kind='transfer' then
     if t.id=m.task_id then raise exception 'ppm_locked'; end if;
     select jsonb_set(m.codes,'{4}',to_jsonb(segment)) into strict dest from projects
       where company_id=c and id=t.project_id and unit=u;
   elsif src.kind in ('ap','transfer') then
     dest:=b->'offset';
     perform ar_account(cfg,u,dest,'Expense');
     if dest=m.codes then raise exception 'ppm_locked'; end if;
   else dest:=m.details->'offset'; end if;
   amt:=amt+m.amount;
   lines_:=lines_||pf_lines(dest,m.codes,m.amount);
 end loop;
 if amt<=0 then raise exception 'ppm_locked'; end if;
 j:=ppm_journal(e,u,lines_);
 insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,
  quantity,resource,journal_id,codes,details)
 select c,e.id,project_id,task_id,e.day,category,expenditure,bucket,-amount,-quantity,resource,j,codes,
  details||jsonb_build_object('reversal_of',id) from ppm_movements where event_id=src.id and amount>0;
 if e.kind='transfer' then
   insert into ppm_movements(company_id,event_id,project_id,task_id,day,category,expenditure,bucket,amount,
    quantity,resource,journal_id,codes,details)
   select c,e.id,t.project_id,t.id,e.day,category,expenditure,bucket,amount,quantity,resource,j,
    jsonb_set(codes,'{4}',to_jsonb(p.segment)),details||jsonb_build_object('transfer_of',m0.id)
    from ppm_movements m0 join projects p on p.id=t.project_id where m0.event_id=src.id and m0.amount>0;
 end if;
 return jsonb_build_object('journal',j,'amount',case when e.kind='reverse' then -amt else 0 end);
end $$;

create function agronova_private.ppm_execute(e agronova_private.ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if e.kind='ap' then return ppm_ap(e);
 elsif e.kind in ('reverse','transfer') then return ppm_correct(e);
 else raise exception 'unknown_action'; end if;
end $$;
create function agronova_private.ppm_summary(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$ select '{}'::jsonb $$;
create function agronova_private.ppm_load(c uuid,d date,is_admin boolean)
returns jsonb language sql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
 select jsonb_build_object(
 'admin',is_admin,'ledger',(select config->'ledger' from finance_setup where company_id=c),
 'tasks',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'project_id',p.id,'project',p.code,'name',w.name,
  'unit',p.unit,'segment',p.segment,'start',w.start_date,'end',w.end_date,'line',w.line_id) order by p.code,w.name)
  from wbs_nodes w join projects p on w.project_id=p.id where w.company_id=c and p.state='active' and w.kind='task'),'[]'),
 'invoices',case when is_admin then coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'version',i.version,
  'number',i.body->>'number','day',i.body->>'day','distribution',pos,'amount',part->>'net','note',part->>'note',
  'journal',i.journal_id,'status',j.status) order by i.id desc,pos)
  from ap_invoices i join finance_journals j on j.id=i.journal_id and j.company_id=c
  cross join lateral jsonb_array_elements(i.body->'lines') with ordinality as l(part,pos)
  where i.company_id=c and i.state='approved' and not exists(select from ppm_events where company_id=c and
  kind='ap' and stage='approved' and (body->>'invoice')::bigint=i.id and (body->>'distribution')::int=pos)),'[]') else '[]' end,
 'events',coalesce((select jsonb_agg(case when is_admin then to_jsonb(x)-'company_id'
  else to_jsonb(x)-'company_id'-'body'-'result' end order by x.created_at desc)
  from ppm_events x where x.company_id=c and (is_admin or x.kind not in ('rate','labor','payroll','policy'))),'[]'),
 'costs',coalesce((select jsonb_agg((to_jsonb(m)-'company_id')||jsonb_build_object('source',e.ref,'kind',e.kind,
   'journal_status',j.status,'document',j.document->>'ref','actor',e.reviewer,'approved_at',e.reviewed_at,
   'journal',case when is_admin then j.document end)
   order by m.day desc,m.id) from ppm_movements m join ppm_events e on e.id=m.event_id
   left join finance_journals j on j.company_id=c and j.id=m.journal_id
   where m.company_id=c and m.day<=d and (is_admin or m.expenditure<>'labor')),'[]'))
 ||ppm_summary(c,d,is_admin)
$$;

create function public.projects_ppm(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=p_company; b jsonb:=p_data; a text:=p_action; who public.employees;
 admin_ boolean; prev ppm_requests; key_ text:=btrim(b->>'request_key'); e ppm_events;
 row_ jsonb; res jsonb; result_ jsonb:='[]'; idx int:=0; err text; processing boolean;
begin
 select * into who from public.employees where company_id=c and user_id=auth.uid() and active and role in ('admin','manager');
 if not found then raise exception 'access_denied'; end if;
 if jsonb_typeof(b) is distinct from 'object' or length(b::text)>400000 then raise exception 'project_invalid'; end if;
 if a='ppm_load' then return ppm_load(c,coalesce((b->>'day')::date,current_date),who.role='admin'); end if;
 if a is null or a not in ('ppm_preview','ppm_apply','ppm_submit','ppm_approve','ppm_reject') or
  coalesce(length(key_),0) not between 1 and 160 then raise exception 'project_key'; end if;
 perform pg_advisory_xact_lock(hashtextextended(c::text,119));
 select * into who from public.employees where company_id=c and user_id=auth.uid() and active and role in ('admin','manager') for share;
 if not found or (who.role<>'admin' and a<>'ppm_submit') then raise exception 'access_denied'; end if;
 admin_:=who.role='admin';
 select * into prev from ppm_requests where company_id=c and actor=who.id and token=key_;
 if found then
   if prev.payload<>b or prev.action<>a then raise exception 'project_key'; end if;
   return prev.result;
 end if;
 if jsonb_typeof(b->'rows') is distinct from 'array' or jsonb_array_length(b->'rows') not between 1 and 500
 then raise exception 'ppm_batch'; end if;
 begin
 for row_ in select * from jsonb_array_elements(b->'rows') loop
  idx:=idx+1;
  begin
   if a in ('ppm_approve','ppm_reject') then
     select * into e from ppm_events where company_id=c and id=(row_->>'id')::uuid and stage='review'
       and version=(row_->>'version')::int for update;
     if not found then raise exception 'stale'; end if;
     if a='ppm_reject' and coalesce(length(btrim(row_->>'reason')),0)<3 then raise exception 'ppm_reason'; end if;
     update ppm_events set stage=case when a='ppm_reject' then 'rejected' else 'approved' end,
       version=version+1,reviewer=who.id,reviewed_at=clock_timestamp(),reason=btrim(row_->>'reason')
       where id=e.id returning * into e;
   else
     if not admin_ and (row_->>'kind' in ('labor','equipment','material','transport','subcontract','site','budget','forecast','reserve','assign')
       and not (row_ ? 'override') and exists(select from projects p join wbs_nodes w on w.project_id=p.id
        where p.company_id=c and w.id=(row_->>'task')::uuid and p.manager_id=who.id)) is not true
       then raise exception 'access_denied'; end if;
     if (row_->>'day' ~ '^(19|2[0-9])[0-9]{2}-[0-9]{2}-[0-9]{2}$' and length(btrim(row_->>'ref')) between 1 and 120
       and row_->>'kind' ~ '^[a-z_]{2,32}$') is not true then raise exception 'ppm_fields'; end if;
     processing:=a<>'ppm_submit';
     insert into ppm_events(company_id,actor,kind,ref,day,body,stage,reviewer,reviewed_at,reason)
      values(c,who.id,row_->>'kind',btrim(row_->>'ref'),(row_->>'day')::date,row_,
        case when processing then 'approved' else 'review' end,case when processing then who.id end,
        case when processing then clock_timestamp() end,row_->>'reason') returning * into e;
   end if;
   res:='{}';
   if e.stage='approved' then
     if e.kind not in ('capacity','assign','type','burden','rate','profile','fund','policy','budget','budget_transfer','forecast')
       and not exists(select from finance_periods where company_id=c and module='GL'
        and month_start=date_trunc('month',e.day)) then raise exception 'period_closed'; end if;
     res:=ppm_execute(e);
     update ppm_events set result=res where id=e.id;
   end if;
   result_:=result_||jsonb_build_object('row',idx,'id',e.id,'version',e.version,'stage',e.stage,'result',res);
  exception when others then
   get stacked diagnostics err=message_text;
   if a<>'ppm_preview' then raise; end if;
   result_:=result_||jsonb_build_object('row',idx,'error',err);
  end;
 end loop;
 if a='ppm_preview' then raise exception using errcode='P7101',message='preview'; end if;
 exception when sqlstate 'P7101' then return jsonb_build_object('preview',true,'rows',result_); end;
 res:=jsonb_build_object('rows',result_);
 insert into ppm_requests(company_id,actor,token,action,payload,result) values(c,who.id,key_,a,b,res);
 return res;
end $$;
revoke all on function agronova_private.ppm_task(uuid,uuid,date),agronova_private.ppm_positive(text),
 agronova_private.ppm_journal(agronova_private.ppm_events,text,jsonb),agronova_private.ppm_ap(agronova_private.ppm_events),
 agronova_private.ppm_correct(agronova_private.ppm_events),agronova_private.ppm_execute(agronova_private.ppm_events),
 agronova_private.ppm_summary(uuid,date,boolean),agronova_private.ppm_load(uuid,date,boolean),
 public.projects_ppm(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.projects_ppm(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
