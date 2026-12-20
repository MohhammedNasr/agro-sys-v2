// Flutter integration test bridge. Only disposable databases generated here.
'use strict'
const { prepare, connect, connections, dbName, admin } = require('./projects_concurrency.cjs')
async function call(db, company, action, data) {
  const name = action === 'ar_documents' ? 'finance_ar'
    : action.startsWith('ppm_') ? 'projects_ppm' : action.startsWith('pf_') ? 'projects_finance' : 'projects_workspace'
  const { rows } = await db.query('select public.' + name + '($1,$2,$3) result', [company, action, data])
  return rows[0].result
}
async function open(database) {
  if (!/^pj_concurrency_[0-9a-f]{32}$/.test(database)) throw Error('Sandbox database required')
  const db = await connect(database)
  await db.query("set role authenticated")
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [admin])
  return db
}
// Spare contracts for the two-contract exercise. Keep P1 at four approved
// devices so the live reconciliation stays inspectable.
async function extraContracts(db, demo) {
  await db.query('begin')
  try {
    await db.query("select set_config('request.jwt.claim.sub',$1,true)", [admin])
    for (const [code,title] of [['K2','Pump installation'],['K3','Field services']]) {
      const id=require('node:crypto').randomUUID()
      await db.query("select public.create_contract($1,$2,$3,$4,'Test Customer','installation','active','Test project','2026-01-01','2026-12-31')",
        [id,demo.company,code,title])
      if (code==='K2') {
        await db.query(`insert into agronova_private.install_pivots(company_id,contract_id,code,installed,installed_on)
          select $1,$2,'P'||lpad(i::text,2,'0'),true,date '2026-01-05' from generate_series(1,10) i`, [demo.company,id])
      }
    }
    await db.query('commit')
  } catch (err) {
    await db.query('rollback')
    throw err
  }
}
async function main() {
  const [database, company, action, encoded] = process.argv.slice(2)
  if (database === 'new') {
    const { demo, db } = await prepare(false, false, false, true)
    await extraContracts(db,demo)
    return { database: dbName, ...demo }
  }
  return call(await open(database), company, action, JSON.parse(Buffer.from(encoded,'base64').toString()))
}
module.exports = {open, call, extraContracts}
if (require.main === module) main().then(result => console.log(JSON.stringify(result))).catch(err => {
  console.error(err.message, err.where || '')
  process.exitCode = 1
}).finally(async () => Promise.allSettled(connections.map(c => c.end())))
