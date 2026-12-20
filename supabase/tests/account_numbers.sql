-- Disposable database only, with a bootstrapped MAIN company.
begin;
select set_config('agronova.test_company',(select id::text from public.companies where code='MAIN'),true);
insert into agronova_private.recode_access values(current_setting('agronova.test_company')::uuid,
 '00000000-0000-0000-0000-000000000001',clock_timestamp()+interval '24 hours');
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $test$
declare
 c uuid:=current_setting('agronova.test_company')::uuid;
 cfg jsonb:='{"ledger":{"name":"GL","currency":"EGP","start":1,"scale":2},"widths":[2,2,6,3,4,2,2],
   "units":{"BU1":["Main","01"]},"hierarchy":{},
   "values":{"0":{"01":["Demo","LE1","Egypt","Street","Cairo","","001",""]},"1":{"01":["Sales",""]},
   "2":{"100000":["Cash","Asset"],"210000":["Supplier","Liability"]},"3":{"010":["HQ",""]},
   "4":{"0000":["None",""]},"5":{"00":["None",""]},"6":{"00":["None",""]}}}';
 entry jsonb:='{"source":"GL","kind":"manual","ref":"100000","description":"100000","unit":"BU1",
   "day":"2028-01-31","party":"100000","lines":[
   {"codes":["01","01","100000","010","0000","00","00"],"dr":"100000","cr":"0","note":""},
   {"codes":["01","01","210000","010","0000","00","00"],"dr":"0","cr":"100000","note":""}]}';
 payload jsonb:='{"base":0,"revision":0,"draft":{}}'; s text; values_ jsonb; docs jsonb; result jsonb;
 args jsonb:='{"base":1,"sequence":0,"old":"100000","new":"110101","reason":"numbering policy"}';
begin
 assert not has_function_privilege('anon','public.finance_numbering(uuid,text,jsonb)','execute');
 begin
   perform public.finance_numbering(gen_random_uuid(),'number_list');
   raise exception 'tenant boundary missing';
 exception when raise_exception then assert sqlerrm='access_denied',sqlerrm; end;
 for s,values_ in select * from jsonb_each(cfg->'values') loop
   cfg:=jsonb_set(cfg,array['hierarchy',s],(
      select jsonb_object_agg(k,jsonb_build_object('type','Detail','parent','','name',v->>0,'account',case when s='2' then v->>1 else '' end))
      from jsonb_each(values_) d(k,v)));
 end loop;
 perform public.finance_draft(c,'draft_save',payload);
 perform public.finance_draft(c,'draft_approve',payload||jsonb_build_object('revision',1,'setup',cfg));
 perform public.finance_draft(c,'draft_activate','{"base":0,"revision":2}');
 perform public.finance_periods(c,'period_open','{"module":"GL","month":"2028-01","first":true}');
 perform public.finance_workspace(c,'save',jsonb_build_object('final',true,'document',entry));
 perform public.finance_workspace(c,'save',jsonb_build_object('document',entry||'{"ref":"draft"}'));
 docs:=public.finance_workspace(c,'list');
 assert jsonb_array_length(docs)=2;
 assert public.finance_numbering(c,'number_preview',args)->>'journals'='2';
 begin
   perform public.finance_numbering(c,'number_apply',args);
   raise exception 'confirmation bypass';
 exception when raise_exception then assert sqlerrm='approval_required',sqlerrm; end;
 begin
   perform public.finance_numbering(c,'number_preview',args||'{"new":"210000"}');
   raise exception 'existing number';
 exception when raise_exception then assert sqlerrm='number_reserved',sqlerrm; end;
 begin
   perform public.finance_numbering(c,'number_preview',args||'{"new":"00"}');
   raise exception 'wrong width';
 exception when raise_exception then assert sqlerrm='invalid_code',sqlerrm; end;
 result:=public.finance_numbering(c,'number_apply',args||'{"confirmed":true}');
 assert result#>>'{numbers,100000}'='110101' and result#>>'{history,0,old}'='100000';
 begin
   perform public.finance_numbering(c,'number_apply',args||'{"confirmed":true}');
   raise exception 'stale activation';
 exception when raise_exception then assert sqlerrm='stale',sqlerrm; end;
 args:=args||jsonb_build_object('sequence',result->'sequence','old','110101','new','011102','confirmed',true);
 result:=public.finance_numbering(c,'number_apply',args);
 assert result#>>'{numbers,100000}'='011102';
 begin
   perform public.finance_numbering(c,'number_preview',args||jsonb_build_object('sequence',result->'sequence','old','210000','new','110101'));
   raise exception 'reused alias';
 exception when raise_exception then assert sqlerrm='number_reserved',sqlerrm; end;
 begin
   perform public.finance_draft(c,'draft_save','{"base":1,"revision":3,"draft":{}}');
   cfg:=jsonb_set(cfg,'{values,2,110101}',cfg#>'{values,2,100000}');
   cfg:=jsonb_set(cfg,'{hierarchy,2,110101}',cfg#>'{hierarchy,2,100000}');
   perform public.finance_draft(c,'draft_approve',jsonb_build_object('base',1,'revision',4,'draft','{}'::jsonb,'setup',cfg));
   raise exception 'setup reused old number';
 exception when raise_exception then assert sqlerrm='number_reserved',sqlerrm; end;
 result:=public.finance_numbering(c,'number_apply',args||jsonb_build_object('sequence',result->'sequence','old','210000','new','210001'));
 assert jsonb_array_length(result->'history')=3 and result#>>'{numbers,210000}'='210001';
 assert public.finance_workspace(c,'list')=docs;
end $test$;
reset role;
-- Changing role must revoke edit rights even during an active grant.
update public.employees set role='manager' where company_id=current_setting('agronova.test_company')::uuid
 and user_id='00000000-0000-0000-0000-000000000001';
set local role authenticated;
do $test$
declare c uuid:=current_setting('agronova.test_company')::uuid; catalog jsonb;
begin
 catalog:=public.finance_numbering(c,'number_list');
 assert catalog#>>'{numbers,100000}'='011102';
 assert catalog->>'expires' is null and catalog->>'history' is null;
 begin
   perform public.finance_numbering(c,'number_apply','{"confirmed":true}');
   raise exception 'manager changed an account number';
 exception when raise_exception then assert sqlerrm='number_expired',sqlerrm; end;
end $test$;
reset role;
update public.employees set role='admin' where company_id=current_setting('agronova.test_company')::uuid
 and user_id='00000000-0000-0000-0000-000000000001';
update agronova_private.recode_access set expires_at=clock_timestamp()-interval '1 minute'
 where company_id=current_setting('agronova.test_company')::uuid;
set local role authenticated;
do $test$
declare c uuid:=current_setting('agronova.test_company')::uuid;
begin
 assert public.finance_numbering(c,'number_list')#>>'{numbers,210000}'='210001';
 begin
   perform public.finance_numbering(c,'number_apply','{"confirmed":true}');
   raise exception 'expired';
 exception when raise_exception then assert sqlerrm='number_expired',sqlerrm; end;
end $test$;
rollback;
