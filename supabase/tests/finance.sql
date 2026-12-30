-- Run in the disposable cluster from local.sh, after bootstrap.
begin;
\ir asset_purchase_fixture.sql
select set_config('agronova.test_company', (select id::text from public.companies where code='MAIN'), true);
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

create function pg_temp.activate_config(company uuid, input jsonb) returns void
language plpgsql as $$
declare
  token jsonb;
  revision int;
begin
  revision:=(public.finance_draft(company,'draft_load')->>'revision')::int;
  token:=jsonb_build_object('base',input->'version','draft',jsonb_build_object('sheets',input->'setup'));
  perform public.finance_draft(company,'draft_save',token||jsonb_build_object('revision',revision));
  perform public.finance_draft(company,'draft_approve',token||jsonb_build_object('revision',revision+1,'setup',input->'setup'));
  perform public.finance_draft(company,'draft_activate',(token-'draft')||jsonb_build_object('revision',revision+2));
end $$;

do $test$
declare
  company uuid := current_setting('agronova.test_company')::uuid;
  config jsonb := '{"ledger":{"name":"Test GL","currency":"EGP","start":1,"scale":2},"widths":[2,2,6,3,4,2,2],"units":{"BU1":["Main","01"]},"values":{"0":{"01":["Demo","LE1","Egypt","First St","Cairo","","001",""]},"1":{"01":["Sales",""]},"2":{"100000":["Cash","Asset"],"400000":["Revenue","Revenue"]},"3":{"010":["Operations",""]},"4":{"0000":["None",""]},"5":{"00":["None",""]},"6":{"00":["None",""]}}}';
  entry jsonb := '{
    "source":"GL","kind":"manual","ref":"A","description":"test",
    "unit":"BU1","day":"2028-01-31","party":"sample",
    "lines":[
      {"codes":["01","01","100000","010","0000","00","00"],"dr":"110","cr":"0","note":""},
      {"codes":["01","01","400000","010","0000","00","00"],"dr":"0","cr":"110","note":""}
    ]
  }';
  rows jsonb;
  draft jsonb;
  invalid jsonb;
  segment text;
  details jsonb;
  source text;
  kind text;
