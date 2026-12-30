// Baseline + migration rehearsal on a disposable, locally generated database.
'use strict'
const assert = require('node:assert/strict')
const {prepare, connections} = require('./projects_concurrency.cjs')
async function run() {
  const {db, names, read} = await prepare(false,false,true)
  const fixture = read('tests/project_fixture.sql')
  // pg clients don't interpret psql's nested relative includes.
  const testSql = file => read('tests/'+file)
    .replace(/^\\ir ([a-z0-9_]+\.sql)$/gm, (_, child) => testSql(child))
  const marker = '  p:=pg_temp.pj('
  assert.ok(fixture.includes(marker))
  await db.query('begin;\n'+fixture.split('create function pg_temp.pj(')[0]+
    'do $fixture$'+fixture.split('do $fixture$')[1].split(marker)[0]+'end $fixture$;')
  await db.query(`do $$
    declare c uuid:=current_setting('demo.company')::uuid; saved jsonb;
    begin
      saved:=public.finance_ar(c,'ar_save',jsonb_build_object('customer_id',current_setting('demo.customer'),
        'customer_version',1,'body','{"kind":"invoice","number":"KEEP","day":"2026-01-01","due":"2026-02-01","amount":"10000","description":"Test only","site":"HQ","account":["01","01","400000","010","0001","00","00"]}'::jsonb));
      perform public.finance_ar(c,'ar_complete',saved);
    end $$;commit;`)
  async function inventory(){
    const rows={}
    for(const table of ['public.contracts','agronova_private.install_pivots','agronova_private.install_documents',
      'agronova_private.ar_customers','agronova_private.ar_documents','agronova_private.finance_journals']) {
      rows[table]=(await db.query('select count(*)::int n, md5(jsonb_agg(to_jsonb(t) order by id)::text) fingerprint from '+table+' t')).rows[0]
    }
    return rows
  }
  const before=await inventory()
  for (const file of names.filter(x=>x.slice(0,14)>='20261217001400')) await db.query(read('migrations/'+file))
  assert.deepEqual(await inventory(),before)
  console.log('PASS migration rehearsal, unchanged counts and row fingerprints',before)
  assert.equal((await db.query('select count(*)::int n from agronova_private.project_proposals')).rows[0].n,0)
  console.log('PASS no automatic historical proposals')
  assert.ok((await db.query("select to_regnamespace('net') is null and to_regnamespace('vault') is null ok")).rows[0].ok)
  console.log('Server version', (await db.query('select version()')).rows[0].version)
  console.log('Migrations', names.length)
  // Rehearse the PPM upgrade independently on a live-shaped, synthetic
  // project with an approved rule, execution facts, AR source and posted GL.
  const old=(await prepare(false,false,true)).db
  for(const file of names.filter(x=>x.startsWith('20261217001') && x.slice(0,14)>='20261217001400')) await old.query(read('migrations/'+file))
  const helpers=read('tests/project_finance.sql').split('set local role authenticated;')[0].replace('\\ir project_fixture.sql',()=>fixture)
  await old.query(helpers+`
    select pg_temp.activate();
    select pg_temp.sign_line();
    select pg_temp.convert('invoice','BEFORE-PPM',10000000);
    select pg_temp.pj_approve(pg_temp.pj_devices('execute','OLD',1,6));
    commit;`)
  async function snapshot(){
    const result={}
    for (const table of ['projects','project_contracts','contract_lines','wbs_nodes','progress_events','project_rules',
        'project_proposals','project_ar_sources','ar_documents','finance_journals','install_pivots']){
      // Compare every pre-upgrade field. New baseline columns must be the
      // time-based defaults, checked separately below.
      const row = table==='wbs_nodes'
        ? "(to_jsonb(t)-'plan_method'-'plan_entries'-'stage_line_id')"
        : table==='project_rules' ? "(to_jsonb(t)-'superseded_by'-'override_reason')" : 'to_jsonb(t)'
      result[table]=(await old.query('select count(*)::int n, md5(jsonb_agg('+row+' order by '+row+'::text)::text) fingerprint from agronova_private.'+table+' t')).rows[0]
      assert.ok(result[table].n>0,table)
    }
    return result
  }
  const prior=await snapshot()
  await old.query(read('migrations/20261218000000_project_task_plans.sql'))
  assert.deepEqual(await snapshot(),prior)
  assert.equal((await old.query("select to_regprocedure('public.projects_ppm(uuid,text,jsonb)') f")).rows[0].f,null)
  console.log('PASS standalone planning upgrade with unchanged project, AR and GL rows')
  for(const file of names.filter(x=>x.slice(0,14)>'20261218000000')) await old.query(read('migrations/'+file))
  assert.deepEqual(await snapshot(),prior)
  assert.equal((await old.query("select count(*)::int n from agronova_private.wbs_nodes where plan_method<>'time' or plan_entries<>'[]' or stage_line_id is not null")).rows[0].n,0)
  assert.equal((await old.query('select count(*)::int n from agronova_private.project_rules where superseded_by is not null or override_reason is not null')).rows[0].n,0)
  assert.equal((await old.query('select count(*)::int n from agronova_private.ppm_movements')).rows[0].n,0)
  console.log('PASS populated Projects upgrade, 11 matching tables and zero automatic cost rows')
  // Use another clean database so rehearsal data cannot affect the suites.
  const fresh=await prepare(false,false,true)
  for (const file of names.filter(x=>x.slice(0,14)>='20261217001400')) {
    await fresh.db.query(read('migrations/'+file))
    if(file.startsWith('20261218000000')) {
      await fresh.db.query(read('tests/project_planning.sql').replace('\\ir project_fixture.sql',()=>fixture))
      console.log('PASS planning and delivery without PPM')
    }
  }
  for(const test of ['contract_register','installations','installation_reports','installation_digest','finance',
    'asset_books','asset_integrity','projects','project_draft_links','project_finance','project_controls','project_planning','ppm','phase_1','workspace_pages','site_workforce','caravan_register']){
    let sql=testSql(test+'.sql')
    if(test==='project_controls') sql=read('tests/project_finance.sql').split('set local role authenticated;')[0]
      .replace('\\ir project_fixture.sql',()=>fixture)+sql
    if(test==='installation_digest') sql=sql.replace(/^select .*as can_run_mock .*$/m,'').replace(/^\\(if :can_run_mock|endif)$/gm,'')
    try { await fresh.db.query(sql); console.log('PASS',test) }
    catch(e){ console.error('FAIL',test); throw e }
  }
}
run().catch(e=>{ console.error(e.message,e.where || '', e.detail || ''); process.exitCode=1 })
  .finally(async()=>Promise.allSettled(connections.map(c=>c.end())))
