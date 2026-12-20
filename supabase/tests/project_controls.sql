-- Run with the project_finance.sql fixture and helpers in projects_regression.cjs.
create function pg_temp.control(kind text,extra jsonb default '{}') returns jsonb language plpgsql as $$
declare c uuid:=current_setting('demo.company')::uuid; b jsonb; x jsonb; r jsonb;
begin
 b:=jsonb_build_object('project_id',current_setting('demo.project'),'request_id',gen_random_uuid(),
  'kind',kind,'reason','Finance reviewed sample','day','2026-01-15')||extra;
 x:=public.projects_control(c,'pc_preview',b);
 b:=b||jsonb_build_object('preview',x);
 r:=public.projects_control(c,'pc_apply',b);
 assert public.projects_control(c,'pc_apply',b)=r;
 return r;
end $$;
create function pg_temp.blocked(kind text,b jsonb,expected text) returns void language plpgsql as $$
begin
 perform pg_temp.control(kind,b);
 raise exception 'unexpected success %',kind;
exception when raise_exception then assert sqlerrm=expected,sqlerrm||' expected '||expected;end $$;
set local role authenticated;
savepoint base;
do $$
declare c uuid:=current_setting('demo.company')::uuid; data_ jsonb; rid uuid:=gen_random_uuid(); r jsonb;
begin
 perform pg_temp.activate();
 perform pg_temp.sign_line();
 perform pg_temp.convert('invoice','ORIGINAL',10000000);
 data_:=jsonb_build_object('line',current_setting('demo.line'),'task',current_setting('demo.node'),'request_id',rid)||
  '{"name":"New scope","code":"VO1","quantity":"2","price":"1000000","end":"2027-01-15","weight":"10","budget":"900000"}'::jsonb;
 perform pg_temp.blocked('variation',data_||'{"weight":"100"}','pc_scope');
 r:=pg_temp.control('variation',data_);
 assert r->>'after'='12000000',r;
 assert jsonb_array_length(pg_temp.pj('load')->'lines')=1;
 perform pg_temp.blocked('close_month','{}','pc_unresolved');
 r:=pg_temp.control('approve_change',jsonb_build_object('proposal',rid));
 perform pg_temp.blocked('approve_change',jsonb_build_object('proposal',rid),'stale');
 assert jsonb_array_length(pg_temp.pj('load')->'lines')=2;
 assert pg_temp.pj('load')#>>'{links,0,total}'='12000000';
 assert pg_temp.pf('load')#>>'{summary,0,posted_billing}'='10000000';
 assert public.projects_ppm(c,'ppm_load','{"day":"2026-01-31"}')#>>'{funds,0,budget}'='900000';
end $$;
rollback to base;
do $$
declare c uuid:=current_setting('demo.company')::uuid; t text:=current_setting('demo.node'); b jsonb; j jsonb; r jsonb; h jsonb;
  pid text:=current_setting('demo.project');
begin
 perform pg_temp.activate(); perform pg_temp.sign_line();
 j:=pg_temp.convert('invoice','INV',10000000,false);
 perform pg_temp.blocked('close_month','{}','pc_unresolved');
 perform pg_temp.pf('post',jsonb_build_object('journal_id',j#>'{documents,0,journal_id}'));
 j:=public.finance_workspace(c,'save','{"final":true,"document":{"source":"GL","kind":"manual","ref":"EXP","description":"Service",
 "unit":"BU1","day":"2026-01-05","party":"Test","lines":[
 {"codes":["01","01","500000","010","0001","00","00"],"dr":"600000","cr":"0","note":""},
 {"codes":["01","01","210101","010","0001","00","00"],"dr":"0","cr":"600000","note":""}]}}');
 perform pg_temp.blocked('close_month','{}','pc_unresolved');
 perform public.projects_ppm(c,'ppm_apply',jsonb_build_object('request_key','gl','rows',jsonb_build_array(
 jsonb_build_object('kind','gl','distribution',1,'journal_id',j->'id','day','2026-01-05','task',t,'ref','Assign'))));
 r:=public.projects_ppm(c,'ppm_load','{"day":"2026-01-31"}');
 b:=jsonb_build_object('movement',r#>'{holds,0,movement}','amount','600000',
   'asset','["01","01","100002","010","0001","00","00"]'::jsonb,
   'expense','["01","01","500000","010","0001","00","00"]'::jsonb);
 perform pg_temp.blocked('defer',b||'{"asset":["01","01","100002","010","0000","00","00"]}','project_segment');
 h:=pg_temp.control('defer',b);
 assert h->>'after'='600000',h;
 perform pg_temp.blocked('defer',b,'pc_limit');
 perform pg_temp.blocked('recognize',b,'pc_limit');
 perform pg_temp.blocked('complete_work','{}','pc_unresolved');
 perform pg_temp.pj_approve(pg_temp.pj_devices('execute','E',1,10));
 perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A',1,4));
 perform pg_temp.blocked('recognize',b,'pc_limit');
 perform pg_temp.convert('recognition','REC1',4000000);
 perform pg_temp.blocked('recognize',b,'pc_limit');
 h:=pg_temp.control('recognize',b||'{"amount":"240000"}');
 assert h->>'after'='360000',h;
 r:=public.projects_ppm(c,'ppm_load','{"day":"2026-01-31"}');
 assert r#>>'{portfolio,0,actual}'='600000' and r#>>'{portfolio,0,wip}'='360000'
   and r#>>'{contracts_cost,0,profit}'='3760000' and r#>>'{monthly,0,expensed}'='240000',r;
 perform pg_temp.control('undo_release',b||'{"amount":"240000"}');
 perform pg_temp.control('restore',b);
 perform pg_temp.control('defer',b);
 perform pg_temp.pj_approve(pg_temp.pj_devices('accept','A2',5,10));
 perform pg_temp.convert('recognition','REC2',6000000);
 perform pg_temp.control('complete_work');
 perform pg_temp.blocked('close_finance','{}','pc_sequence');
 perform pg_temp.control('close_month');
 perform pg_temp.blocked('close_finance','{}','pc_unresolved');
 perform pg_temp.blocked('recognize',b,'pc_period');
 begin
   perform public.projects_ppm(c,'ppm_apply',jsonb_build_object('request_key','frozen','rows',jsonb_build_array(
    jsonb_build_object('day','2026-01-09','kind','budget','amount','1','task',t,'revision',0,'ref','Frozen'))));
   raise exception 'approved while closed';
 exception when raise_exception then assert sqlerrm='pc_period',sqlerrm; end;
 perform pg_temp.control('reopen_month');
 perform pg_temp.control('recognize',b);
 h:=pg_temp.control('close_month');
 assert h#>>'{snapshot,cost_gap}'='0' and h#>>'{snapshot,rev_gap}'='0' and h#>>'{snapshot,profit}'='9400000',h;
 perform pg_temp.blocked('close_finance','{}','pc_review');
 perform pg_temp.control('close_finance','{"reviewed":true}');
 perform pg_temp.blocked('reopen_month','{}','pc_closed');
 perform pg_temp.control('reopen_finance'); perform pg_temp.control('reopen_month'); perform pg_temp.control('reopen_work');
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
 perform pg_temp.blocked('close_month','{}','access_denied');
 assert public.projects_ppm(c,'ppm_load','{"day":"2026-01-31"}')->'holds'='[]'::jsonb;
end $$;
rollback;