begin
  assert not has_function_privilege('anon','public.finance_workspace(uuid,text,jsonb)','execute');
  assert public.finance_workspace(company,'load')->>'version'='0';
  assert not has_function_privilege('anon','public.finance_periods(uuid,text,jsonb)','execute');
  begin
    perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-03"}');
    raise exception 'opened without ledger';
  exception when raise_exception then assert sqlerrm='missing_setup'; end;
  begin
    perform public.finance_periods(gen_random_uuid(),'period_list');
    raise exception 'cross-company period read';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_workspace(gen_random_uuid(),'load');
    raise exception 'cross-company read accepted';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  config := config || '{"hierarchy":{}}'::jsonb;
  for segment,details in select * from jsonb_each(config->'values') loop
    config := jsonb_set(config,array['hierarchy',segment], (
      select jsonb_object_agg(k,jsonb_build_object('type','Detail','parent','',
        'name',v->>0,'account',case when segment='2' then v->>1 else '' end))
      from jsonb_each(details) d(k,v)
    ));
  end loop;
  assert not has_function_privilege('anon','public.finance_draft(uuid,text,jsonb)','execute');
  begin
    perform public.finance_draft(gen_random_uuid(),'draft_load');
    raise exception 'cross-company draft read accepted';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_workspace(company,'setup',jsonb_build_object('version',0,'setup',config));
    raise exception 'bypassed approval';
  exception when raise_exception then assert sqlerrm='approval_required'; end;
  perform public.finance_draft(company,'draft_save','{"base":0,"revision":0,"draft":{"name":"sample"}}');
  assert public.finance_draft(company,'draft_load')#>>'{draft,name}'='sample';
  begin
    perform public.finance_draft(company,'draft_activate','{"base":0,"revision":1}');
    raise exception 'activated unapproved draft';
  exception when raise_exception then assert sqlerrm='approval_required'; end;
  begin
    perform public.finance_draft(company,'draft_approve','{"base":0,"revision":1,"draft":{"name":"changed"}}');
    raise exception 'approved modified draft';
  exception when raise_exception then assert sqlerrm='stale'; end;
  perform public.finance_draft(company,'draft_approve',jsonb_build_object('base',0,'revision',1,
    'draft','{"name":"sample"}'::jsonb,'setup',config));
  assert public.finance_workspace(company,'load')->>'version'='0';
  begin
    perform public.finance_draft(company,'draft_activate','{"base":0,"revision":2,"setup":{}}');
    raise exception 'activated client-supplied setup';
  exception when raise_exception then assert sqlerrm='approval_required'; end;
  perform public.finance_draft(company,'draft_save','{"base":0,"revision":2,"draft":{}}');
  assert public.finance_draft(company,'draft_load')->>'state'='draft';
  begin
    perform public.finance_draft(company,'draft_activate','{"base":0,"revision":2}');
    raise exception 'activated stale approval';
  exception when raise_exception then assert sqlerrm='stale'; end;
  perform pg_temp.activate_config(company,jsonb_build_object('version',0,'setup',config));
  assert public.finance_workspace(company,'load')->'setup'=config;
  begin
    perform pg_temp.activate_config(company,jsonb_build_object('version',1,'setup',
        jsonb_set(config,'{ledger,currency}','"EUR"')));
    raise exception 'ledger currency changed';
  exception when raise_exception then assert sqlerrm='setup_locked'; end;
  -- Add the first parent to an existing flat detail.
  config := jsonb_set(config,'{values,2,210101}','["Suppliers","Liability"]');
  config := jsonb_set(config,'{hierarchy,2,210101}',
    '{"name":"Suppliers","account":"Liability","type":"Detail","parent":""}');
  config := jsonb_set(config,'{hierarchy,2,100000,parent}','"110000"');
  config := jsonb_set(config,'{hierarchy,2,110000}',
    '{"name":"Current assets","account":"Asset","type":"Parent","parent":"120000"}');
  config := jsonb_set(config,'{hierarchy,2,120000}',
    '{"name":"Assets","account":"Asset","type":"Parent","parent":""}');
  config := jsonb_set(config,'{hierarchy,1,90}',
    '{"name":"All business lines","account":"","type":"Parent","parent":""}');
  config := jsonb_set(config,'{hierarchy,1,01,parent}','"90"');
  for invalid in values
    (jsonb_set(config,'{hierarchy,2,120000,parent}','"110000"')),
    (jsonb_set(config,'{hierarchy,2,110000,account}','"Liability"')),
    (jsonb_set(config,'{hierarchy,2,100000,parent}','"400000"')),
    (jsonb_set(config,'{hierarchy,2,100000,parent}','"900000"')),
    (jsonb_set(config,'{hierarchy,2,100000,type}','"Parent"')),
    (jsonb_set(config,'{values,2,110000}','["Current assets","Asset"]')),
    (jsonb_set(config,'{hierarchy,0,01,parent}','"90"'))
  loop
    begin
      perform pg_temp.activate_config(company,jsonb_build_object('version',1,'setup',invalid));
      raise exception 'accepted invalid hierarchy';
    exception when raise_exception then
      if invalid#>>'{hierarchy,2,100000,type}' = 'Parent' then
        assert sqlerrm='setup_locked',sqlerrm;
      else assert sqlerrm='invalid_hierarchy',sqlerrm; end if;
    end;
  end loop;
  perform pg_temp.activate_config(company,jsonb_build_object('version',1,'setup',config));
  begin
    perform pg_temp.activate_config(company, jsonb_build_object('version',2,'setup',config-'hierarchy'));
    raise exception 'removed hierarchy';
  exception when raise_exception then assert sqlerrm='invalid_hierarchy'; end;
  begin
    perform pg_temp.activate_config(company,jsonb_build_object('version',2,
      'setup',jsonb_set(config,'{hierarchy,2,100000,parent}','"120000"')));
    raise exception 'changed existing parent';
  exception when raise_exception then assert sqlerrm='setup_locked'; end;
  assert public.finance_draft(company,'draft_load')->>'has_journals'='false';
  invalid:=config #- '{values,2,210101}' #- '{hierarchy,2,210101}';
  perform pg_temp.activate_config(company,jsonb_build_object('version',2,'setup',invalid));
  assert public.finance_workspace(company,'load')#>'{setup,values,2,210101}' is null;
  perform pg_temp.activate_config(company,jsonb_build_object('version',3,'setup',config));
  for source,kind in values('GL','manual'),('GL','recurring'),('AR','invoice'),('AP','bill'),('FA','acquisition'),('CM','transfer') loop
    begin
      perform public.finance_workspace(company,'save',jsonb_build_object('document',
        jsonb_set(entry,'{lines,0,codes,2}','"110000"')||jsonb_build_object('source',source,'kind',kind),
        'count',case when kind='recurring' then 2 else 1 end));
      raise exception 'parent accepted in draft';
    exception when raise_exception then assert sqlerrm='unknown_segment'; end;
    if kind <> 'recurring' then
      begin
        perform public.finance_workspace(company,'save',jsonb_build_object('final',true,'document',
          jsonb_set(entry,'{lines,0,codes,2}','"120000"')||jsonb_build_object('source',source,'kind',kind)));
        raise exception 'top-level natural account accepted for final posting';
      exception when raise_exception then assert sqlerrm='unknown_segment'; end;
      begin
        perform public.finance_workspace(company,'save',jsonb_build_object('final',true,'document',
          jsonb_set(entry,'{lines,0,codes,2}','"110000"')||jsonb_build_object('source',source,'kind',kind)));
        raise exception 'second-level natural account accepted for final posting';
      exception when raise_exception then assert sqlerrm='unknown_segment'; end;
      begin
        perform public.finance_workspace(company,'save',jsonb_build_object('final',true,'document',
          jsonb_set(entry,'{lines,0,codes,1}','"90"')||jsonb_build_object('source',source,'kind',kind)));
        raise exception 'parent accepted in posted journal';
      exception when raise_exception then assert sqlerrm='unknown_segment'; end;
    end if;
  end loop;
  begin
    perform public.finance_workspace(company,'save',jsonb_build_object('document',
        jsonb_set(entry,'{lines,0,dr}','"109"')));
    raise exception 'unbalanced journal accepted';
  exception when raise_exception then assert sqlerrm='unbalanced'; end;
  begin
    perform public.finance_workspace(company,'save',jsonb_build_object('document',
        jsonb_set(entry,'{lines,1,codes,3}','"900"')));
    raise exception 'unknown cost center accepted';
  exception when raise_exception then assert sqlerrm='unknown_segment'; end;
  for source,kind in values('GL','manual'),('AR','invoice'),('AP','bill'),('FA','acquisition'),('CM','transfer') loop
    begin
      perform public.finance_workspace(company,'save',jsonb_build_object('final',true,'document',
        entry||jsonb_build_object('source',source,'kind',kind)));
      raise exception 'posted into unopened period';
    exception when raise_exception then assert sqlerrm='period_closed',sqlerrm; end;
    perform public.finance_workspace(company,'save',jsonb_build_object('document',
      entry||jsonb_build_object('source',source,'kind',kind)));
  end loop;
  begin
    perform public.finance_workspace(company,'save',jsonb_build_object('document',entry));
    raise exception 'duplicate reference accepted';
  exception when raise_exception then assert sqlerrm='duplicate_reference'; end;
  perform public.finance_workspace(company,'save',jsonb_build_object('count',3,'months',1,
    'document',entry||'{"kind":"recurring","ref":"R","batch":"Monthly rent","category":"Rent","completed":false}'::jsonb));
  rows:=public.finance_workspace(company,'list');
  assert jsonb_array_length(rows)=8;
  assert rows#>>'{0,document,day}'='2028-03-31';
  assert rows#>>'{1,document,day}'='2028-02-29';
  assert rows#>>'{2,document,day}'='2028-01-31';
  draft:=rows->0;
  assert draft->>'status'='draft';
  assert draft#>>'{document,ref}'='R/3';
  assert rows#>>'{1,document,batch}'='Monthly rent';
  begin
    perform public.finance_workspace(company,'save',jsonb_set(draft,'{document,day}','"2028-03-15"'));
    raise exception 'changed recurring date';
  exception when raise_exception then assert sqlerrm='invalid_schedule'; end;
  begin
    perform public.finance_workspace(company,'save',jsonb_set(draft,'{document,ref}','"R/7"'));
    raise exception 'changed recurring reference';
  exception when raise_exception then assert sqlerrm='invalid_schedule'; end;
  perform public.finance_workspace(company,'save',jsonb_set(draft,'{document,completed}','true'));
  rows:=public.finance_workspace(company,'list');
  assert jsonb_array_length(rows)=8 and rows#>>'{0,status}'='draft';
  assert rows#>>'{0,document,completed}'='true' and rows#>>'{1,document,completed}'='false';
  assert rows#>>'{0,document,series}'=rows#>>'{1,document,series}';
  assert rows#>>'{0,document,occurrence}'='3' and rows#>>'{0,document,months}'='1';
  begin
    perform public.finance_workspace(company,'post',draft);
    raise exception 'posted outdated version';
  exception when raise_exception then assert sqlerrm='stale'; end;
  begin
    perform public.finance_workspace(company,'post',draft||'{"version":2}'::jsonb);
    raise exception 'posted recurring into unopened period';
  exception when raise_exception then assert sqlerrm='period_closed'; end;
  begin
    perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-13"}');
    raise exception 'invalid month';
  exception when raise_exception then assert sqlerrm='invalid_period'; end;
  assert public.finance_periods(company,'period_list')='[]'::jsonb;
  for invalid in values ('{"month":"2028-03"}'::jsonb),
    ('{"month":"2028-03","module":"ALL"}'::jsonb), ('{"month":"2028-03","module":null}'::jsonb)
  loop
    begin
      perform public.finance_periods(company,'period_open',invalid);
      raise exception 'missing or invalid module accepted';
    exception when raise_exception then assert sqlerrm='invalid_module',sqlerrm; end;
  end loop;
  begin
    perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-03"}');
    raise exception 'first period opened without explicit selection';
  exception when raise_exception then assert sqlerrm='first_required',sqlerrm; end;
  perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-03","first":true}');
  assert public.finance_periods(company,'period_list')#>>'{0,first}'='true';
  begin
    perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-04","first":true}');
    raise exception 'second first period';
  exception when raise_exception then assert sqlerrm='first_exists',sqlerrm; end;
  begin
    perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-02"}');
    raise exception 'earlier month accepted';
  exception when raise_exception then assert sqlerrm='before_first',sqlerrm; end;
  assert public.finance_draft(company,'draft_load')->>'has_journals'='true';
  begin
    perform pg_temp.activate_config(company,jsonb_build_object('version',4,'setup',
      config #- '{values,2,210101}' #- '{hierarchy,2,210101}'));
    raise exception 'removed unused value after a draft';
  exception when raise_exception then assert sqlerrm='deletion_locked',sqlerrm; end;
  perform pg_temp.activate_config(company,jsonb_build_object('version',4,'setup',config||'{"disabled":{"3:010":true}}'::jsonb));
  begin
    perform public.finance_workspace(company,'post',draft||'{"version":2}'::jsonb);
    raise exception 'posted disabled code';
  exception when raise_exception then assert sqlerrm='disabled_segment',sqlerrm; end;
  begin
    perform public.finance_workspace(company,'save',jsonb_build_object('document',entry||'{"ref":"OFF","source":"AP","kind":"bill"}'::jsonb));
    raise exception 'saved a disabled code';
  exception when raise_exception then assert sqlerrm='disabled_segment',sqlerrm; end;
  assert jsonb_array_length(public.finance_workspace(company,'list'))=8;
  perform pg_temp.activate_config(company,jsonb_build_object('version',5,'setup',config));
  assert public.finance_periods(company,'period_list')#>>'{0,month}'='2028-03';
  begin
    perform public.finance_periods(company,'period_open','{"module":"GL","month":"2028-03"}');
    raise exception 'duplicate period';
  exception when raise_exception then assert sqlerrm='already_open'; end;
  perform public.finance_workspace(company,'post',draft||'{"version":2}'::jsonb);
  draft:=public.finance_workspace(company,'list')->0;
  assert draft->>'status'='final' and draft->>'posted_at' is not null;
  begin
    perform public.finance_workspace(company,'post',public.finance_workspace(company,'list')->1);
    raise exception 'opening March also opened February';
  exception when raise_exception then assert sqlerrm='period_closed'; end;
  perform public.finance_workspace(company,'save',jsonb_build_object('final',true,
    'document',entry||'{"day":"2028-03-01","ref":"GL3","batch":"March","completed":true}'::jsonb));
  assert public.finance_workspace(company,'list')#>>'{0,document,batch}'='March';
  -- Edit labels through the normal approval route with posted and draft
  -- journals present, then return to revision 6 for the remaining cases.
  declare
    renamed jsonb:=config;
    journals jsonb:=public.finance_workspace(company,'list');
    seg text; code_ text; label_ jsonb;
  begin
    for seg,code_ in values ('0','01'),('1','01'),('2','100000'),('2','110000'),
      ('3','010'),('4','0000'),('5','00'),('6','00') loop
      label_:=to_jsonb('وصف جديد '||code_);
      renamed:=jsonb_set(renamed,array['hierarchy',seg,code_,'name'],label_);
      if seg<>'0' and code_<>'110000' then
        renamed:=jsonb_set(renamed,array['values',seg,code_,'0'],label_);
      end if;
    end loop;
    for invalid in select * from (values
      (jsonb_set(renamed,'{hierarchy,2,110000,name}','"  "')),
      (jsonb_set(renamed,'{values,2,100000,0}','"Other"')),
      (jsonb_set(renamed,'{values,2,100000,1}','"Expense"')),
      (jsonb_set(renamed,'{hierarchy,2,100000,parent}','"120000"')),
      (jsonb_set(renamed,'{units,BU1,0}','"Renamed unit"')),
      (jsonb_set(renamed,'{values,0,01,0}','"Renamed legal entity"'))
    ) t(sample) loop
      begin
        perform pg_temp.activate_config(company,jsonb_build_object('version',6,'setup',invalid));
        raise exception 'unexpected change during description edit';
      exception when raise_exception then assert sqlerrm in ('setup_locked','invalid_hierarchy'),sqlerrm; end;
    end loop;
    perform pg_temp.activate_config(company,jsonb_build_object('version',6,'setup',renamed));
    assert public.finance_workspace(company,'load')->'setup'=renamed;
    assert public.finance_workspace(company,'list')=journals;
    raise exception 'undo description fixture';
  exception when raise_exception then
    if sqlerrm<>'undo description fixture' then raise; end if;
  end;
  -- GL March alone cannot authorize any subledger. Opening subledger
  -- January must not enable GL (or the next subledger in this loop).
  for source,kind in values ('AR','invoice'),('AP','bill'),('FA','acquisition'),('CM','transfer') loop
    assert public.finance_periods(company,'period_list',jsonb_build_object('module',source))='[]'::jsonb;
    begin
      perform public.finance_workspace(company,'save',jsonb_build_object('final',true,'document',
        entry||jsonb_build_object('source',source,'kind',kind,'ref','MARCH','day','2028-03-02')));
      raise exception 'GL opened a subledger';
    exception when raise_exception then assert sqlerrm='period_closed',sqlerrm; end;
    select item into invalid from jsonb_array_elements(public.finance_workspace(company,'list')) item
      where item#>>'{document,source}'=source;
    begin
      perform public.finance_workspace(company,'post',invalid);
      raise exception 'another module allowed posting a subledger draft';
    exception when raise_exception then assert sqlerrm='period_closed',sqlerrm; end;
    rows:=public.finance_periods(company,'period_open',jsonb_build_object('module',source,'month','2028-01','first',true));
    assert jsonb_array_length(rows)=1 and rows#>>'{0,module}'=source and rows#>>'{0,month}'='2028-01';
    perform public.finance_workspace(company,'post',invalid);
  end loop;
  assert jsonb_array_length(public.finance_periods(company,'period_overview'))=5;
  assert jsonb_array_length(public.finance_periods(company,'period_list','{"module":"GL"}'))=1;
  begin
    perform public.finance_workspace(company,'save',jsonb_build_object('final',true,
      'document',entry||'{"ref":"GL-JAN"}'::jsonb));
    raise exception 'subledger opened a GL period';
  exception when raise_exception then assert sqlerrm='period_closed',sqlerrm; end;
  begin
    perform public.finance_workspace(company,'save',draft);
    raise exception 'changed a final journal';
  exception when raise_exception then assert sqlerrm='stale'; end;
  invalid:=entry||'{"kind":"opening","ref":"OPEN1","source":"AP","day":"2028-01-01"}'::jsonb;
  begin
    perform public.finance_periods(company,'period_import',jsonb_build_object('module','AP','month','2028-01','entries',jsonb_build_array(invalid,invalid)));
    raise exception 'duplicate opening';
  exception when raise_exception then assert sqlerrm='duplicate_reference',sqlerrm; end;
  begin
    perform public.finance_periods(company,'period_import',jsonb_build_object('module','GL','month','2028-01','entries',jsonb_build_array(invalid)));
    raise exception 'wrong ledger';
  exception when raise_exception then assert sqlerrm='opening_month',sqlerrm; end;
  perform public.finance_periods(company,'period_import',jsonb_build_object('module','AP','month','2028-01','entries',jsonb_build_array(invalid)));
  assert public.finance_workspace(company,'list')#>>'{0,status}'='draft';
  assert public.finance_workspace(company,'list')#>>'{0,document,kind}'='opening';
  perform public.finance_workspace(company,'post',public.finance_workspace(company,'list')->0);
end $test$;

do $ap$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  p jsonb:='{"code":"V001","name":"Test","sites":[{"name":"Main","address":"HQ"}],
    "active":true,"taxId":"","phone":"","email":"","bank":"","terms":30,"method":"transfer","liability":"210101"}';
  b jsonb:='{"number":"INV-1","invoiceDay":"2028-02-02","day":"2028-02-02","due":"2028-03-03",
     "description":"Goods","unit":"BU1","site":"Main","total":"1101","taxAccount":"100000",
     "lines":[{"codes":["01","01","100000","010","0000","00","00"],"net":"1001","rate":1000,"note":"Goods"}]}';
  s jsonb; i jsonb; req jsonb; j jsonb; orig int;
