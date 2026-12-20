begin;

-- All currency amounts are minor units. Quantities and percentages stay numeric.
-- Each line carries one approved allocation into its obligation. Distinct lines
-- can point at one obligation without multiplying its value by the task count.
create table agronova_private.project_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, line_id uuid not null,
  version int not null, effective date not null, rule jsonb not null, opening jsonb not null default '[]',
  state text not null check(state in ('draft','approved')),
  created_by uuid not null, created_at timestamptz not null default now(),
  approved_by uuid, approved_at timestamptz,
  unique(company_id,id), unique(company_id,line_id,version),
  foreign key(company_id,line_id) references agronova_private.contract_lines(company_id,id)
);
create unique index project_effective_rule on agronova_private.project_rules(company_id,line_id,effective) where state='approved';

create table agronova_private.project_proposals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, line_id uuid not null,
  contract_id uuid not null, obligation_id uuid not null, rule_id uuid not null,
  path text not null check(path in ('billing','revenue')),
  kind text not null check(kind in ('invoice','settlement','recognition','asset','correction')),
  state text not null check(state in ('reserved','draft','completing','complete','cancelled','review','reviewed')),
  version int not null default 1, day date not null,
  business_key text not null, amount bigint not null check(amount>0),
  snapshot jsonb not null, created_by uuid not null,
  created_at timestamptz not null default clock_timestamp(), updated_at timestamptz not null default now(),
  unique(company_id,id),
  foreign key(company_id,line_id) references agronova_private.contract_lines(company_id,id),
  foreign key(company_id,rule_id) references agronova_private.project_rules(company_id,id)
);
create unique index project_entitlement on agronova_private.project_proposals(company_id,line_id,path,business_key)
  where state<>'cancelled';
create index project_proposal_register on agronova_private.project_proposals(company_id,project_id,line_id,state);
create table agronova_private.project_ar_sources(
  company_id uuid not null, proposal_id uuid not null, doc_id bigint not null,
  primary key(company_id,doc_id),
  foreign key(company_id,proposal_id) references agronova_private.project_proposals(company_id,id),
  foreign key(company_id,doc_id) references agronova_private.ar_documents(company_id,id)
);
create index project_proposal_sources on agronova_private.project_ar_sources(company_id,proposal_id);
create table agronova_private.project_finance_log (
  seq bigint generated always as identity primary key, company_id uuid not null, project_id uuid not null,
  actor uuid not null, action text not null, request_key text not null,
  params jsonb not null, result jsonb not null, created_at timestamptz not null default clock_timestamp(),
  unique(company_id,actor,request_key)
);
alter table agronova_private.project_rules enable row level security;
alter table agronova_private.project_proposals enable row level security;
alter table agronova_private.project_ar_sources enable row level security;
alter table agronova_private.project_finance_log enable row level security;
revoke all on agronova_private.project_rules,agronova_private.project_proposals,
  agronova_private.project_ar_sources,agronova_private.project_finance_log from public,anon,authenticated,service_role;

-- Group AR recognition by the original invoice, including manual recognition
-- entered in Receivables. A project execution link takes precedence.
create view agronova_private.project_ledger as
select p.company_id,p.project_id,p.line_id,p.obligation_id,p.contract_id,p.id proposal_id,
  d.id doc_id, d.parent_id, d.kind ar_kind, d.amount, d.body, (d.body->>'day')::date as day,
  d.journal_id, d.journal_status, d.remaining, d.deferred, j.document,
  case when d.kind='recognition' and p.kind='invoice' then 'recognition' else p.kind end as kind,
  case when d.kind='invoice' then d.amount else 0 end as billed,
  case when d.kind='recognition' or (d.kind='invoice' and p.kind='invoice' and not d.body ? 'deferred')
       then d.amount else 0 end as recognized
from agronova_private.project_proposals p
join agronova_private.project_ar_sources s on s.company_id=p.company_id and s.proposal_id=p.id
join agronova_private.ar_items d on d.company_id=s.company_id and
  (d.id=s.doc_id or (d.kind='recognition' and d.parent_id=s.doc_id and not exists(
   select from agronova_private.project_ar_sources explicit_link
   where explicit_link.company_id=d.company_id and explicit_link.doc_id=d.id)))
left join agronova_private.finance_journals j on j.company_id=d.company_id and j.id=d.journal_id;
revoke all on agronova_private.project_ledger from public,anon,authenticated,service_role;

