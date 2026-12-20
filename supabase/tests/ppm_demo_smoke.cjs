// Rollback previews against the isolated demo. No company, credential,
// or host parameter can be supplied to this client.
'use strict'
const assert = require('node:assert/strict')
const { randomUUID } = require('node:crypto')
const host = 'http://127.0.0.1:55565'
async function rpc(action, body) {
  const response = await fetch(host+'/rest/v1/rpc/projects_ppm', {
    method:'POST',redirect:'error',headers:{'content-type':'application/json',origin:host},
    body:JSON.stringify({p_action:action,p_data:body}),
  })
  const data=await response.json()
  assert.ok(response.ok, JSON.stringify(data))
  return data
}
async function run(){
  const day='2026-01-31'
  const snapshot=()=>rpc('ppm_load',{day})
  const before=await snapshot()
  assert.equal(before.ledger.name,'Test GL')
  assert.equal(before.portfolio.find(x=>x.project==='P1').profit,800000)
  const task=before.tasks.find(x=>x.project==='P1').id
  const next=before.tasks.find(x=>x.project==='P2').id
  function invoice(number,splits,capital=false){
    const i=before.invoices.find(x=>x.number===number)
    assert.ok(i,number)
    return {kind:'ap',day:i.day,ref:'TEST-'+number,invoice:i.id,invoice_version:i.version,distribution:i.distribution,splits,capital}
  }
  const rows=[invoice('DEMO-AP',[{task,amount:'600000'},{task:next,amount:'400000'}]),
    invoice('DEMO-CIP',[{task,amount:'5000000'}],true)]
  const result=await rpc('ppm_preview',{request_key:randomUUID(),rows})
  assert.equal(result.preview,true)
  assert.deepEqual(result.rows.map(x=>x.result?.amount),[1000000,5000000],JSON.stringify(result))
  const after=await snapshot()
  assert.deepEqual(after.invoices,before.invoices)
  assert.deepEqual(after.costs,before.costs)
  assert.deepEqual(after.events,before.events)
  const html=await (await fetch(host+'/')).text()
  assert.ok(html.includes('flutter_bootstrap.js'))
  for(const path of ['/main.dart.js','/flutter_bootstrap.js','/canvaskit/canvaskit.wasm']){
    const response=await fetch(host+path,{method:'HEAD'})
    assert.equal(response.status,200,path)
  }
  console.log('PASS local web shell, JS, CanvasKit, AP and CIP previews, both invoices unchanged')
}
run().catch(e=>{console.error(e.message);process.exitCode=1})