begin
  assert not has_function_privilege('anon','public.finance_ap(uuid,text,jsonb)','execute');
  begin
    perform public.finance_ap(gen_random_uuid(),'ap_suppliers');
    raise exception 'foreign supplier list';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_ap(c,'ap_supplier_save',jsonb_build_object('body',p||'{"liability":"110000"}'::jsonb));
    raise exception 'non-liability account';
  exception when raise_exception then assert sqlerrm='invalid_supplier',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_supplier_save',jsonb_build_object('body',
      p||'{"sites":[{"name":"Main","address":""},{"name":" main ","address":"Other"}]}'::jsonb));
    raise exception 'site names must be unique per supplier';
  exception when raise_exception then assert sqlerrm='invalid_site',sqlerrm; end;
  s:=public.finance_ap(c,'ap_supplier_save',jsonb_build_object('body',p));
  assert public.finance_ap(c,'ap_suppliers')#>>'{0,profile,code}'='V001';
  begin
    perform public.finance_ap(c,'ap_supplier_save',jsonb_build_object('body',p||'{"code":"v001"}'::jsonb));
    raise exception 'duplicate supplier';
  exception when raise_exception then assert sqlerrm='duplicate_supplier',sqlerrm; end;
  req:=jsonb_build_object('body',b,'supplier_id',s->'id','supplier_version',s->'version');
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(req,'{body,total}','"1000"'));
    raise exception 'wrong invoice total';
  exception when raise_exception then assert sqlerrm='invoice_total',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(req,'{body,lines,0,codes,2}','"110000"'));
    raise exception 'parent invoice account';
  exception when raise_exception then assert sqlerrm='unknown_segment',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(req,'{body,due}','"2028-02-01"'));
    raise exception 'invoice due date precedes invoice';
  exception when raise_exception then assert sqlerrm='invalid_invoice_date',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(req,'{body,taxAccount}','""'));
    raise exception 'tax without a detail account';
  exception when raise_exception then assert sqlerrm='invalid_tax',sqlerrm; end;
  i:=public.finance_ap(c,'ap_invoice_save',req);
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(req,'{body,number}','"inv-1"'));
    raise exception 'duplicate invoice';
  exception when raise_exception then assert sqlerrm='duplicate_invoice',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_approve',i);
    raise exception 'approved before submission';
  exception when raise_exception then assert sqlerrm='invoice_locked',sqlerrm; end;
  orig:=jsonb_array_length(public.finance_workspace(c,'list'));
  i:=public.finance_ap(c,'ap_submit',i);
  -- A site or payment change must be reviewed on the draft before approval.
  s:=public.finance_ap(c,'ap_supplier_save',s||jsonb_build_object('body',p||'{"method":"cheque"}'::jsonb));
  begin
    perform public.finance_ap(c,'ap_approve',i);
    raise exception 'approval after supplier change';
  exception when raise_exception then assert sqlerrm='supplier_changed',sqlerrm; end;
  i:=public.finance_ap(c,'ap_return',i);
  begin
    perform public.finance_ap(c,'ap_invoice_save',req||i);
    raise exception 'stale supplier version';
  exception when raise_exception then assert sqlerrm='supplier_changed',sqlerrm; end;
  req:=req||jsonb_build_object('supplier_version',s->'version');
  i:=public.finance_ap(c,'ap_invoice_save',req||i);
  i:=public.finance_ap(c,'ap_submit',i);
  assert jsonb_array_length(public.finance_workspace(c,'list'))=orig;
  i:=public.finance_ap(c,'ap_approve',i);
  assert public.finance_ap(c,'ap_invoices')#>>'{0,journal_status}'='draft';
  declare
    args jsonb:='{"source":"AP","ledger":"Test GL","category":"bill","end":"2028-02-29","unit":"",
      "mode":"draft","events":"new","report":"detail","identifiers":true,"transfer":true,"post":false,
      "batch":"INVTEST","from_batch":"","notes":"","notify":false}';
    preview jsonb;
  begin
    preview:=public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',args));
    assert preview->>'count'='1' and preview#>>'{rows,0,invoice}'='INV-1',preview;
    perform public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',args,'expected',preview->'expected'));
    assert public.finance_ap_gl(c,'list')#>>'{0,gl_batch}'='INVTEST';
  end;
  j:=public.finance_workspace(c,'list')->0;
  assert j->>'id'=i->>'journal_id' and j#>>'{document,lines,1,dr}'='100';
  assert j#>>'{document,lines,2,cr}'='1101' and j#>>'{document,lines,2,codes,2}'='210101';
  begin
    perform public.finance_ap(c,'ap_approve',i);
    raise exception 'approved twice';
  exception when raise_exception then assert sqlerrm='invoice_locked',sqlerrm; end;
  begin
    perform public.finance_workspace(c,'save',jsonb_set(j,'{document,description}','"changed"'));
    raise exception 'changed approved invoice journal';
  exception when raise_exception then assert sqlerrm='linked_invoice',sqlerrm; end;
  begin
    perform public.finance_workspace(c,'post',j);
    raise exception 'posted before AP period opened';
  exception when raise_exception then assert sqlerrm='period_closed',sqlerrm; end;
  perform public.finance_periods(c,'period_open','{"module":"AP","month":"2028-02"}');
  perform public.finance_workspace(c,'post',j);
  assert public.finance_ap(c,'ap_invoices')#>>'{0,journal_status}'='final';
  assert public.finance_ap_gl(c,'list')#>>'{0,gl_batch}'='INVTEST';
  -- The original liability remains readable on the approved invoice. Disabling
  -- it prevents new supplier assignments and new invoices until re-enabled.
  j:=public.finance_workspace(c,'load');
  perform pg_temp.activate_config(c,j||jsonb_build_object('setup',(j->'setup')||'{"disabled":{"2:210101":true}}'::jsonb));
  assert public.finance_ap(c,'ap_invoices')#>>'{0,accounting,lines,2,codes,2}'='210101';
  begin
    perform public.finance_ap(c,'ap_supplier_save',jsonb_build_object('body',p||'{"code":"V002"}'::jsonb));
    raise exception 'assigned disabled supplier liability';
  exception when raise_exception then assert sqlerrm='disabled_segment',sqlerrm; end;
  begin
    perform public.finance_ap(c,'ap_invoice_save',jsonb_set(req,'{body,number}','"INV-2"'));
    raise exception 'new invoice using disabled supplier account';
  exception when raise_exception then assert sqlerrm='disabled_segment',sqlerrm; end;
  assert public.finance_ap(c,'ap_invoices',jsonb_build_object('before',i->'id'))='[]'::jsonb;
  assert jsonb_array_length(public.finance_workspace(c,'list'))=orig+1;
