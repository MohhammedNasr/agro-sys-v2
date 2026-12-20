// Optional practice fixture. Run from the development cluster directory only.
// This helper is restricted to the local synthetic database of --practice.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const { randomUUID } = require('node:crypto')
const assert = require('node:assert/strict')
const { connect, connections, admin } = require('./projects_concurrency.cjs')
const { call } = require('./projects_bridge.cjs')

async function run() {
  const meta = JSON.parse(fs.readFileSync('captures/practice.json','utf8'))
  assert.match(meta.database,/^pj_concurrency_[0-9a-f]{32}$/)
  const db = await connect(meta.database)
  const company = meta.company
  const verified = await db.query(`select 1 from public.contracts k join agronova_private.finance_setup f
    on f.company_id=k.company_id where k.company_id=$1 and k.id=$2 and k.reference='K1'
    and k.title='Ten devices' and f.config#>>'{ledger,name}'='Test GL'`,[company,meta.contract])
  assert.equal(verified.rowCount,1,'Expected training company')
  if (!(await db.query("select to_regprocedure('agronova_private.project_load_before_planning(uuid,uuid,date)') f")).rows[0].f) {
    await db.query(fs.readFileSync(path.resolve(__dirname,'../migrations/20261218000000_project_task_plans.sql'),'utf8'))
    if ((await db.query("select to_regprocedure('agronova_private.ppm_report(uuid,date)') f")).rows[0].f) {
      await db.query(fs.readFileSync(path.resolve(__dirname,'../migrations/20261218000800_project_planning.sql'),'utf8'))
    }
  }
  await db.query('begin')
  try {
    await db.query("set local role authenticated")
    await db.query("select set_config('request.jwt.claim.sub',$1,true)",[admin])
    const rpc = (action,body) => call(db,company,action,{request_key:randomUUID(), ...body})
    const app=await rpc('load',{})
    assert.equal(app.planning_version,1)
    const contract=app.contracts.find(x=>x.reference==='K2')
    if (app.projects.some(p=>p.code==='PLAN-10') || !contract || contract.project_id) {
      console.log('Planning enabled. Existing projects and links preserved.')
      await db.query('rollback')
      return
    }
    const { id:project_id }=await rpc('project_create',{
      code:'PLAN-10',name:'Pivot installation · تدريب على التخطيط',unit:'BU1',segment:'0001',
      manager_id:meta.admin,accountant_id:meta.admin,start_date:'2026-01-01',end_date:'2026-12-31',cutover:'2026-01-01',
    })
    const contract_id=contract.id
    await rpc('link_contract',{project_id,contract_id,customer_id:meta.customer,site:'HQ',total:'10000000'})
    const { id:line_id }=await rpc('line_create',{project_id,contract_id,code:'01',name:'Installation',
      uom:'device',quantity:'10',price:'1000000',obligation:'Installation'})
    const day=n=>'2026-01-'+String(n).padStart(2,'0')
    const amounts=(a,b)=>[{day:day(a),value:'4'},{day:day(b),value:'6'}]
    for(const [name,weight,first,last,plan_method,plan_entries,device_role] of [
      ['01 · تجهيز الموقع',20,1,5,'time',[],'stage'],
      ['02 · تركيب الهيكل الميكانيكي',35,5,20,'quantity',amounts(12,20),'stage'],
      ['03 · التوصيلات الكهربائية',20,10,20,'time',[],'stage'],
      ['04 · الاختبارات والتشغيل',15,15,26,'milestone',[
        {day:day(15),name:'Inspection · الفحص',value:'30'},
        {day:day(26),name:'Commissioning · التشغيل',value:'70'}],'stage'],
      ['05 · التسليم النهائي للعميل',10,26,31,'quantity',amounts(27,31),'delivery'],
    ]) await rpc('node_create',{project_id,kind:'task',name,weight,owner_id:meta.admin,start_date:day(first),
      end_date:day(last),method:'devices',target:10,line_id,device_role,plan_method,plan_entries,calendar:'daily'})
    const check=await rpc('load',{project_id,day:day(15)})
    assert.equal(check.nodes.length,5)
    assert.deepEqual(check.nodes.map(x=>x.planned_pct),[100,40,50,30,0])
    assert.equal(check.progress.planned_pct,48.5)
    assert.equal(check.progress.executed_pct,0)
    assert.equal(check.lines[0].target,10)
    assert.equal(check.events.length,0)
    assert.equal(check.projects.find(x=>x.id===project_id).state,'draft')
    await db.query('commit')
    console.log('PLAN-10 ready. Jan 15 planned 48.5%, executed 0%, 10 unique devices. No approval or posting.')
  } catch(e) {
    await db.query('rollback')
    throw e
  }
}
run().catch(err=>{console.error(err.message,err.where||'');process.exitCode=1})
  .finally(()=>Promise.allSettled(connections.map(db=>db.end())))