-- Candidate matches are suggestions. Only the administrator's explicit
-- opening review can attach an old, whole, completed invoice to a line.
create function agronova_private.pf_opening(c uuid,l agronova_private.contract_lines)
returns jsonb language plpgsql stable set search_path='' as $$
declare cutoff date; old_ bool; documents jsonb:='[]'; reviewed bool;
begin
  select p.cutover,least(p.start_date,k.start_date)<p.cutover into cutoff,old_
    from agronova_private.projects p join public.contracts k on k.company_id=p.company_id and k.id=l.contract_id
    where p.company_id=c and p.id=l.project_id;
  select exists(select from agronova_private.project_rules where company_id=c and line_id=l.id and state='approved'
    and rule->>'revenue'<>'none') into reviewed;
  if not reviewed then
    select coalesce(jsonb_agg(jsonb_build_object('doc_id',d.id,'day',d.body->>'day','number',d.body->>'number',
      'amount',d.amount::text,'remaining',d.remaining::text,'deferred',d.deferred::text,
      'recognized',(d.amount-d.deferred)::text,'version',d.version) order by d.id),'[]')
    into documents from agronova_private.ar_items d where d.company_id=c and d.customer_id=l.customer_id
      and d.kind='invoice' and d.body->>'site'=l.site and (d.body->>'day')::date<cutoff and d.journal_id is not null
      and not exists(select from agronova_private.project_ar_sources s where s.company_id=c and s.doc_id=d.id);
  end if;
  return jsonb_build_object('line_id',l.id,'invoices',documents,
      'required',not reviewed and (old_ or jsonb_array_length(documents)>0));
end $$;

create function agronova_private.pf_check_opening(c uuid,l agronova_private.contract_lines,r jsonb)
returns jsonb language plpgsql stable set search_path='' as $$
declare review jsonb:=agronova_private.pf_opening(c,l); docs jsonb:=r->'openingDocs';
  link jsonb; selected jsonb:='[]'; total numeric:=0;
begin
  if r->>'revenue'='none' or review->>'required'='false' then
    if coalesce(r->'openingDocs','[]')<>'[]'::jsonb then raise exception 'pf_opening'; end if;
    return '[]';
  end if;
  if (jsonb_typeof(docs)='array' and length(btrim(r->>'openingReview')) between 1 and 200)
    is not true then raise exception 'pf_opening'; end if;
  for link in select x from jsonb_array_elements(review->'invoices') x where docs @> jsonb_build_array(x->'doc_id') loop
    selected:=selected||link;
    total:=total+(link->>'amount')::bigint;
    if r->>'revenue'='asset' or ((link->>'deferred')::bigint>0 and r->>'revenue'<>'deferred')
      then raise exception 'pf_opening'; end if;
  end loop;
  if jsonb_array_length(selected)<>jsonb_array_length(docs) or total>l.amount then raise exception 'pf_opening'; end if;
  return selected;
end $$;

create function agronova_private.pf_validate(c uuid, l agronova_private.contract_lines, r jsonb)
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
  if rev='asset' and current_setting('agronova.project_assets',true) is distinct from 'sandbox' then raise exception 'pf_asset'; end if;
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

-- One amount per actual event basis. Never use overall project progress.
create function agronova_private.pf_factor(basis text, facts jsonb, periods int, elapsed int)
returns numeric language sql immutable set search_path='' as $$
  select case basis
    when 'signed' then case when (facts->>'signed')::boolean then 1 else 0 end
    when 'execute' then (facts->>'executed_pct')::numeric/100
    when 'accept' then (facts->>'accepted_pct')::numeric/100
    when 'milestone' then case when facts->>'method'='milestone' then (facts->>'executed_pct')::numeric/100 else 0 end
    when 'period' then least(elapsed,periods)::numeric/periods
    else 0 end
$$;


create function agronova_private.pf_lines(dr jsonb,cr jsonb,amt bigint)
returns jsonb language sql immutable set search_path='' as $$
 select jsonb_build_array(
  jsonb_build_object('codes',dr,'dr',amt::text,'cr','0'),
  jsonb_build_object('codes',cr,'dr','0','cr',amt::text))
$$;