end $ap$;

do $bulk$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  doc jsonb; v jsonb; done jsonb; d jsonb; original int;
  p jsonb:='{"source":"AP","ledger":"Test GL","category":"payment","end":"2028-01-31","unit":"BU1",
    "mode":"draft","events":"all","report":"detail","identifiers":true,"transfer":true,"post":false,
    "batch":"TEST-AP","from_batch":"","notes":"Bulk test","notify":true}';
begin
  assert not has_function_privilege('anon','public.finance_ap_gl(uuid,text,jsonb)','execute');
  begin
    perform public.finance_ap_gl(gen_random_uuid(),'ap_gl_preview',jsonb_build_object('parameters',p));
    raise exception 'wrong company';
  exception when raise_exception then assert sqlerrm='access_denied',sqlerrm; end;
  begin
    perform public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p||'{"source":"AR"}'::jsonb));
    raise exception 'wrong source';
  exception when raise_exception then assert sqlerrm='invalid_ap_request',sqlerrm; end;
  select x->'document' into doc from jsonb_array_elements(public.finance_workspace(c,'list')) x
    where x#>>'{document,source}'='GL' and x#>>'{document,ref}'='A';
  doc:=doc||'{"source":"AP","kind":"payment","ref":"BULK1","day":"2028-01-01"}'::jsonb;
  perform public.finance_workspace(c,'save',jsonb_build_object('document',doc));
  perform public.finance_workspace(c,'save',jsonb_build_object('document',doc||'{"kind":"credit","ref":"CREDIT1"}'::jsonb));
  perform public.finance_workspace(c,'save',jsonb_build_object('document',doc||'{"ref":"LATER","day":"2028-03-15"}'::jsonb));
  v:=public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p));
  assert v->>'count'='1' and v#>>'{rows,0,ref}'='BULK1',v;
  perform public.finance_workspace(c,'save',jsonb_build_object('document',doc||'{"ref":"BULK2"}'::jsonb));
  begin
    perform public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',p,'expected',v->'expected'));
    raise exception 'included a journal outside the reviewed set';
  exception when raise_exception then assert sqlerrm='ap_preview_changed',sqlerrm; end;
  original:=jsonb_array_length(public.finance_workspace(c,'list'));
  v:=public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p));
  assert v->>'count'='2' and v->>'amount'='220' and v#>>'{rows,0,party}'='sample',v;
  done:=public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',p,'expected',v->'expected'));
  assert done->>'batch'='TEST-AP' and done->>'count'='2',done;
  assert public.finance_ap_gl(c,'list')#>>'{0,gl_batch}'='TEST-AP';
  assert public.finance_ap_gl(c,'list')#>>'{0,status}'='draft';
  assert public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p))->>'count'='0';
  assert public.finance_ap_gl(c,'ap_gl_report',jsonb_build_object('id',done->'request_id'))#>>'{parameters,notes}'='Bulk test';
  assert public.finance_ap_gl(c,'ap_gl_history')#>>'{0,batch}'='TEST-AP';

  p:=p||'{"mode":"final","post":true,"end":"2028-03-31","identifiers":false,"batch":""}'::jsonb;
  v:=public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p));
  assert v->>'count'='3' and v->>'blocked'='1' and not ((v#>'{rows,0}') ? 'party'),v;
  begin
    perform public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',p,'expected',v->'expected'));
    raise exception 'partially posted despite closed period';
  exception when raise_exception then assert sqlerrm='ap_blocked',sqlerrm; end;
  assert public.finance_ap_gl(c,'list')#>>'{0,status}'='draft';
  p:=p||'{"events":"transferred","from_batch":"TEST-AP"}'::jsonb;
  v:=public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p));
  assert v->>'count'='2' and v->>'blocked'='0',v;
  done:=public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',p,'expected',v->'expected'));
  d:=public.finance_ap_gl(c,'list');
  assert jsonb_array_length(d)=original and d#>>'{0,status}'='final' and d#>>'{0,gl_batch}'=done->>'batch',d;
  assert (select count(*) from jsonb_array_elements(d) x where x->'gl_request_id'=done->'request_id' and x->>'status'='final')=2;
  begin
    perform public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',p,'expected',v->'expected'));
    raise exception 'duplicate final submission';
  exception when raise_exception then assert sqlerrm='ap_preview_changed',sqlerrm; end;
  p:=p||'{"events":"new","transfer":false,"post":false,"mode":"draft","from_batch":""}'::jsonb;
  v:=public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p));
  assert v->>'count'='1' and v#>>'{rows,0,ref}'='LATER';
  perform public.finance_ap_gl(c,'ap_gl_submit',jsonb_build_object('parameters',p,'expected',v->'expected'));
  assert public.finance_ap_gl(c,'ap_gl_preview',jsonb_build_object('parameters',p))->>'count'='1';
