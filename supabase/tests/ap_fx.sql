-- Disposable regression only. Configuration and all test postings roll back.
begin;
select set_config('agronova.test_company',(select id::text from public.companies where code='MAIN'),true);
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $t$
declare
 c uuid:=current_setting('agronova.test_company')::uuid;
 cfg jsonb:='{"ledger":{"name":"GL","currency":"EGP","start":1,"scale":2},
 "widths":[2,2,6,3,4,2,2],"units":{"BU1":["Main","01"]},"hierarchy":{},
 "values":{"0":{"01":["Demo","LE1","Egypt","Street","Cairo","","001",""]},"1":{"01":["Sales",""]},
 "2":{"100001":["Cash","Asset"],"210101":["AP","Liability"],"430001":["Gain","Revenue"],
 "540001":["Loss","Expense"],"510001":["Cost","Expense"]},"3":{"010":["Site A",""],"011":["Site B",""]},
 "4":{"0000":["None",""]},"5":{"00":["None",""]},"6":{"00":["None",""]}}}';
 s jsonb; b jsonb; token jsonb; r jsonb; d jsonb; x jsonb; i jsonb; p jsonb; h jsonb; a text; m jsonb;
begin
 assert not has_function_privilege('anon','public.finance_ap_fx(uuid,text,jsonb)','execute');
 for a,m in select * from jsonb_each(cfg->'values') loop
   cfg:=jsonb_set(cfg,array['hierarchy',a],(select jsonb_object_agg(k,jsonb_build_object('type','Detail',
    'parent','','name',v->>0,'account',case when a='2' then v->>1 else '' end)) from jsonb_each(m) e(k,v)));
 end loop;
 token:=jsonb_build_object('base',0,'draft',jsonb_build_object('sheets',cfg));
 perform public.finance_draft(c,'draft_save',token||'{"revision":0}');
 perform public.finance_draft(c,'draft_approve',token||jsonb_build_object('revision',1,'setup',cfg));
 perform public.finance_draft(c,'draft_activate',(token-'draft')||'{"revision":2}');
 perform public.finance_periods(c,'period_open','{"module":"AP","month":"2028-01","first":true}');
 s:=public.finance_ap(c,'ap_supplier_save','{"body":{"code":"V1","name":"Supplier","sites":[{"name":"HQ","address":"HQ"}],
   "active":true,"taxId":"","phone":"","email":"","bank":"","terms":30,"method":"transfer","liability":"210101"}}');
 b:=jsonb_build_object('supplier_id',s->'id','supplier_version',s->'version','body',
   '{"number":"USD1","description":"Goods","invoiceDay":"2028-01-02","day":"2028-01-02","due":"2028-01-31",
   "site":"HQ","unit":"BU1","total":"275000000","usd":"5000000","invoiceRate":"55","taxAccount":"",
   "lines":[{"codes":["01","01","510001","010","0000","00","00"],"net":"100000001","rate":0,"note":"A"},
   {"codes":["01","01","510001","011","0000","00","00"],"net":"174999999","rate":0,"note":"B"}]}'::jsonb);
 begin perform public.finance_ap(c,'ap_invoice_save',jsonb_set(b,'{body,invoiceRate}','"54"'));
   raise exception 'invalid basis'; exception when raise_exception then assert sqlerrm='fx_basis',sqlerrm; end;
 for n in 1..4 loop
   b:=jsonb_set(b,'{body,number}',to_jsonb('USD'||n));
   if n=4 then b:=b#-'{body,usd}'#-'{body,invoiceRate}'; end if;
   i:=public.finance_ap(c,'ap_invoice_save',b);
   i:=public.finance_ap(c,'ap_submit',i);
   i:=public.finance_ap(c,'ap_approve',i);
   x:=jsonb_build_object('invoice',i->>'id','bank','100001','previous','0','day','2028-01-10',
      'usd','5000000','invoiceRate','55','paid','5000000','rate','60');
   p:=jsonb_build_object('input',x,'expectedCash','300000000','expectedReleased','275000000');
   begin perform public.finance_ap_fx(c,'ap_fx_save',p);
     raise exception 'unposted'; exception when raise_exception then assert sqlerrm='fx_posted',sqlerrm; end;
   perform public.finance_workspace(c,'post',jsonb_build_object('id',i->'journal_id','version',1));
   if n=1 then
     begin perform public.finance_ap_fx(gen_random_uuid(),'ap_fx_history',x);
       raise exception 'scope'; exception when raise_exception then assert sqlerrm='access_denied'; end;
     begin perform public.finance_ap_fx(c,'ap_fx_save',jsonb_set(p,'{input,paid}','"5000001"'));
       raise exception 'excess'; exception when raise_exception then assert sqlerrm='fx_excess',sqlerrm; end;
     begin perform public.finance_ap_fx(c,'ap_fx_save',jsonb_set(p,'{input,rate}','"0"'));
       raise exception 'rate'; exception when raise_exception then assert sqlerrm='fx_amount',sqlerrm; end;
     begin perform public.finance_ap_fx(c,'ap_fx_save',jsonb_set(p,'{input,bank}','"540001"'));
       raise exception 'bank'; exception when raise_exception then assert sqlerrm='fx_bank',sqlerrm; end;
   elsif n=2 then
     p:=jsonb_set(p,'{input,rate}','"52"')||'{"expectedCash":"260000000"}';
   elsif n=3 then
     p:=jsonb_set(p,'{input,rate}','"55"')||'{"expectedCash":"275000000"}';
   else
     p:=jsonb_set(jsonb_set(p,'{input,paid}','"2000000"'),'{input,rate}','"58"')
       ||'{"expectedCash":"116000000","expectedReleased":"110000000"}';
   end if;
   r:=public.finance_ap_fx(c,'ap_fx_save',p);
   select v->'document' into d from jsonb_array_elements(public.finance_workspace(c,'list')) v where v->'id'=r->'id';
   assert d->>'ap_cash'=p->>'expectedCash';
   assert d->>'ap_released'=p->>'expectedReleased';
   assert (select sum((l->>'dr')::numeric-(l->>'cr')::numeric)=0 from jsonb_array_elements(d->'lines') l);
   assert (select sum((l->>'cr')::numeric)=(p->>'expectedCash')::numeric from jsonb_array_elements(d->'lines') l where l#>>'{codes,2}'='100001');
   if n=1 then
     assert (select sum((l->>'dr')::numeric)=25000000 from jsonb_array_elements(d->'lines') l where l#>>'{codes,2}'='540001');
     begin perform public.finance_ap_fx(c,'ap_fx_save',p);
       raise exception 'duplicate'; exception when raise_exception then assert sqlerrm='duplicate_reference',sqlerrm; end;
     begin perform public.finance_workspace(c,'save',jsonb_build_object('id',r->'id','version',1,'document',d-'ap_fx'));
       raise exception 'link removed'; exception when raise_exception then assert sqlerrm='linked_invoice',sqlerrm; end;
     begin perform public.finance_workspace(c,'save',jsonb_build_object('id',r->'id','version',1,'document',
       jsonb_set(d,'{lines,1,codes,2}','"510001"')));
       raise exception 'tampered'; exception when raise_exception then assert sqlerrm='linked_invoice',sqlerrm; end;
     r:=public.finance_ap_fx(c,'ap_fx_save',p||jsonb_build_object('id',r->'id','version',1));
   elsif n=2 then
     assert (select sum((l->>'cr')::numeric)=15000000 from jsonb_array_elements(d->'lines') l where l#>>'{codes,2}'='430001');
   elsif n=3 then
     assert not exists(select from jsonb_array_elements(d->'lines') l where l#>>'{codes,2}' in ('540001','430001'));
   else assert d->>'ap_difference'='6000000'; end if;
   perform public.finance_workspace(c,'post',jsonb_build_object('id',r->'id','version',case when n=1 then 2 else 1 end));
   begin perform public.finance_ap_fx(c,'ap_fx_save',p);
     raise exception 'replayed'; exception when raise_exception then assert sqlerrm='stale',sqlerrm; end;
   if n=4 then
     p:=jsonb_build_object('input',x||'{"previous":"2000000","paid":"3000000"}','expectedCash','180000000','expectedReleased','165000000');
     r:=public.finance_ap_fx(c,'ap_fx_save',p);
     perform public.finance_workspace(c,'post',jsonb_build_object('id',r->'id','version',1));
     h:=public.finance_ap_fx(c,'ap_fx_history',x);
     assert jsonb_array_length(h)=2 and h#>>'{1,difference}'='15000000';
   end if;
 end loop;
end $t$;
rollback;
