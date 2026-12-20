begin;
set local search_path=pg_catalog,agronova_private,pg_temp;
-- No rows are seeded. Product administrators cannot turn on a finance
-- experiment. A separate database-owner release is required per company.
create table agronova_private.ppm_features(
 company_id uuid not null references finance_setup(company_id),
 feature text not null check(feature in ('trade','asset','methods','cip')),
 approval text not null check(length(btrim(approval))>=5), primary key(company_id,feature));
alter table ppm_features enable row level security;
revoke all on ppm_features from public,anon,authenticated,service_role;

create table agronova_private.ppm_shares(
 company_id uuid not null, event_id uuid not null, line_id uuid not null, project_id uuid not null, task_id uuid not null,
 first_day date not null, last_day date not null, amount bigint not null check(amount>0),
 primary key(company_id,line_id,task_id),check(first_day<=last_day),
 foreign key(company_id,line_id) references contract_lines(company_id,id),
 foreign key(company_id,project_id,task_id) references wbs_nodes(company_id,project_id,id),
 foreign key(company_id,event_id) references ppm_events(company_id,id));
alter table ppm_shares enable row level security;
revoke all on ppm_shares from public,anon,authenticated,service_role;

-- Legacy allocations remain whole. A legacy line with multiple linked tasks
-- has no arbitrary task attribution until an allocation is approved.
create view agronova_private.ppm_funding as
 with parts as (select * from ppm_shares union all
 select l.company_id,null,l.id,l.project_id,
 (select case when count(*)=1 then (array_agg(id))[1] end from wbs_nodes where line_id=l.id),
 l.start_date,l.end_date,l.amount from contract_lines l where not exists(select from ppm_shares where line_id=l.id))
 select a.*,l.contract_id,l.code,l.amount ceiling,l.project_id owner_id,
 sum(a.amount) over(partition by a.line_id order by a.task_id) upper_bound
 from parts a join contract_lines l on l.company_id=a.company_id and l.id=a.line_id;
revoke all on ppm_funding from public,anon,authenticated,service_role;