end $bulk$;

do $ar$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  p jsonb:='{"code":"C1","name":"Customer","unit":"BU1","terms":30,"limit":"5000","sites":[{"name":"Main","address":""}],
    "tax":"","phone":"","active":true,"account":["01","01","100000","010","0000","00","00"]}';
  b jsonb:='{"number":"I1","kind":"invoice","description":"Goods","amount":"2500","day":"2028-01-02","due":"2028-02-01",
    "site":"Main","account":["01","01","400000","010","0000","00","00"],"condition":"Acceptance",
    "deferred":["01","01","210101","010","0000","00","00"]}';
  a jsonb; cust jsonb; req jsonb; i jsonb; r jsonb; rel jsonb; j jsonb; d jsonb; preview jsonb; h jsonb;
begin
  assert not has_function_privilege('anon','public.finance_ar(uuid,text,jsonb)','execute');
  begin
    perform public.finance_ar(gen_random_uuid(),'ar_customers');
    raise exception 'cross-company';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  a:=public.finance_workspace(c,'load');
  d:=(a->'setup')-'disabled';
  d:=jsonb_set(d,'{values,2,100002}','["Bank","Asset"]');
  d:=jsonb_set(d,'{hierarchy,2,100002}','{"name":"Bank","account":"Asset","type":"Detail","parent":""}');
  perform pg_temp.activate_config(c,a||jsonb_build_object('setup',d));
  begin
    perform public.finance_ar(c,'ar_customer_save',jsonb_build_object('body',jsonb_set(p,'{account,2}','"110000"')));
    raise exception 'parent account allowed';
  exception when raise_exception then assert sqlerrm='ar_account',sqlerrm; end;
  cust:=public.finance_ar(c,'ar_customer_save',jsonb_build_object('body',p));
  assert public.finance_ar(c,'ar_customers')#>>'{0,profile,code}'='C1';
  assert public.finance_ar(c,'ar_documents')='[]'::jsonb;
  begin
    perform public.finance_ar(c,'ar_customer_save',jsonb_build_object('body',p));
    raise exception 'duplicate customer';
  exception when raise_exception then assert sqlerrm='ar_duplicate',sqlerrm; end;
  req:=jsonb_build_object('customer_id',cust->'id','customer_version',1,'body',b);
  i:=public.finance_ar(c,'ar_save',req);
  assert public.finance_ar(c,'ar_documents')#>>'{0,journal_id}' is null;
  i:=public.finance_ar(c,'ar_complete',i);
  j:=public.finance_workspace(c,'list')->0;
  assert j->'id'=i->'journal_id' and j#>>'{document,lines,1,codes,2}'='210101' and j->>'status'='draft',j;
  begin
    perform public.finance_workspace(c,'save',jsonb_set(j,'{document,description}','"tamper"'));
    raise exception 'linked AR edit';
  exception when raise_exception then assert sqlerrm='ar_locked',sqlerrm; end;
  begin
    perform public.finance_ar(c,'ar_complete',i);
    raise exception 'second journal';
  exception when raise_exception then assert sqlerrm='ar_locked',sqlerrm; end;
  a:='{"body":{"number":"REV1","day":"2028-01-04","amount":"400","description":"Received acceptance"}}';
  rel:=public.finance_ar(c,'ar_recognize',i||a);
  assert public.finance_ar(c,'ar_documents')#>>'{1,deferred}'='2100';
  i:=public.finance_ar(c,'ar_documents')->1;
  begin
    perform public.finance_ar(c,'ar_recognize',i||jsonb_set(a,'{body,amount}','"2101"'));
    raise exception 'over-recognized';
  exception when raise_exception then assert sqlerrm='ar_recognize',sqlerrm; end;
  begin
    perform public.finance_workspace(c,'post',public.finance_workspace(c,'list')->0);
    raise exception 'recognized before original';
  exception when raise_exception then assert sqlerrm='ar_parent',sqlerrm; end;
  b:='{"number":"R1","kind":"receipt","description":"Transfer","amount":"2000","day":"2028-01-03","method":"transfer",
    "batch":"B1","site":"Main","account":["01","01","100002","010","0000","00","00"]}';
  r:=public.finance_ar(c,'ar_complete',public.finance_ar(c,'ar_save',req||jsonb_build_object('body',b)));
  a:=r||jsonb_build_object('target',i->'id','target_version',i->'version','amount','1500');
  begin
    perform public.finance_ar(c,'ar_apply',a||'{"amount":"2001"}'::jsonb);
    raise exception 'overapplied';
  exception when raise_exception then assert sqlerrm='ar_apply',sqlerrm; end;
  perform public.finance_ar(c,'ar_apply',a);
  begin
    perform public.finance_ar(c,'ar_apply',a);
    raise exception 'stale application';
  exception when raise_exception then assert sqlerrm='stale',sqlerrm; end;
  d:=public.finance_ar(c,'ar_documents');
  assert d#>>'{0,remaining}'='500' and d#>>'{2,remaining}'='1000',d;
  perform public.finance_ar(c,'ar_reverse',(d->0)||'{"body":{"day":"2028-01-10","number":"RV1","description":"Cancelled"}}'::jsonb);
  d:=public.finance_ar(c,'ar_documents');
  assert d#>>'{1,remaining}'='0' and d#>>'{3,remaining}'='2500' and d#>>'{3,applications,0,reversed}'='true',d;
  h:=public.finance_ap_gl(c,'ap_gl_history');
  a:='{"parameters":{"source":"AR","ledger":"Test GL","category":"all","end":"2028-01-31","unit":"BU1",
    "mode":"draft","events":"all","report":"detail","identifiers":true,"transfer":true,"post":false,
    "batch":"TEST-AR","from_batch":"","notes":"","notify":false}}';
  preview:=public.finance_ap_gl(c,'ar_gl_preview',a);
  assert preview->>'count'='4',preview;
  perform public.finance_ap_gl(c,'ar_gl_submit',a||preview);
  a:=jsonb_set(a,'{parameters}',a->'parameters'||'{"mode":"final","post":true,"events":"transferred","from_batch":"TEST-AR"}'::jsonb);
  preview:=public.finance_ap_gl(c,'ar_gl_preview',jsonb_set(a,'{parameters,category}','"recognition"'));
  assert preview#>>'{rows,0,issue}'='ar_parent',preview;
  perform public.finance_ap_gl(c,'ar_gl_submit',a||public.finance_ap_gl(c,'ar_gl_preview',a));
  assert public.finance_ar(c,'ar_documents')#>>'{0,journal_status}'='final';
  assert public.finance_ap_gl(c,'ap_gl_history')=h and jsonb_array_length(public.finance_ap_gl(c,'ar_gl_history'))=2;
  b:=((req->'body')-'due'-'condition'-'deferred')||'{"kind":"credit","number":"CR1","amount":"400"}'::jsonb;
  cust:=public.finance_ar(c,'ar_customer_save',jsonb_build_object('body',p||'{"code":"C2"}'::jsonb));
  r:=public.finance_ar(c,'ar_complete',public.finance_ar(c,'ar_save',req||jsonb_build_object('body',b,'customer_id',cust->'id')));
  i:=d->3;
  a:=jsonb_build_object('target',i->'id','target_version',i->'version','amount','400');
  begin
    perform public.finance_ar(c,'ar_apply',r||a);
    raise exception 'applied a credit to another customer';
  exception when raise_exception then assert sqlerrm='ar_apply',sqlerrm; end;
  r:=public.finance_ar(c,'ar_complete',public.finance_ar(c,'ar_save',jsonb_set(req,'{body}',b||'{"number":"CR2"}'::jsonb)));
  perform public.finance_ar(c,'ar_apply',r||a);
  assert public.finance_ar(c,'ar_documents')#>>'{5,remaining}'='2100';