-- Read-only. The caller owns the company transaction lock for any write.
-- During conversion exclude only the proposal being converted.
create function agronova_private.pf_calculate(c uuid, l agronova_private.contract_lines,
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

create function agronova_private.pf_reserve(c uuid,l agronova_private.contract_lines,d date,actor uuid)
returns jsonb language plpgsql set search_path='' as $$
declare template agronova_private.project_rules; result jsonb; item jsonb; k text; key_ text; pid uuid;
begin
  select * into template from agronova_private.project_rules where company_id=c and line_id=l.id
    and state='approved' and effective<=d order by effective desc limit 1;
  result:=agronova_private.pf_calculate(c,l,d,template.rule);
  foreach k in array array['billing','revenue'] loop
    item:=result->k;
    if (item->>'amount')::bigint<=0 then continue; end if;
    key_:=concat_ws('/',item->>'kind',item->>'target',item->>'used',item->>'reserved',item->>'amount');
    insert into agronova_private.project_proposals(company_id,project_id,line_id,contract_id,obligation_id,
        rule_id,path,kind,state,day,business_key,amount,snapshot,created_by)
      values(c,l.project_id,l.id,l.contract_id,l.obligation_id,template.id,k,item->>'kind',
        case when item->>'kind'='correction' then 'review' else 'reserved' end,d,key_,(item->>'amount')::bigint,
        item||jsonb_build_object('rule_version',template.version,'currency',template.rule->>'currency'),actor)
      on conflict do nothing returning id into pid;
    if pid is null then
      select id into pid from agronova_private.project_proposals where company_id=c and line_id=l.id
        and path=k and business_key=key_ and state<>'cancelled';
    end if;
    result:=jsonb_set(result,array[k,'id'],to_jsonb(pid));
  end loop;
  return result;
end $$;

create function agronova_private.pf_event() returns trigger language plpgsql set search_path='' as $$
declare l agronova_private.contract_lines;
begin
  if new.line_id is not null and new.state='approved' and old.state<>'approved' and
    exists(select from agronova_private.project_rules where company_id=new.company_id
           and line_id=new.line_id and state='approved' and effective<=new.day) then
    select * into strict l from agronova_private.contract_lines where company_id=new.company_id and id=new.line_id;
    perform agronova_private.pf_reserve(new.company_id,l,new.day,new.approved_by);
  end if;
  return new;
end $$;
create trigger projects_finance_approval after update of state on agronova_private.progress_events
for each row execute function agronova_private.pf_event();


-- A linked invoice draft cannot be silently edited or completed from outside
-- the project lock. Completed AR applications and recognition remain unchanged.
create function agronova_private.pf_ar_guard() returns trigger language plpgsql set search_path='' as $$
begin
  if old.journal_id is null and exists(
    select from agronova_private.project_ar_sources s
    join agronova_private.project_proposals p on p.company_id=s.company_id and p.id=s.proposal_id
    where s.company_id=old.company_id and s.doc_id=old.id and p.state<>'completing')
    then raise exception 'pf_locked'; end if;
  return new;
end $$;
create trigger project_draft_guard before update on agronova_private.ar_documents
  for each row execute function agronova_private.pf_ar_guard();

-- Restrict the special settlement distribution to this linked, validated
-- transaction. Standard AR checks still control the document and its journal.
create function agronova_private.pf_settlement_guard() returns trigger language plpgsql set search_path='' as $$
declare p agronova_private.project_proposals; available bigint;
begin
  if new.document->>'source' is distinct from 'AR' then return new; end if;
  select pr.* into p from agronova_private.project_proposals pr
    join agronova_private.project_ar_sources s on s.company_id=pr.company_id and s.proposal_id=pr.id
    where pr.company_id=new.company_id and s.doc_id=(new.document->>'ar_document_id')::bigint and pr.kind='settlement';
  if not found then return new; end if;
  if tg_op='INSERT' then
    if p.state<>'completing' or p.amount::text is distinct from new.document#>>'{lines,1,cr}'
      then raise exception 'pf_locked'; end if;
    new.document:=jsonb_set(new.document,'{lines,1,codes}',p.snapshot#>'{lines,1,codes}');
  elsif new.status='final' then
    select coalesce(sum(case when kind='asset' and day<=p.day and document#>'{lines,0,codes}'=p.snapshot#>'{lines,1,codes}'
      then amount when kind='settlement' and document#>'{lines,1,codes}'=p.snapshot#>'{lines,1,codes}' then -amount else 0 end),0)
      into available from agronova_private.project_ledger
      where company_id=p.company_id and line_id=p.line_id and obligation_id=p.obligation_id and journal_status='final';
    if available<p.amount then raise exception 'pf_prerequisite'; end if;
  end if;
  return new;
end $$;
create trigger project_settlement_guard before insert or update on agronova_private.finance_journals
  for each row execute function agronova_private.pf_settlement_guard();

create function agronova_private.pf_proposal(p agronova_private.project_proposals)
returns jsonb language sql immutable set search_path='' as $$
  select p.snapshot||(to_jsonb(p)-'snapshot'-'business_key')||jsonb_build_object('amount',p.amount::text)
$$;

create function agronova_private.pf_convert(p agronova_private.project_proposals,
  l agronova_private.contract_lines, r jsonb, b jsonb, d date, complete_ boolean)
returns jsonb language plpgsql set search_path='' as $$
declare
  c uuid:=p.company_id; cust jsonb:=p.snapshot->'customer'; actor uuid:=auth.uid();
  body_ jsonb; ar jsonb; a jsonb; doc agronova_private.ar_documents; journal bigint;
  ids jsonb:='[]'; n int:=0; number_ text:=btrim(b->>'number'); note text:=btrim(b->>'description');
  splits jsonb:=p.snapshot->'allocations'; next_state text:='complete';
begin
  if complete_ then
    select x.* into strict doc from agronova_private.project_ar_sources s
      join agronova_private.ar_documents x on x.company_id=s.company_id and x.id=s.doc_id
      where s.company_id=c and s.proposal_id=p.id;
    if doc.amount<>p.amount or doc.journal_id is not null then raise exception 'pf_stale'; end if;
    update agronova_private.project_proposals set state='completing' where id=p.id;
    ar:=public.finance_ar(c,'ar_complete',jsonb_build_object('id',doc.id,'version',doc.version));
    ids:=jsonb_build_array(ar);
  else
    if (length(number_) between 1 and 60 and length(note) between 1 and 250) is not true then raise exception 'pf_reference'; end if;
    body_:=jsonb_build_object('day',d,'number',number_,'description',note,'amount',p.amount::text);
    if p.kind in ('invoice','settlement') then
      body_:=body_||jsonb_build_object('kind','invoice','site',l.site,'account',r->'revenueAccount',
          'due',d+(cust->>'terms')::int);
      if r->>'revenue' in ('deferred','none') then
        body_:=body_||jsonb_build_object('deferred',r->'deferredAccount','condition',r->>'policy');
      end if;
      ar:=public.finance_ar(c,'ar_save',jsonb_build_object('customer_id',l.customer_id,
        'customer_version',cust->'customer_version','body',body_));
      next_state:='draft';
    elsif p.kind='recognition' then
      if jsonb_array_length(splits)=0 or b->'allocations' is distinct from
        (select jsonb_agg(x-'number'-'available' order by ord) from jsonb_array_elements(splits) with ordinality s(x,ord))
        then raise exception 'pf_allocation'; end if;
      for a in select * from jsonb_array_elements(splits) loop
        n:=n+1;
        select * into strict doc from agronova_private.ar_documents where company_id=c
          and id=(a->>'doc_id')::bigint and customer_id=l.customer_id;
        ar:=public.finance_ar(c,'ar_recognize',jsonb_build_object('id',doc.id,'version',doc.version,
          'body',body_||jsonb_build_object('amount',a->>'amount','number',
            case when jsonb_array_length(splits)>1 then number_||'-'||n else number_ end)));
        ids:=ids||ar;
      end loop;
    elsif p.kind='asset' then
      -- Sandbox only. This AR recognition has no invoice and no receivable.
      -- Create the linked draft with the same guard and FK as ar_recognize.
      journal:=nextval(pg_get_serial_sequence('agronova_private.finance_journals','id'));
      insert into agronova_private.ar_documents(company_id,customer_id,customer_version,kind,body,amount,
        journal_id,created_by,updated_by)
        values(c,l.customer_id,(cust->>'customer_version')::int,'recognition',
          body_||jsonb_build_object('kind','recognition','site',l.site,'original',l.code),
          p.amount,journal,actor,actor) returning * into doc;
      insert into agronova_private.finance_journals(id,company_id,document,status,created_by,updated_by)
        overriding system value values(journal,c,jsonb_build_object(
          'source','AR','kind','recognition','ar_document_id',doc.id,'ar_number',number_,
          'party',cust->>'name','unit',cust->>'unit','day',d,'description',note,'ref','AR/'||number_,
          'lines',(select jsonb_agg(x||jsonb_build_object('note',note) order by ord)
                   from jsonb_array_elements(p.snapshot->'lines') with ordinality t(x,ord))),
          'draft',actor,actor);
      ar:=jsonb_build_object('id',doc.id,'version',doc.version,'journal_id',journal);
    else raise exception 'pf_locked'; end if;
    if p.kind<>'recognition' then ids:=ids||ar; end if;
    insert into agronova_private.project_ar_sources(company_id,proposal_id,doc_id)
      select c,p.id,(x->>'id')::bigint from jsonb_array_elements(ids) x;
  end if;
  update agronova_private.project_proposals set state=next_state,version=version+1,updated_at=clock_timestamp()
    where id=p.id returning * into p;
  return jsonb_build_object('id',p.id,'version',p.version,'state',p.state,'documents',ids);
end $$;


create function agronova_private.pf_load(c uuid,p uuid,d date)
returns jsonb language plpgsql set search_path='' as $$
declare l agronova_private.contract_lines; agg record; facts jsonb; r jsonb; calc jsonb; totals jsonb:='[]';
begin
  for l in select * from agronova_private.contract_lines where company_id=c and project_id=p order by code loop
    facts:=agronova_private.project_line_progress(c,l.id,d);
    select rule into r from agronova_private.project_rules
      where company_id=c and line_id=l.id and state='approved' and effective<=d order by effective desc limit 1;
    begin
      calc:=agronova_private.pf_calculate(c,l,d,r);
    exception when raise_exception then
      -- A retired combination must not make historical documents invisible.
      calc:=jsonb_build_object('issue',sqlerrm);
    end;
    select coalesce(sum(billed),0) billed, coalesce(sum(recognized),0) rev,
      coalesce(sum(billed) filter(where journal_status='final'),0) posted_billing,
      coalesce(sum(recognized) filter(where journal_status='final'),0) posted_revenue,
      coalesce(sum(case when ar_kind='invoice' then amount-coalesce((
        select sum(ap.amount) from agronova_private.ar_applications ap
        join agronova_private.ar_documents src on src.company_id=c and src.id=ap.source_id
        where ap.company_id=c and ap.target_id=doc_id and (src.body->>'day')::date<=d
          and not exists(select from agronova_private.ar_documents rev where rev.company_id=c
            and rev.parent_id=src.id and rev.kind='reversal' and (rev.body->>'day')::date<=d)
      ),0) else 0 end),0) receivable,
      coalesce(sum(case when ar_kind='invoice' and body ? 'deferred' then amount
        when kind='recognition' then -amount else 0 end),0) deferred,
      coalesce(sum(case kind when 'asset' then amount when 'settlement' then -amount else 0 end),0) asset
    into agg from agronova_private.project_ledger where company_id=c and line_id=l.id and day<=d and journal_id is not null;
    totals:=totals||jsonb_build_object('line_id',l.id,'contract_id',l.contract_id,'obligation_id',l.obligation_id,
      'amount',l.amount::text,'billing_due',calc#>>'{billing,target}','revenue_due',calc#>>'{revenue,target}',
      'billed',agg.billed::text,'recognized',agg.rev::text,'posted_billing',agg.posted_billing::text,
      'posted_revenue',agg.posted_revenue::text,'receivable',agg.receivable::text,
      'deferred',agg.deferred::text,'asset',agg.asset::text,'issue',calc->>'issue',
      'executed_pct',facts->'executed_pct','accepted_pct',facts->'accepted_pct','planned_pct',facts->'planned_pct');
  end loop;
  return jsonb_build_object('summary',totals,
    'opening',coalesce((select jsonb_agg(agronova_private.pf_opening(c,x))
      from agronova_private.contract_lines x where company_id=c and project_id=p),'[]'),
    'rules',coalesce((select jsonb_agg(to_jsonb(x) order by version desc) from agronova_private.project_rules x
      where company_id=c and project_id=p),'[]'),
    'events',coalesce((select jsonb_agg(to_jsonb(x) order by day desc) from agronova_private.progress_events x
      where company_id=c and project_id=p and state='approved' and day<=d),'[]'),
    'proposals',coalesce((select jsonb_agg(agronova_private.pf_proposal(x) order by created_at desc)
      from agronova_private.project_proposals x where company_id=c and project_id=p and day<=d),'[]'),
    'links',coalesce((select jsonb_agg(jsonb_build_object('proposal_id',proposal_id,'line_id',line_id,
      'doc_id',doc_id,'parent_id',parent_id,'body',body,'number',body->>'number','day',day,'kind',kind,
      'amount',amount::text,'journal_id',journal_id,'journal_status',journal_status,'lines',document->'lines',
      'ref',document->>'ref') order by day desc,doc_id desc)
      from agronova_private.project_ledger where company_id=c and project_id=p and day<=d),'[]'));
end $$;

create function public.projects_finance(p_company uuid,p_action text,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  c uuid:=p_company; a text:=p_action; b jsonb:=p_data; actor public.employees;
  pr agronova_private.projects; l agronova_private.contract_lines; r agronova_private.project_rules;
  item agronova_private.project_proposals; history agronova_private.project_finance_log;
  k text:=btrim(p_data->>'request_key'); res jsonb; ruleset jsonb; d date; latest date;
  current_ jsonb; j agronova_private.finance_journals; last_version int;
  opening_ jsonb; linked uuid; prior_ jsonb;
begin
  select * into actor from public.employees where company_id=c and user_id=auth.uid() and active and role in ('manager','admin');
  if not found then raise exception 'access_denied'; end if;
  if (jsonb_typeof(b)='object' and length(b::text)<=24000 and a in ('pf_load','pf_preview','pf_review',
    'pf_rule_save','pf_rule_approve','pf_evaluate','pf_execute','pf_cancel','pf_complete','pf_correct','pf_post'))
    is not true then raise exception 'pf_rule'; end if;
  perform pg_advisory_xact_lock(hashtextextended(c::text,119));
  select * into actor from public.employees where company_id=c and user_id=auth.uid()
    and active and role in ('manager','admin') for share;
  if not found then raise exception 'access_denied'; end if;
  select * into pr from agronova_private.projects where company_id=c and id=(b->>'project_id')::uuid;
  if not found then raise exception 'pf_scope'; end if;
  if a='pf_load' then
    if coalesce(b->>'period','')<>'' and b->>'period' !~ '^[12][0-9]{3}-(0[1-9]|1[0-2])$'
      then raise exception 'pf_period'; end if;
    d:=coalesce(((nullif(b->>'period','')||'-01')::date+interval '1 month -1 day')::date,
      greatest(current_date,(select max(day) from agronova_private.project_ledger where company_id=c and project_id=pr.id),
        (select max(day) from agronova_private.progress_events where company_id=c and project_id=pr.id and state='approved')));
    return agronova_private.pf_load(c,pr.id,d);
  end if;
  if actor.role<>'admin' and a in ('pf_rule_approve','pf_complete','pf_correct','pf_post')
    then raise exception 'access_denied'; end if;
  if a not in ('pf_preview','pf_review') then
    if coalesce(length(k),0) not between 1 and 150 then raise exception 'pf_key'; end if;
    select * into history from agronova_private.project_finance_log z where z.company_id=c and z.actor=actor.id and request_key=k;
    if found then
      if history.action<>a or history.params<>b then raise exception 'pf_key'; end if;
      return history.result;
    end if;
    if pr.state<>'active' and a not in ('pf_cancel','pf_correct','pf_rule_save') then raise exception 'pf_locked'; end if;
  end if;
  if a in ('pf_rule_save','pf_preview','pf_evaluate') then
    select * into l from agronova_private.contract_lines where company_id=c and project_id=pr.id and id=(b->>'line_id')::uuid;
    if not found then raise exception 'pf_scope'; end if;
    ruleset:=b->'rule';
    if a='pf_rule_save' then
      perform agronova_private.pf_validate(c,l,ruleset);
      select coalesce(max(version),0) into last_version from agronova_private.project_rules where company_id=c and line_id=l.id;
      opening_:=agronova_private.pf_check_opening(c,l,ruleset);
      insert into agronova_private.project_rules(company_id,project_id,line_id,version,effective,rule,state,created_by,opening)
        values(c,pr.id,l.id,last_version+1,(ruleset->>'effective')::date,ruleset,'draft',actor.id,opening_) returning * into r;
      res:=jsonb_build_object('id',r.id,'version',r.version,'state',r.state);
    else
      d:=(b->>'day')::date;
      if d is null or b->>'day' !~ '^[12][0-9]{3}-[0-9]{2}-[0-9]{2}$' then raise exception 'pf_date'; end if;
      if a='pf_preview' then
        if ruleset is null then
          select rule into ruleset from agronova_private.project_rules where company_id=c and line_id=l.id and
            state='approved' and effective<=d order by effective desc limit 1;
        end if;
        res:=agronova_private.pf_calculate(c,l,d,ruleset);
        if b ? 'rule' and (agronova_private.pf_opening(c,l)->>'required')::boolean then
          opening_:=agronova_private.pf_check_opening(c,l,ruleset);
          if opening_<>'[]'::jsonb then
            -- Never simulate a second invoice before opening links are approved.
            foreach k in array array['billing','revenue'] loop
              res:=jsonb_set(res,array[k],res->k||'{"amount":"0","reason":"policy_pending","lines":[]}'::jsonb);
            end loop;
          end if;
        end if;
        return res;
      end if;
      if d<pr.cutover then raise exception 'pf_cutover'; end if;
      if b ? 'preview' then
        select rule into ruleset from agronova_private.project_rules where company_id=c and line_id=l.id
          and state='approved' and effective<=d order by effective desc limit 1;
        if b->'preview' is distinct from agronova_private.pf_calculate(c,l,d,ruleset) then raise exception 'pf_stale'; end if;
      end if;
      res:=agronova_private.pf_reserve(c,l,d,actor.id);
    end if;
  elsif a='pf_rule_approve' then
    select * into r from agronova_private.project_rules where company_id=c and project_id=pr.id
      and id=(b->>'id')::uuid and version=(b->>'version')::int and state='draft';
    if not found then raise exception 'pf_stale'; end if;
    select * into strict l from agronova_private.contract_lines where company_id=c and id=r.line_id;
    perform agronova_private.pf_validate(c,l,r.rule);
    if exists(select from agronova_private.project_rules where company_id=c and line_id=l.id
       and state='approved' and (effective>=r.effective or version>=r.version))
       or exists(select from agronova_private.project_proposals where company_id=c and line_id=l.id
          and state in ('draft','complete') and day>=r.effective)
      then raise exception 'pf_overlap'; end if;
    if r.opening is distinct from agronova_private.pf_check_opening(c,l,r.rule) then raise exception 'pf_opening'; end if;
    -- A new template cannot strand an outstanding contract asset or
    -- reinterpret an invoice's outstanding deferral as immediate revenue.
    if exists(select from agronova_private.project_ledger g where g.company_id=c and g.line_id=l.id
        and g.deferred>0 and r.rule->>'revenue' not in ('deferred','none'))
      or exists(select from agronova_private.project_ledger g where g.company_id=c and g.line_id=l.id
        and g.kind in ('asset','settlement') and g.journal_id is not null
        group by case g.kind when 'asset' then g.document#>'{lines,0,codes}' else g.document#>'{lines,1,codes}' end
        having sum(case g.kind when 'asset' then g.amount else -g.amount end)>0
          and (r.rule->>'revenue'<>'asset' or
            (case g.kind when 'asset' then g.document#>'{lines,0,codes}' else g.document#>'{lines,1,codes}' end)
              is distinct from r.rule->'assetAccount'))
      then raise exception 'pf_policy'; end if;
    for prior_ in select * from jsonb_array_elements(r.opening) loop
      insert into agronova_private.project_proposals(company_id,project_id,line_id,contract_id,obligation_id,
        rule_id,path,kind,state,day,business_key,amount,snapshot,created_by)
        select c,l.project_id,l.id,l.contract_id,l.obligation_id,r.id,'billing','invoice','complete',
          (prior_->>'day')::date,'opening/'||(prior_->>'doc_id'),(prior_->>'amount')::bigint,
          jsonb_build_object('opening',true,'event_ids','[]'::jsonb,'lines',g.document->'lines',
            'reason','opening','review_note',r.rule->>'openingReview','rule_version',r.version,'used',prior_->>'amount',
            'target',prior_->>'amount','reserved','0','delta','0','currency',r.rule->>'currency'),actor.id
        from agronova_private.ar_documents orig join agronova_private.finance_journals g
          on g.company_id=c and g.id=orig.journal_id where orig.company_id=c and orig.id=(prior_->>'doc_id')::bigint
        returning id into strict linked;
      insert into agronova_private.project_ar_sources(company_id,proposal_id,doc_id)
        values(c,linked,(prior_->>'doc_id')::bigint);
    end loop;
    update agronova_private.project_rules set state='approved',approved_by=actor.id,approved_at=clock_timestamp()
      where id=r.id returning * into r;
    res:=jsonb_build_object('id',r.id,'version',r.version,'state',r.state);
  elsif a='pf_post' then
    select g.* into j from agronova_private.finance_journals g join agronova_private.project_ledger s
      on s.company_id=g.company_id and s.journal_id=g.id
      where g.company_id=c and s.project_id=pr.id and g.id=(b->>'journal_id')::bigint;
    if not found then raise exception 'pf_scope'; end if;
    res:=public.finance_workspace(c,'post',jsonb_build_object('id',j.id,'version',j.version));
  else
    select * into item from agronova_private.project_proposals where company_id=c and project_id=pr.id and id=(b->>'id')::uuid;
    if not found then raise exception 'pf_scope'; end if;
    if a<>'pf_review' and item.version is distinct from (b->>'version')::int then raise exception 'pf_stale'; end if;
    if a in ('pf_correct','pf_cancel') then
      if coalesce(length(btrim(b->>'reason')),0) not between 1 and 500 then raise exception 'pf_reference'; end if;
      if item.state<>(case when a='pf_cancel' then 'reserved' else 'review' end) then raise exception 'pf_locked'; end if;
      update agronova_private.project_proposals set state=case when a='pf_cancel' then 'cancelled' else 'reviewed' end,
        snapshot=snapshot||jsonb_build_object('reviewer',actor.id,'review_note',btrim(b->>'reason')),
        updated_at=clock_timestamp(),version=version+1 where id=item.id returning * into item;
      res:=jsonb_build_object('id',item.id,'version',item.version,'state',item.state);
    else
      if a='pf_execute' and item.kind<>'invoice' and actor.role<>'admin' then raise exception 'access_denied'; end if;
      if item.state<>(case when a='pf_complete' then 'draft' else 'reserved' end) then raise exception 'pf_locked'; end if;
      select * into strict l from agronova_private.contract_lines where company_id=c and id=item.line_id;
      d:=case when a='pf_review' then item.day when a='pf_complete' then
        (select day from agronova_private.project_ledger where company_id=c and proposal_id=item.id)
        else (b->>'day')::date end;
      if d is null or d<item.day or (a='pf_execute' and b->>'day' !~ '^[12][0-9]{3}-[0-9]{2}-[0-9]{2}$')
        then raise exception 'pf_date'; end if;
      select * into r from agronova_private.project_rules where company_id=c and line_id=l.id and state='approved'
        and effective<=d order by effective desc limit 1;
      if r.id is distinct from item.rule_id then raise exception 'pf_stale'; end if;
      select greatest(d,max(day)) into latest from agronova_private.progress_events
        where company_id=c and line_id=l.id and state='approved';
      current_:=agronova_private.pf_calculate(c,l,latest,r.rule,item.id)->item.path;
      if current_->>'kind'<>item.kind or (current_->>'amount')::bigint<item.amount
        or current_->'customer' is distinct from item.snapshot->'customer'
        or current_->'scale' is distinct from item.snapshot->'scale'
        or (item.kind='recognition' and exists(
          select from jsonb_array_elements(item.snapshot->'allocations') held
            where not exists(select from jsonb_array_elements(current_->'allocations') available
              where available->'doc_id'=held->'doc_id' and (available->>'amount')::bigint>=(held->>'amount')::bigint)))
        then raise exception 'pf_stale'; end if;
      if a='pf_review' then return agronova_private.pf_proposal(item); end if;
      res:=agronova_private.pf_convert(item,l,r.rule,b,d,a='pf_complete');
    end if;
  end if;
  insert into agronova_private.project_finance_log(company_id,project_id,actor,action,request_key,params,result)
    values(c,pr.id,actor.id,a,k,b,res);
  return res;
exception when invalid_datetime_format or datetime_field_overflow then raise exception 'pf_date';
  when invalid_text_representation or numeric_value_out_of_range then raise exception 'pf_rule';
end $$;

revoke all on function agronova_private.pf_validate(uuid,agronova_private.contract_lines,jsonb),
  agronova_private.pf_opening(uuid,agronova_private.contract_lines),
  agronova_private.pf_check_opening(uuid,agronova_private.contract_lines,jsonb),
  agronova_private.pf_factor(text,jsonb,int,int), agronova_private.pf_lines(jsonb,jsonb,bigint),
  agronova_private.pf_calculate(uuid,agronova_private.contract_lines,date,jsonb,uuid),
  agronova_private.pf_reserve(uuid,agronova_private.contract_lines,date,uuid),
  agronova_private.pf_event(),agronova_private.pf_ar_guard(),agronova_private.pf_settlement_guard(),
  agronova_private.pf_proposal(agronova_private.project_proposals),
  agronova_private.pf_convert(agronova_private.project_proposals,agronova_private.contract_lines,jsonb,jsonb,date,boolean),
  agronova_private.pf_load(uuid,uuid,date),public.projects_finance(uuid,text,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.projects_finance(uuid,text,jsonb) to authenticated;
commit;