create function agronova_private.ppm_fund(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; l contract_lines; b jsonb:=e.body; s jsonb; t wbs_nodes; u text;
 last_ date:=(b->>'end')::date; total numeric:=0; pct numeric:=0; amt bigint; match_ boolean;
begin
 select * into strict l from contract_lines where company_id=c and id=(b->>'line')::uuid;
 select unit into strict u from projects where id=l.project_id and state='active';
 if exists(select from project_proposals where company_id=c and line_id=l.id and state<>'cancelled')
 or exists(select from ppm_shares where line_id=l.id) or
 exists(select from ppm_events where company_id=c and kind='invoice' and stage='approved' and body->>'line'=l.id::text)
 or e.day<l.start_date or last_>l.end_date then raise exception 'ppm_locked'; end if;
 match_:=b#>'{splits,0}' ? 'percent';
 for s in select * from jsonb_array_elements(b->'splits') loop
   t:=ppm_task(c,(s->>'task')::uuid,e.day);
   if last_>t.end_date or not exists(select from projects where id=t.project_id and unit=u)
     or match_<>(s?'percent') then raise exception 'ppm_split'; end if;
   if match_ then
     if ((s->>'percent')::numeric>0 and scale((s->>'percent')::numeric)<=6) is not true then raise exception 'ppm_split'; end if;
     pct:=pct+(s->>'percent')::numeric;
     amt:=round(l.amount*pct/100)-total;
   else amt:=ppm_positive(s->>'amount'); end if;
   total:=total+amt;
   insert into ppm_shares values(c,e.id,l.id,t.project_id,t.id,e.day,last_,amt);
 end loop;
 if total<>l.amount or (match_ and pct<>100) then raise exception 'ppm_split'; end if;
 return jsonb_build_object('line',l.id,'amount',total);
end $$;

create function agronova_private.ppm_limit() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if new.state in ('reserved','draft','complete') and (
   exists(select from ppm_shares f join projects p on p.id=f.project_id where f.line_id=new.line_id
     and (new.day not between f.first_day and f.last_day or p.state<>'active'))
   or exists(select from ppm_events where company_id=new.company_id and kind='invoice'
    and stage='approved' and body->>'line'=new.line_id::text))
   then raise exception 'ppm_funding'; end if;
 return new;
end $$;
create trigger ppm_proposal_guard before insert or update on project_proposals
 for each row execute function ppm_limit();

create function agronova_private.ppm_policy(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; l contract_lines; p projects; cfg jsonb; name_ text:=b->>'feature'; path_ text;
begin
 select * into strict l from contract_lines where company_id=c and id=(b->>'line')::uuid;
 select * into strict p from projects where id=l.project_id and state='active';
 select config into strict cfg from finance_setup where company_id=c;
 if not exists(select from ppm_features where company_id=c and feature=name_) or
  coalesce(length(btrim(b->>'reason')),0)<5 or not (e.day between l.start_date and l.end_date) then raise exception 'ppm_disabled'; end if;
 if name_='asset' then
   if not exists(select from public.employees where company_id=c and active and role='admin' and id=(b->>'reviewer')::uuid)
   or (b->>'reviewer')::uuid=e.reviewer then raise exception 'access_denied'; end if;
 elsif name_='methods' then
   foreach path_ in array array['billing','revenue'] loop
     if (b->>path_ in ('existing','rate','reimbursable','plus','complete','spent')) is not true then raise exception 'ppm_method'; end if;
     if b->>path_='rate' then perform ppm_positive(b->>'billing_rate'); end if;
     if b->>path_='plus' and ((b->>'markup')::numeric between 0 and 500) is not true then raise exception 'ppm_method'; end if;
   end loop;
 elsif name_='trade' then
   if (b->>'currency' ~ '^[A-Z]{3}$' and b->>'pricing' in ('inclusive','exclusive')
    and (b->>'tax')::numeric between 0 and 100 and (b->>'retain')::numeric between 0 and 100
    and b#>>'{revenue,4}'=p.segment and b->>'direction'='ledger_per_unit'
    and (b->>'release_days')::integer between 0 and 3650) is not true then raise exception 'ppm_policy'; end if;
   perform ar_account(cfg,p.unit,b->'revenue','Revenue');
   perform ar_account(cfg,p.unit,b->'cash','Asset');
   if (b->>'tax')::numeric>0 then perform ar_account(cfg,p.unit,b->'tax_account','Liability'); end if;
   if b->>'currency'<>cfg#>>'{ledger,currency}' then
     perform ar_account(cfg,p.unit,b->'gain','Revenue'); perform ar_account(cfg,p.unit,b->'loss','Expense');
   end if;
 else raise exception 'ppm_policy'; end if;
 return jsonb_build_object('line',l.id,'feature',name_);
end $$;

create function agronova_private.ppm_target(c uuid,l contract_lines,d date,path_ text,prior bigint,cap bigint)
returns bigint language plpgsql stable set search_path=pg_catalog,agronova_private,pg_temp as $$
declare b jsonb; method_ text; cost numeric; hours_ numeric; denom numeric; n numeric;
begin
 select body into b from ppm_events where company_id=c and kind='policy' and stage='approved'
  and body->>'feature'='methods' and body->>'line'=l.id::text and day<=d order by day desc,created_at desc limit 1;
 method_:=b->>path_;
 if method_ is null or method_='existing' then return prior; end if;
 if not exists(select from ppm_features where company_id=c and feature='methods') then raise exception 'ppm_disabled'; end if;
 if exists(select from ppm_funding f where f.line_id=l.id and (f.task_id is null or exists(
   select from ppm_funding g where g.task_id=f.task_id and g.line_id<>l.id))) then raise exception 'ppm_scope'; end if;
 select coalesce(sum(m.amount),0),coalesce(sum(m.quantity) filter(where m.expenditure='labor'),0) into cost,hours_
 from ppm_movements m join ppm_funding f on f.task_id=m.task_id and f.line_id=l.id
 where m.company_id=c and m.day<=d and m.bucket='actual' and m.details->>'billable'='true';
 if method_='spent' then
   select sum(f.budget) into denom from ppm_funds f join ppm_funding a on f.task_id=a.task_id where a.line_id=l.id;
   if coalesce(denom,0)<=0 then raise exception 'ppm_denominator'; end if;
 end if;
 n:=case method_ when 'complete' then l.amount*(project_line_progress(c,l.id,d)->>'executed_pct')::numeric/100
   when 'spent' then l.amount*cost/denom when 'rate' then hours_*(b->>'billing_rate')::numeric
   when 'reimbursable' then cost when 'plus' then cost*(1+(b->>'markup')::numeric/100) end;
 if n is null then raise exception 'ppm_denominator'; end if;
 return least(cap,greatest(0,round(n)));
end $$;

-- Retain 01500 validation and reservation machinery. Change only the authorization and cumulative targets.
create or replace function agronova_private.pf_validate(c uuid, l agronova_private.contract_lines, r jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare pr agronova_private.projects; cfg jsonb; cust agronova_private.ar_customers;
  rev text:=r->>'revenue'; bill text:=r->>'billing'; k text; codes jsonb; measurement jsonb;
begin
  select * into strict pr from agronova_private.projects where company_id=c and id=l.project_id;
  select config into strict cfg from agronova_private.finance_setup where company_id=c;
  if (jsonb_typeof(r)='object' and length(r::text)<=6000
      and bill in ('none','signed','accept','execute','period','milestone')
      and rev in ('none','deferred','immediate','asset')
      and r->>'effective' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      and (r->>'effective')::date between greatest(pr.cutover,l.start_date) and l.end_date)
       is not true then raise exception 'pf_rule'; end if;
  if coalesce(r->>'currency','')<>cfg#>>'{ledger,currency}' or coalesce(r->>'tax','false')<>'false'
     or coalesce(r->>'retention','false')<>'false' then raise exception 'pf_unsupported'; end if;
  if bill='none' and rev='none' then return '{}'::jsonb; end if;
  if (r->>'formula' in ('fixed','percent','units') and r->>'repeat' in ('once','period','unit')
       and r->>'evidence' in ('accept','execute','signed','period','milestone')
       and coalesce(nullif(r->>'cap',''),l.amount::text) ~ '^[1-9][0-9]{0,14}$'
       and coalesce(nullif(r->>'cap','')::bigint,l.amount)<=l.amount
       and (r->>'formula'<>'fixed' or (r->>'fixed' ~ '^[1-9][0-9]{0,14}$' and (r->>'fixed')::numeric<=l.amount))
       and (r->>'formula'<>'percent' or (r->>'percent' ~ '^[0-9]{1,3}([.][0-9]{1,8})?$'
         and (r->>'percent')::numeric>0 and (r->>'percent')::numeric<=100))
       and ((bill<>'period' and r->>'evidence'<>'period' and r->>'repeat'<>'period') or
         r->>'periods' ~ '^[1-9][0-9]{0,2}$')) is not true then raise exception 'pf_rule'; end if;
  measurement:=agronova_private.project_line_progress(c,l.id,pr.end_date);
  if ((bill='milestone' or r->>'evidence'='milestone') and measurement->>'method' is distinct from 'milestone')
    or ((r->>'formula'='units' or r->>'repeat'='unit') and
      ((measurement->>'method' in ('devices','days','hours','quantity')) is not true
        or (measurement->>'target')::numeric is distinct from l.quantity))
    or (r ? 'periods' and (r->>'periods' ~ '^[1-9][0-9]{0,2}$') is not true)
    then raise exception 'pf_rule'; end if;
  if (rev='immediate' and (bill='none' or bill<>r->>'evidence')) or
     (bill='none' and rev not in ('none','asset')) or
     (rev='asset' and r->>'evidence' not in ('execute','accept','milestone'))
    then raise exception 'pf_policy'; end if;
  if rev='asset' and current_setting('agronova.project_assets',true) is distinct from 'sandbox' and not exists(
    select from agronova_private.ppm_features f join agronova_private.ppm_events e on e.company_id=f.company_id
    where f.company_id=c and f.feature='asset' and e.kind='policy' and e.stage='approved' and e.body->>'feature'='asset'
     and e.body->>'line'=l.id::text and e.day<=(r->>'effective')::date
     and e.body->>'reviewer'=r->>'reviewer_id' and e.reviewer::text<>r->>'reviewer_id'
   ) then raise exception 'pf_asset'; end if;
  if rev='none' or (bill='period' and (r->>'repeat'<>'period' or rev='immediate'))
     or (bill<>'period' and r->>'repeat'='period')
     or ((r->>'formula'='units' or r->>'repeat'='unit') and bill not in ('execute','accept'))
    then raise exception 'pf_policy'; end if;
  if coalesce(length(btrim(r->>'policy')),0) not between 1 and 200 then raise exception 'pf_policy'; end if;
  if not exists(select from public.employees where company_id=c and id=(r->>'accountant_id')::uuid
        and active and role in ('manager','admin')) or not exists(select from public.employees
        where company_id=c and id=(r->>'reviewer_id')::uuid and active and role='admin')
    then raise exception 'pf_scope'; end if;
  select * into cust from agronova_private.ar_customers where company_id=c and id=l.customer_id;
  if not found or (cust.profile->>'unit'=pr.unit and cust.profile->'active'='true'
      and exists(select from jsonb_array_elements(cust.profile->'sites') x where x->>'name'=l.site))
      is not true then raise exception 'pf_customer'; end if;
  perform agronova_private.ar_account(cfg,pr.unit,cust.profile->'account','Asset');
  foreach k in array array['revenueAccount','deferredAccount','assetAccount'] loop
    if (k='deferredAccount' and rev not in ('deferred','none')) or (k='assetAccount' and rev<>'asset') then continue; end if;
    codes:=r->k;
    if jsonb_typeof(codes) is distinct from 'array' or codes->>4 is distinct from pr.segment or
      codes=cust.profile->'account' then raise exception 'pf_account'; end if;
    if exists(select from jsonb_array_elements_text(codes) with ordinality z(v,i)
      where cfg#>>array['hierarchy',(i-1)::text,v,'type']='Parent') then raise exception 'pf_account'; end if;
    perform agronova_private.ar_account(cfg,pr.unit,codes,
      case k when 'revenueAccount' then 'Revenue' when 'deferredAccount' then 'Liability' else 'Asset' end);
  end loop;
  return jsonb_build_object('account',cust.profile->'account','unit',pr.unit,
    'name',cust.profile->>'name','site',l.site,'customer_id',cust.id,'customer_version',cust.version,
    'terms',cust.profile->'terms','currency',cfg#>>'{ledger,currency}');
end $$;
create or replace function agronova_private.pf_calculate(c uuid, l agronova_private.contract_lines,
  d date, r jsonb, omit uuid default null)
returns jsonb language plpgsql set search_path='' as $$
declare
  facts jsonb:=agronova_private.project_line_progress(c,l.id,d);
  customer jsonb; out_ jsonb:='{}'; bill text:=r->>'billing'; rev text:=r->>'revenue';
  f numeric; evidence numeric; n numeric; qty numeric; ceiling_ bigint; start_ date;
  months int; elapsed int; b bigint:=0; v bigint:=0; inv bigint; rec bigint; asset bigint;
  path_ text; category text; target_ bigint; used_ bigint; held bigint; diff bigint; amt bigint;
  reason_ text; lines jsonb; portions jsonb; piece bigint; avail bigint; doc record; cr jsonb;
  enabled bool; prior boolean; ledger_scale int;
begin
  select d>=cutover and d>=l.start_date into enabled from agronova_private.projects
    where company_id=c and id=l.project_id;
  if r is not null then
    customer:=agronova_private.pf_validate(c,l,r);
    start_:=(r->>'effective')::date;
    enabled:=enabled and d>=start_;
  end if;
  select coalesce(sum(billed),0),coalesce(sum(recognized),0),
    coalesce(sum(case kind when 'asset' then amount when 'settlement' then -amount else 0 end)
      filter(where day<=d and document#>'{lines,0,codes}'=r->'assetAccount' or
           day<=d and document#>'{lines,1,codes}'=r->'assetAccount'),0),
    coalesce(bool_or(day>d),false)
  into inv,rec,asset,prior from agronova_private.project_ledger
    where company_id=c and line_id=l.id and journal_id is not null;
  if enabled and r is not null and (bill<>'none' or rev<>'none') then
    months:=greatest(coalesce(nullif(r->>'periods','')::int,1),1);
    elapsed:=least(months,1+12*(extract(year from least(d,l.end_date))-extract(year from start_))
      +extract(month from least(d,l.end_date))-extract(month from start_));
    -- A Jan 31 monthly anniversary is due on Feb 28, not Feb 1.
    if elapsed>1 and start_+make_interval(months=>elapsed-1)>least(d,l.end_date)
      then elapsed:=elapsed-1; end if;
    f:=agronova_private.pf_factor(bill,facts,months,elapsed);
    evidence:=agronova_private.pf_factor(r->>'evidence',facts,months,elapsed);
    if r->>'evidence'='period' then
      evidence:=least(evidence,coalesce((facts->>'executed_pct')::numeric/100,0));
    end if;
    ceiling_:=coalesce(nullif(r->>'cap','')::bigint,l.amount);
    qty:=case when bill='accept' then (facts->>'accepted_qty')::numeric
        else (facts->>'executed_qty')::numeric end;
    if f>0 then
      n:=case r->>'repeat' when 'unit' then qty when 'period' then elapsed else 1 end;
      b:=least(ceiling_,round(case r->>'formula'
        when 'fixed' then (r->>'fixed')::numeric*n
        when 'units' then l.price::numeric*qty
        when 'percent' then l.amount::numeric*(r->>'percent')::numeric/100*
          case when bill in ('period','milestone') or
             (bill in ('execute','accept') and facts->>'method' in ('manual','timeline','milestone'))
            then f else n end end));
    end if;
    v:=case when rev='immediate' then b when rev='none' then 0
        else least(l.amount,coalesce(round(l.amount*evidence),0)) end;
    if bill<>'none' then b:=agronova_private.ppm_target(c,l,d,'billing',b,ceiling_); end if;
    if rev='immediate' then v:=b;
    elsif rev in ('deferred','asset') then v:=agronova_private.ppm_target(c,l,d,'revenue',v,ceiling_); end if;
  end if;
  select (config#>>'{ledger,scale}')::int into ledger_scale from agronova_private.finance_setup where company_id=c;
  foreach path_ in array array['billing','revenue'] loop
    lines:='[]'; portions:='[]';
    target_:=case path_ when 'billing' then b else v end;
    used_:=case path_ when 'billing' then inv else rec end;
    select coalesce(sum(amount),0) into held from agronova_private.project_proposals
      where company_id=c and line_id=l.id and path=path_ and state in ('reserved','draft')
        and id is distinct from omit;
    category:=case when path_='billing' then case when rev='asset' then 'settlement' else 'invoice' end
                  when rev='asset' then 'asset' else 'recognition' end;
    diff:=target_-used_-held;
    amt:=greatest(0,diff);
    reason_:='due';
    if not enabled then reason_:='before_cutover';
    elsif r is null or (path_='billing' and bill='none') or (path_='revenue' and rev in ('immediate','none'))
      then reason_:='tracking';
    elsif prior or exists(select from agronova_private.project_proposals where company_id=c
         and line_id=l.id and day>d and state in ('draft','reserved')) then reason_:='blocked';
    elsif diff<0 then
      category:='correction'; reason_:='correction'; amt:=-diff;
    elsif diff=0 then reason_:=case when target_=0 then 'no_evidence' else 'no_delta' end;
    elsif path_='billing' then
      if category='settlement' then
        amt:=least(amt,greatest(0,asset-held));
        if amt=0 then reason_:='awaiting_asset'; end if;
        cr:=r->'assetAccount';
      else
        cr:=case when rev='immediate' then r->'revenueAccount' else r->'deferredAccount' end;
      end if;
      if amt>0 then lines:=agronova_private.pf_lines(customer->'account',cr,amt); end if;
    elsif category='asset' then
      lines:=agronova_private.pf_lines(r->'assetAccount',r->'revenueAccount',amt);
    else
      -- Never rederive the invoice distribution from today's template.
      for doc in select * from agronova_private.project_ledger
        where company_id=c and line_id=l.id and kind='invoice' and deferred>0 and day<=d
        order by day,doc_id loop
        select doc.deferred-coalesce(sum((a->>'amount')::bigint),0) into avail
        from agronova_private.project_proposals pr cross join lateral jsonb_array_elements(pr.snapshot->'allocations') a
        where pr.company_id=c and pr.line_id=l.id and pr.state='reserved' and pr.kind='recognition'
          and pr.id is distinct from omit and (a->>'doc_id')::bigint=doc.doc_id;
        piece:=least(amt,greatest(0,avail));
        if piece>0 then
          portions:=portions||jsonb_build_object('doc_id',doc.doc_id,'number',doc.body->>'number',
            'amount',piece::text,'available',avail::text);
          lines:=lines||agronova_private.pf_lines(doc.body->'deferred',doc.body->'account',piece);
          amt:=amt-piece;
        end if;
        exit when amt=0;
      end loop;
      amt:=diff-amt;
      if amt=0 then reason_:='awaiting_invoice'; end if;
    end if;
    if reason_ not in ('due','correction') then amt:=0; end if;
    out_:=out_||jsonb_build_object(path_,jsonb_build_object(
      'kind',category,'target',target_::text,'used',used_::text,'reserved',held::text,'delta',diff::text,
      'amount',amt::text,'reason',reason_,'lines',lines,'allocations',portions,
      'customer',customer,'scale',ledger_scale,'event_ids',coalesce(facts->'event_ids','[]')));
  end loop;
  return out_;
end $$;

create function agronova_private.ppm_trade(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
declare c uuid:=e.company_id; b jsonb:=e.body; pol ppm_events; src ppm_events; l contract_lines; cust ar_customers;
 cfg jsonb; r jsonb; fx finance_exchange_rates; curr text; base_ text; amt bigint; tx bigint; quote numeric:=1;
 net bigint:=0; tax bigint:=0; gross bigint; held bigint:=0; due bigint; used numeric; unlocked numeric; taken numeric;
 diff bigint:=0; ar jsonb; j bigint; doc jsonb; target ar_items; posted bigint; stamp date; k text:=e.kind;
begin
 if not exists(select from ppm_features where company_id=c and feature='trade') then raise exception 'ppm_disabled'; end if;
 if k='invoice' then
   select * into pol from ppm_events where company_id=c and stage='approved' and kind='policy' and day<=e.day
     and body->>'line'=b->>'line' and body->>'feature'='trade' order by day desc,created_at desc limit 1;
 else
   select * into src from ppm_events where company_id=c and stage='approved' and kind='invoice'
    and id=(b->>'original')::uuid and day<=e.day;
   select * into pol from ppm_events where company_id=c and id=(src.result->>'policy')::uuid;
 end if;
 if not found then raise exception 'ppm_policy'; end if;
 r:=pol.body;
 select * into strict l from contract_lines where company_id=c and id=(r->>'line')::uuid;
 if not exists(select from projects where company_id=c and id=l.project_id and state='active') or
    (k='invoice' and (e.day not between l.start_date and l.end_date
     or exists(select from project_proposals where line_id=l.id and state<>'cancelled')
     or exists(select from project_rules where line_id=l.id and state='approved')
     or exists(select from ppm_shares s join projects p on p.id=s.project_id where s.line_id=l.id
       and (p.state<>'active' or e.day not between s.first_day and s.last_day)))) then raise exception 'ppm_locked'; end if;
 select * into strict cust from ar_customers where company_id=c and id=l.customer_id;
 select config into strict cfg from finance_setup where company_id=c;
 base_:=cfg#>>'{ledger,currency}'; curr:=r->>'currency'; stamp:=e.day;
 if curr<>base_ and k in ('invoice','collect') then
   select * into fx from finance_exchange_rates where company_id=c and base_currency=base_ and currency=curr
    and period=date_trunc('month',stamp) order by version desc limit 1;
   if not found or fx.version is distinct from (b->>'fx_version')::int then raise exception 'ppm_rate'; end if;
   quote:=fx.rate;
 end if;
 if k='invoice' then
   tx:=ppm_positive(b->>'amount'); amt:=round(tx*quote);
   net:=case when r->>'pricing'='inclusive' then round(amt*100::numeric/(100+(r->>'tax')::numeric)) else amt end;
   tax:=case when r->>'pricing'='inclusive' then amt-net else round(net*(r->>'tax')::numeric/100) end;
   held:=round(net*(r->>'retain')::numeric/100); gross:=net+tax; due:=gross-held;
   select coalesce(sum((result->>'net')::numeric),0) into used from ppm_events
    where company_id=c and stage='approved' and kind in ('invoice','credit') and result->>'line'=l.id::text;
   if net<=0 or net+used>l.amount then raise exception 'ppm_funding'; end if;
   doc:=jsonb_build_object('kind','invoice','due',e.day+(cust.profile->>'terms')::integer,'account',r->'revenue');
 else
   select * into strict target from ar_items where company_id=c and id=(src.result->>'document')::bigint;
   select coalesce(sum((result->>'released')::numeric),0),coalesce(sum((result->>'transaction')::numeric),0)
    into unlocked,taken from ppm_events where company_id=c and kind in ('release','collect','reverse_receipt')
    and stage='approved' and (case when kind='reverse_receipt' then result->>'invoice' else body->>'original' end)=src.id::text;
   held:=(src.result->>'retained')::bigint-unlocked;
   if k='release' then
     amt:=ppm_positive(b->>'amount');
     if amt>held or e.day<(src.result->>'release_on')::date or target.remaining<held then raise exception 'ppm_retention'; end if;
     return jsonb_build_object('released',amt,'retained',held-amt,'due',target.remaining-held+amt,'document',target.id,'line',l.id);
   elsif k='credit' then
     if target.remaining<>target.amount or coalesce(length(btrim(b->>'reason')),0)<3 then raise exception 'ppm_locked'; end if;
     tax:=-(src.result->>'tax')::bigint; net:=-(src.result->>'net')::bigint; gross:=target.amount;
     doc:=jsonb_build_object('kind','credit','account',r->'revenue'); held:=-held;
   else
     tx:=ppm_positive(b->>'amount');
     gross:=round((taken+tx)*(src.result->>'quote')::numeric)-round(taken*(src.result->>'quote')::numeric);
     if gross<=0 or gross>target.remaining-held then raise exception 'ppm_retention'; end if;
     diff:=round(tx*quote)-gross;
     doc:=jsonb_build_object('kind','receipt','method','transfer','batch','PPM','account',r->'cash'); held:=0;
   end if;
 end if;
 ar:=public.finance_ar(c,'ar_save',jsonb_build_object('customer_id',cust.id,'customer_version',cust.version,'body',
   doc||jsonb_build_object('number',e.ref,'site',l.site,'day',e.day,'description',l.name,'amount',gross::text)));
 ar:=public.finance_ar(c,'ar_complete',ar);
 posted:=(ar->>'journal_id')::bigint;
 perform public.finance_workspace(c,'post',jsonb_build_object('id',posted,'version',1));
 if k<>'invoice' then
   perform public.finance_ar(c,'ar_apply',ar||jsonb_build_object('target',target.id,'target_version',target.version,'amount',gross::text));
 end if;
 if tax<>0 then j:=ppm_journal(e,cust.profile->>'unit',jsonb_build_array(op_line(r->'revenue',tax),op_line(r->'tax_account',-tax)));
 elsif diff<>0 then j:=ppm_journal(e,cust.profile->>'unit',jsonb_build_array(op_line(r->'cash',diff),
  op_line(case when diff>0 then r->'gain' else r->'loss' end,-diff))); end if;
 return jsonb_build_object('line',l.id,'policy',pol.id,'document',ar->'id','journal',posted,'adjustment',j,'net',net,
  'tax',tax,'gross',gross,'retained',held,'due',due,'release_on',e.day+(r->>'release_days')::int,
  'transaction',tx,'currency',curr,'ledger',base_,'quote',quote,'fx_version',fx.version,'difference',diff);
end $$;

create function agronova_private.ppm_ar_guard() returns trigger language plpgsql
 set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 if tg_table_name='ar_applications' then
   if exists(select from ppm_events i where i.company_id=new.company_id and i.kind='invoice'
      and (i.result->>'document')::bigint=new.target_id and not exists(select from ppm_events z where
       z.company_id=i.company_id and z.stage='approved' and z.kind in ('credit','collect')
       and z.result is null and z.body->>'original'=i.id::text)) then raise exception 'ppm_controlled'; end if;
 elsif new.kind='reversal' and exists(select from ppm_events x where company_id=new.company_id and kind='collect'
   and (result->>'document')::bigint=new.parent_id and not exists(select from ppm_events z where
     z.company_id=x.company_id and z.kind='reverse_receipt' and z.stage='approved' and z.result is null
     and z.body->>'original'=x.id::text)) then raise exception 'ppm_controlled'; end if;
 return new;
end $$;
create trigger ppm_ar_application before insert on ar_applications for each row execute function ppm_ar_guard();
create trigger ppm_ar_reversal before insert on ar_documents for each row execute function ppm_ar_guard();

alter function ppm_execute(ppm_events) rename to ppm_execute_cost;
create function agronova_private.ppm_execute(e ppm_events)
returns jsonb language plpgsql set search_path=pg_catalog,agronova_private,pg_temp as $$
begin
 case when e.kind='fund' then return ppm_fund(e);
 when e.kind='policy' then return ppm_policy(e);
 when e.kind in ('invoice','release','credit','collect') then return ppm_trade(e);
 else return ppm_execute_cost(e); end case;
end $$;
revoke all on function ppm_execute(ppm_events),ppm_policy(ppm_events),ppm_fund(ppm_events),ppm_limit(),
 ppm_target(uuid,contract_lines,date,text,bigint,bigint),ppm_ar_guard(),ppm_trade(ppm_events)
 from public,anon,authenticated,service_role;
commit;
