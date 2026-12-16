-- Disposable fixtures. Called by local.sh after its bootstrap.
begin;
set local role authenticated;
set local request.jwt.claim.sub='00000000-0000-0000-0000-000000000001';
do $$
declare
 c uuid:=(select id from public.companies where code='MAIN');
 s uuid:=gen_random_uuid(); w uuid:=gen_random_uuid(); w2 uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); stay uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); id1 uuid:=gen_random_uuid(); id2 uuid:=gen_random_uuid();
 grant_a text:=gen_random_uuid()::text; grant_b text:=gen_random_uuid()::text; once text;
 key_a text:=gen_random_uuid()::text||gen_random_uuid()::text; key_b text:=gen_random_uuid()::text||gen_random_uuid()::text;
 begin_at timestamptz:=(date_trunc('day',now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo') - interval '1 day';
 tin timestamptz; tout timestamptz; daily public.wf_days; survey uuid:=gen_random_uuid(); n uuid:=gen_random_uuid(); entry jsonb;
begin
 tin:=begin_at+interval '8 hours';tout:=begin_at+interval '17 hours';
 perform public.wf_manage(c,'site',s,jsonb_build_object('name','Test Site'));
 entry:=jsonb_build_object('site',s,'category','T','name','Test worker','job','Technician','work',22,'rest',8);
 perform public.wf_manage(c,'worker',w,entry);perform public.wf_manage(c,'worker',w,entry);
 perform public.wf_manage(c,'worker',w2,entry);
 if (select count(*) from public.wf_people where site_id=s)<>2 then raise exception 'duplicate employee';end if;
 perform public.wf_manage(c,'unit',u,jsonb_build_object('site',s,'name','One bed','capacity',1));
 perform public.wf_manage(c,'assign',stay,jsonb_build_object('site',s,'worker',w,'unit',u,'bed',true));
 begin
  perform public.wf_manage(c,'assign',gen_random_uuid(),jsonb_build_object('site',s,'worker',w2,'unit',u));
  raise exception 'capacity was ignored';
 exception when raise_exception then if sqlerrm<>'unit_full' then raise;end if;end;
 perform public.wf_manage(c,'release',gen_random_uuid(),jsonb_build_object('site',s,'worker',w,'previous',stay));
 if not exists(select 1 from public.wf_residents where id=stay and exited is not null) then raise exception 'lost stay history';end if;
 perform public.wf_issue(c,s,a,null,'A',grant_a);perform public.wf_issue(c,s,a,null,'A',grant_a);
 perform public.wf_issue(c,s,b,null,'B',grant_b);
 perform public.wf_pair(a,grant_a,key_a);perform public.wf_pair(a,grant_a,key_a);perform public.wf_pair(b,grant_b,key_b);
 if jsonb_array_length(public.wf_roster(a,key_a))<>0 then raise exception 'unnecessary roster disclosure';end if;
 once:=gen_random_uuid()::text;perform public.wf_issue(c,s,gen_random_uuid(),w,null,once);
 perform public.wf_enrollment(a,key_a,once);
 begin
  perform public.wf_punch(b,key_b,id2,w,'out',tout,1);raise exception 'unregistered face accepted';
 exception when raise_exception then if sqlerrm<>'worker_not_enrolled_on_device' then raise;end if;end;
 once:=gen_random_uuid()::text;perform public.wf_issue(c,s,gen_random_uuid(),w,null,once);perform public.wf_enrollment(b,key_b,once);
 perform public.wf_punch(b,key_b,id2,w,'out',tout,1);perform public.wf_punch(a,key_a,id1,w,'in',tin,1);
 perform public.wf_punch(a,key_a,id1,w,'in',tin,1);perform public.wf_punch(b,key_b,gen_random_uuid(),w,'in',tin+interval '30 seconds',1);
 select * into strict daily from public.wf_days where worker_id=w;
 if daily.event_count<>3 or daily.repeats<>1 or daily.status<>'complete' or daily.first_in<>tin or daily.last_out<>tout then raise exception 'incorrect merge';end if;
 -- A second device scanning the same checkout must not extend the shift.
 perform public.wf_punch(a,key_a,gen_random_uuid(),w,'out',tout+interval '45 seconds',1);
 select * into strict daily from public.wf_days where worker_id=w;
 if daily.event_count<>4 or daily.repeats<>2 or daily.first_in<>tin or daily.last_out<>tout or daily.status<>'complete' then raise exception 'second checkout changed shift';end if;
 perform public.wf_manage(c,'review',survey,jsonb_build_object('site',s,'worker',w,'day',daily.day,'status','present','first',tin,'last',tout,'reason','Verified','count',4));
 perform public.wf_punch(a,key_a,gen_random_uuid(),w,'out',tout+interval '1 hour',1);
 if (select status from public.wf_days where worker_id=w)<>'conflict' then raise exception 'late evidence ignored';end if;
 perform public.wf_save_sheet(c,s,w,daily.day,n,null,'{"meal":true,"late":"2"}');perform public.wf_save_sheet(c,s,w,daily.day,n,null,'{"meal":true,"late":"2"}');
 if not exists(select 1 from public.wf_sheet_page(c,s,daily.day,'',0,20) x where x->>'status'='unrecorded') then raise exception 'missing worker hidden';end if;
 perform public.wf_manage(c,'forget',gen_random_uuid(),jsonb_build_object('site',s,'worker',w));
 if jsonb_array_length(public.wf_roster(a,key_a))<>0 then raise exception 'revocation ignored';end if;
 perform public.wf_manage(c,'revoke_device',gen_random_uuid(),jsonb_build_object('site',s,'device',a));
 begin
  perform public.wf_roster(a,key_a);raise exception 'revoked station accepted';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
 if exists(select 1 from public.wf_people where site_id=s) or exists(select 1 from public.wf_sheet_page(c,s,daily.day,'',0,20)) then raise exception 'tenant isolation failed';end if;
 begin
  perform public.wf_manage(c,'worker',gen_random_uuid(),entry);raise exception 'cross-company write';
 exception when insufficient_privilege then null;end;
end $$;
rollback;
