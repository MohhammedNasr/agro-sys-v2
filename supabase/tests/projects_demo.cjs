// Local demonstration only. Start in the isolated development directory after
// tool/projects_flow_test.dart. No connection strings, role or SQL from HTTP.
'use strict'
const fs = require('node:fs')
const http = require('node:http')
const path = require('node:path')
const { call, open } = require('./projects_bridge.cjs')
const practice = process.argv.includes('--practice')
const meta = JSON.parse(fs.readFileSync(practice ? 'captures/practice.json' : 'captures/example.json', 'utf8'))
const root = path.resolve(practice ? '../ppm-practice-web' : process.argv.includes('--ppm') ? '../ppm-web' : '../projects-web')
const types = { '.html':'text/html; charset=utf-8','.js':'application/javascript','.css':'text/css',
  '.json':'application/json','.wasm':'application/wasm','.png':'image/png','.jpg':'image/jpeg',
  '.ttf':'font/ttf','.otf':'font/otf','.svg':'image/svg+xml','.ico':'image/x-icon' }
const port=practice ? 55566 : process.argv.includes('--ppm') ? 55565 : 55564
const host='127.0.0.1:'+port
async function main(){
  const db = await open(meta.database)
  const data = await call(db, meta.company, 'load', {project_id:meta.project})
  if(practice) {
    if(!data.contracts.some(c => c.id === meta.contract && c.reference === 'K1') ||
       !data.customers.some(c => c.id === meta.customer && c.profile?.code === 'C1')) throw Error('Expected training fixtures')
  } else if(!data.projects.some(p => p.id === meta.project && p.code === 'P1')) throw Error('Expected synthetic P1')
  const server = http.createServer(async (req,res) => {
    function send(status,value) {
      res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'})
      res.end(JSON.stringify(value))
    }
    if(req.headers.host !== host) return send(403,{})
    if(req.method==='POST'){
      if(req.headers.origin!=='http://'+host ||
        !['/rest/v1/rpc/projects_workspace','/rest/v1/rpc/projects_finance','/rest/v1/rpc/projects_ppm'].includes(req.url.split('?')[0]) ||
        !req.headers['content-type']?.startsWith('application/json')) return send(403,{})
      try {
        let body=''
        req.setEncoding('utf8')
        for await(const chunk of req){
          body+=chunk
          if(body.length > 405000) return send(413,{})
        }
        const {p_action:a,p_data:b}=JSON.parse(body)
        if (typeof a!=='string' || !b || typeof b!=='object') return send(400,{})
        return send(200, await call(db,meta.company,a,b))
      }catch(e){return send(400,{message:e.code === 'P0001' ? e.message : 'pf_rule',code:e.code||'400'})}
    }
    if(req.method!=='GET' && req.method!=='HEAD') return send(405,{})
    const url=req.url.split('?')[0]
    if(!/^\/[a-zA-Z0-9_./-]*$/.test(url) || url.includes('..') || url.includes('/.')) return send(404,{})
    const asset=path.resolve(root,url==='/'?'index.html':'.'+url)
    if(!asset.startsWith(root+path.sep) || !fs.statSync(asset,{throwIfNoEntry:false})?.isFile()) return send(404,{})
    res.writeHead(200,{'Content-Type':types[path.extname(asset)]||'application/octet-stream',
      'Cache-Control':'no-store','X-Frame-Options':'DENY'})
    fs.createReadStream(asset).pipe(res)
  })
  server.listen(port,'127.0.0.1',()=>console.log('Synthetic demo on http://'+host+'/'))
}
main().catch(err=>{console.error(err.message); process.exitCode=1})