end $ar$;

do $operations$
declare
  c uuid:=current_setting('agronova.test_company')::uuid; cfg jsonb:=public.finance_workspace(c,'load'); s jsonb:=cfg->'setup';
  bk jsonb:='{"code":"CORP","description":"Corporate","unit":"BU1","life":"36",
    "costAccount":["01","01","100000","010","0000","00","00"],"clearing":["01","01","100002","010","0000","00","00"],
    "reserve":["01","01","100003","010","0000","00","00"],"expense":["01","01","500000","010","0000","00","00"]}';
  pr jsonb:='{"body":{"unit":"BU1","code":"PR1","description":"Pump","type":"asset","book":"CORP","units":"2","price":"3600"}}';
  po jsonb:='{"body":{"code":"PO1","supplier":"Factory","offset":["01","01","210101","010","0000","00","00"]}}';
  rec jsonb:='{"body":{"code":"RC1","day":"2028-03-01","units":"1"}}';
  x jsonb; y jsonb; z jsonb; t jsonb;
begin
  s:=jsonb_set(s,'{values,2,100003}','["Reserve","Asset"]');
  s:=jsonb_set(s,'{hierarchy,2,100003}','{"name":"Reserve","account":"Asset","type":"Detail","parent":""}');
  s:=jsonb_set(s,'{values,2,500000}','["Expense","Expense"]');
  s:=jsonb_set(s,'{hierarchy,2,500000}','{"name":"Expense","account":"Expense","type":"Detail","parent":""}');
  perform pg_temp.activate_config(c,cfg||jsonb_build_object('setup',s));
  perform public.finance_periods(c,'period_open','{"module":"FA","month":"2028-03"}');
  perform public.finance_operations(c,'op_tasks');
  perform public.finance_operations(c,'op_book_activate',jsonb_build_object('body',
    bk||jsonb_build_object('ledger',s->'ledger','startDate','2028-03-01')));
  perform public.finance_operations(c,'op_category',jsonb_build_object('body',bk||'{"book":"CORP","code":"Pump"}'::jsonb));
  perform public.finance_operations(c,'op_category',jsonb_build_object('body',bk||'{"book":"CORP","code":"Motor"}'::jsonb));
  x:=public.finance_operations(c,'op_pr',pg_temp.purchase_item(c,pr));
  y:=public.finance_operations(c,'op_order',x||po);
  z:=public.finance_operations(c,'op_receive',y||rec)||'{"body":{}}'::jsonb;
  begin
    perform public.finance_operations(c,'op_transfer',z);
    raise exception 'accepted draft';
  exception when raise_exception then assert sqlerrm='op_receipt',sqlerrm; end;
  perform public.finance_operations(c,'op_final',z);
  x:=public.finance_operations(c,'op_transfer',z);
  begin
    perform public.finance_operations(c,'op_transfer',z);
    raise exception 'duplicate transfer';
  exception when raise_exception then assert sqlerrm='stale'; end;
  t:=public.finance_operations(c,'op_list')->0;
  assert t#>>'{body,po}'='PO1' and t#>>'{body,cost}'='3600';
  assert t#>>'{body,life}' is null;
  t:=t||jsonb_build_object('body',(t->'body')||'{"number":"A1","category":"Pump","location":"Field"}'::jsonb);
  x:=public.finance_operations(c,'op_prepare',t)||'{"body":{}}'::jsonb;
  y:=public.finance_operations(c,'op_post',x)||'{"body":{}}'::jsonb;
  perform public.finance_operations(c,'op_final',y);
  perform public.finance_operations(c,'op_event',y||'{"body":{"action":"depreciation","day":"2028-03-31"}}'::jsonb);
  assert public.finance_operations(c,'op_list')#>>'{0,body,accumulated}'='100';
  t:=public.finance_operations(c,'op_list')->1;
  begin
    perform public.finance_operations(c,'op_event',t||'{"body":{"action":"depreciation","day":"2028-03-31"}}'::jsonb);
    raise exception 'repeated depreciation';
  exception when raise_exception then assert sqlerrm='op_sequence'; end;
  perform public.finance_operations(c,'op_event',t||jsonb_build_object('body',jsonb_build_object(
    'action','disposal','day','2028-03-31','loss',bk->'expense')));
  t:='{"body":{"book":"CORP"},"rows":[{"number":"Excel1","description":"Motor","units":"2",
    "category":"Motor","location":"Field","day":"2028-03-01","cost":"3500"}]}';
  begin
    perform public.finance_operations(c,'op_upload',jsonb_set(t,'{rows}',(t->'rows')||(t->'rows')));
    raise exception 'duplicate workbook';
  exception when unique_violation then null; end;
  perform public.finance_operations(c,'op_upload',t);
  perform public.finance_operations(c,'op_add',jsonb_build_object('body',(t#>'{rows,0}')||'{"book":"CORP","number":"Manual1"}'::jsonb));
  z:=public.finance_operations(c,'op_list');
  perform public.finance_operations(c,'op_batch',jsonb_build_object('rows',jsonb_build_array(z->0,z->1),'body','{"action":"post"}'::jsonb));
  assert public.finance_operations(c,'op_tasks')->>'additions'='0';
  x:=public.finance_operations(c,'op_pr',jsonb_build_object('body',pr->'body'||jsonb_build_object('code','PR2','type','service','expense',bk->'expense')));
  y:=public.finance_operations(c,'op_order',x||jsonb_set(po,'{body,code}','"PO2"'));
  z:=public.finance_operations(c,'op_receive',y||jsonb_set(rec,'{body,code}','"RC2"'))||'{"body":{}}'::jsonb;
  perform public.finance_operations(c,'op_final',z);
  begin
    perform public.finance_operations(c,'op_transfer',z);
    raise exception 'service transferred';
  exception when raise_exception then assert sqlerrm='op_receipt'; end;
  t:='{"body":{"code":"B","description":"Current","unit":"BU1","account":["01","01","100002","010","0000","00","00"]}}';
  begin
    perform public.finance_operations(c,'op_bank',t);
    raise exception 'created account with no bank';
  exception when raise_exception then assert sqlerrm='op_institution'; end;
  perform public.finance_operations(c,'op_institution','{"body":{"code":"BANK1","description":"First"}}');
  perform public.finance_operations(c,'op_institution','{"body":{"code":"BANK2","description":"Second"}}');
  y:=public.finance_operations(c,'op_branch','{"body":{"code":"HQ","institution":"BANK1","description":"Main"}}');
  begin
    perform public.finance_operations(c,'op_bank',jsonb_build_object('body',
      (t->'body')||'{"institution":"BANK2","branchCode":"HQ"}'::jsonb));
    raise exception 'linked wrong bank';
  exception when raise_exception then assert sqlerrm='op_branch'; end;
  x:=public.finance_operations(c,'op_bank',jsonb_build_object('body',
    (t->'body')||'{"institution":"BANK1","branchCode":"HQ","balanceTarget":"300"}'::jsonb));
  assert public.finance_operations(c,'op_list')#>>'{0,parent_id}'=y->>'id';
  z:=x||'{"body":{"institution":"BANK1","branchCode":"HQ","balanceTarget":"-100","group":"Farm","account":[]}}'::jsonb;
  perform public.finance_operations(c,'op_bank_details',z);
  assert public.finance_operations(c,'op_list')#>>'{0,body,balanceTarget}'='-100';
  assert public.finance_operations(c,'op_list')#>'{0,body,account}'=t#>'{body,account}';
  begin
    perform public.finance_operations(c,'op_bank_details',z);
    raise exception 'accepted stale version';
  exception when raise_exception then assert sqlerrm='stale'; end;
  begin
    perform public.finance_operations(c,'op_statement','{"body":{"code":"S","bank":"B","opening":"0","closing":"500","endDay":"2028-01-01"},"rows":[{"ref":"Cash1","day":"2028-01-02","amount":"500"}]}');
    raise exception 'accepted statement ending before last line';
  exception when raise_exception then assert sqlerrm='op_statement'; end;
  x:=public.finance_operations(c,'op_cash','{"body":{"code":"Cash1","description":"Deposit","bank":"B","action":"deposit","amount":"500","day":"2028-01-02","offset":["01","01","400000","010","0000","00","00"]}}');
  perform public.finance_operations(c,'op_statement','{"body":{"code":"S","bank":"B","opening":"0","closing":"500"},"rows":[{"ref":"Cash1","day":"2028-01-02","amount":"500"}]}');
  assert public.finance_operations(c,'op_auto','{"body":{"bank":"B"}}')->>'count'='0';
  perform public.finance_operations(c,'op_final',x||'{"body":{}}'::jsonb);
  assert public.finance_operations(c,'op_auto','{"body":{"bank":"B"}}')->>'count'='1';
  assert public.finance_operations(c,'op_tasks')->>'unmatched'='0';
  select value into x from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->>'kind'='statement_line';
  perform public.finance_operations(c,'op_unmatch',x);
  select value into z from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->>'kind'='statement_line';
  perform public.finance_operations(c,'op_match',z||jsonb_build_object('body',x->'body'));
  assert (select count(*) from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->>'kind'='cm_process')=5;
  assert (select value#>>'{body,endDay}' from jsonb_array_elements(public.finance_operations(c,'op_list')) where value->>'kind'='statement')='2028-01-02';
  assert public.finance_operations(c,'op_tasks')->>'unmatched'='0';
  assert jsonb_array_length(public.finance_operations(c,'op_ledger'))>0;
end $operations$;

do $rates$
declare
  c uuid:=current_setting('agronova.test_company')::uuid;
  params jsonb:='{"month":"2028-04","base":"EGP","currency":"usd","rate":"50.123456789012","version":0,"note":"Test"}';
  res jsonb; v text;
begin
  assert not has_function_privilege('anon','public.finance_exchange_rates(uuid,text,jsonb)','execute');
  assert public.finance_exchange_rates(c,'fx_list',params)='[]'::jsonb;
  res:=public.finance_exchange_rates(c,'fx_save',params);
  assert res#>>'{0,rate}'='50.123456789012' and res#>>'{0,currency}'='USD';
  begin
    perform public.finance_exchange_rates(c,'fx_save',params);
    raise exception 'duplicate rate saved';
  exception when raise_exception then assert sqlerrm='stale'; end;
  res:=public.finance_exchange_rates(c,'fx_save',params||'{"version":1,"rate":"51.00"}');
  assert jsonb_array_length(res)=2 and res#>>'{0,rate}'='51.00' and res#>>'{1,version}'='1';
  assert public.finance_exchange_rates(c,'fx_list',params||'{"month":"2028-05"}')='[]'::jsonb;
  foreach v in array array['0','-1','0.0000000000001','NaN','1e6','3,14'] loop
    begin
      perform public.finance_exchange_rates(c,'fx_save',params||jsonb_build_object('rate',v));
      raise exception 'invalid rate saved';
    exception when raise_exception then assert sqlerrm='fx_rate'; end;
  end loop;
  begin
    perform public.finance_exchange_rates(c,'fx_save',params||'{"currency":"EGP"}');
    raise exception 'same currency saved';
  exception when raise_exception then assert sqlerrm='fx_currency'; end;
  begin
    perform public.finance_exchange_rates(c,'fx_save',params||'{"base":"EUR"}');
    raise exception 'base currency spoofed';
  exception when raise_exception then assert sqlerrm='fx_base'; end;
  begin
    perform public.finance_exchange_rates(c,'fx_save',params||'{"month":"2028-13"}');
    raise exception 'invalid month';
  exception when raise_exception then assert sqlerrm='fx_period'; end;
  begin
    perform public.finance_exchange_rates(gen_random_uuid(),'fx_list',params);
    raise exception 'company isolation';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
end $rates$;

-- The fixture is rolled back along with its period and journals.
reset role;
update public.employees set role='manager' where company_id=current_setting('agronova.test_company')::uuid
  and user_id='00000000-0000-0000-0000-000000000001';
set local role authenticated;
do $permissions$
declare company uuid:=current_setting('agronova.test_company')::uuid;
begin
  assert jsonb_array_length(public.finance_exchange_rates(company,'fx_list','{"base":"EGP","month":"2028-04"}'))=2;
  begin
    perform public.finance_exchange_rates(company,'fx_save','{"base":"EGP","month":"2028-04"}');
    raise exception 'manager saved rate';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_operations(company,'op_institution','{"body":{"code":"XX","description":"Test"}}');
    raise exception 'manager created a bank';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  assert public.finance_periods(company,'period_list')#>>'{0,month}'='2028-03';
  begin
    perform public.finance_operations(company,'op_batch','{"body":{"action":"final"},"rows":[{}]}');
    raise exception 'manager posted a batch';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_ar(company,'ar_complete',public.finance_ar(company,'ar_documents')->0);
    raise exception 'manager completed AR';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_ap_gl(company,'ap_gl_submit',jsonb_build_object('parameters',
      (public.finance_ap_gl(company,'ap_gl_report',jsonb_build_object('id',public.finance_ap_gl(company,'ap_gl_history')#>'{0,id}'))->'parameters')
      ||'{"mode":"final","post":true,"transfer":true}'::jsonb));
    raise exception 'manager posted in bulk';
  exception when raise_exception then assert sqlerrm='access_denied',sqlerrm; end;
  begin
    perform public.finance_ap(company,'ap_approve',public.finance_ap(company,'ap_invoices')->0);
    raise exception 'manager approved supplier invoice';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_periods(company,'period_open','{"module":"FA","month":"2028-04"}');
    raise exception 'manager opened period';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_periods(company,'period_import','{"module":"GL","month":"2028-03","entries":[]}');
    raise exception 'manager imported opening journals';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_draft(company,'draft_load');
    raise exception 'manager read private implementation draft';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
  begin
    perform public.finance_workspace(company,'post',public.finance_workspace(company,'list')->2);
    raise exception 'manager posted journal';
  exception when raise_exception then assert sqlerrm='access_denied'; end;
end $permissions$;
rollback;
