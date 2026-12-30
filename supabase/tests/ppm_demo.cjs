// Enrich ONLY a successful, generated end-to-end database. No environment
// connection string or credentials for Supabase are used.
'use strict'
const fs=require('node:fs')
const path=require('node:path')
const assert=require('node:assert/strict')
const {connect,connections}=require('./projects_concurrency.cjs')
const read=f=>fs.readFileSync(path.join(__dirname,f),'utf8').replaceAll('\r','')
async function main(){
 const meta=JSON.parse(fs.readFileSync('captures/example.json','utf8'))
 assert.match(meta.database,/^pj_concurrency_[0-9a-f]{32}$/)
 const db=await connect(meta.database)
 const result=await db.query("select p.id from agronova_private.projects p join agronova_private.ppm_requests x using(company_id) where p.id=$1 and p.company_id=$2 and p.code='P1' and x.token='example-costs'",[meta.project,meta.company])
 assert.equal(result.rowCount,1,'Run the local PPM Flutter flow first')
 if((await db.query("select 1 from agronova_private.ppm_features where approval='Synthetic demo only'")).rowCount){
    console.log('Already prepared',meta.database);return
 }
 const shared=read('project_fixture.sql').split('do $fixture$')[0]
 const test=read('ppm.sql')
 const common=test.split('savepoint clean;')[0].replace('\\ir project_fixture.sql',()=>shared)
   .replace('\\ir asset_purchase_fixture.sql',()=>read('asset_purchase_fixture.sql'))
 assert.ok(common.includes('demo.t2')&&common.includes('pg_temp.pj('))
 await db.query(common)
 await db.query("select set_config('demo.node',$1,true),set_config('demo.project',$2,true),set_config('demo.line',$3,true)",[meta.node,meta.project,meta.line])
 const book=test.split(' book jsonb:=')[1].split(" a:=pg_temp.pp(pg_temp.inv('CIP-INV'")[0]
 assert.ok(book.includes('op_book_activate') && !book.includes('rollback'))
 await db.query("do $$ declare c uuid:=current_setting('demo.company')::uuid; book jsonb:="+book+"end $$;")
 await db.query("insert into ppm_features select current_setting('demo.company')::uuid,k,'Synthetic demo only' from unnest(array['trade','asset','methods','cip']) k")
 await db.query("select pg_temp.inv('DEMO-AP','1000000'),pg_temp.inv('DEMO-CIP','5000000','100002')")
 await db.query('commit')
 console.log('Prepared P2, TEST book, two AP distributions and local feature switches',meta.database)
}
main().catch(e=>{console.error(e.message,e.where||'');process.exitCode=1})
.finally(async()=>Promise.allSettled(connections.map(c=>c.end())))
