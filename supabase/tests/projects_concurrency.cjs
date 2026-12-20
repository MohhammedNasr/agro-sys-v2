// Run from the isolated development cluster directory, with pg installed
// there and .dev-password present. No connection string or remote target.
// Creates one fresh, uniquely named database and leaves it for inspection.
'use strict'
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const { randomUUID } = require('node:crypto')
const { setTimeout: delay } = require('node:timers/promises')
const { Client } = require(require.resolve('pg', { paths: [process.cwd()] }))

const root = path.resolve(__dirname, '..')
const read = file => fs.readFileSync(path.join(root, file), 'utf8').replaceAll('\r', '')
const dbName = 'pj_concurrency_' + randomUUID().replaceAll('-', '')
const connections = []
const admin = '00000000-0000-0000-0000-000000000001'
const other = '00000000-0000-0000-0000-000000000002'

async function connect(database) {
  const client = new Client({
    host: '127.0.0.1', port: 55563, user: 'pgdev', database,
    password: fs.readFileSync('.dev-password', 'utf8').trim(),
    ssl: false, connectionTimeoutMillis: 5000, statement_timeout: 15000,
  })
  await client.connect()
  connections.push(client)
  const { rows: [server] } = await client.query(`
    select host(inet_server_addr()) as host, inet_server_port() as port,
           current_user as actor, current_database() as db`)
  assert.deepEqual(server, { host: '127.0.0.1', port: 55563, actor: 'pgdev', db: database })
  return client
}

async function prepare(workOnly, secondAdmin = true, regression = false, createInUI = false) {
  const names = fs.readdirSync(path.join(root, 'migrations'))
    .filter(f => f.endsWith('.sql') && (!workOnly || f.slice(0, 14) <= '20261217001400')).sort()
  if (!workOnly) assert(names.some(f => f.startsWith('20261217001500')), 'Missing Projects finance migration')
  const server = await connect('postgres')
  const target = regression ? 'pj_rehearsal_' + randomUUID().replaceAll('-', '') : dbName
  await server.query('create database ' + target)
  if (secondAdmin) console.log('Isolated concurrency database', target)
  const db = await connect(target)
  // The disposable cluster already owns its three Supabase roles.
  const setup = read('tests/local.sh').split("<<'SQL'\n")[1].split('\nSQL\n')[0]
  await db.query(setup.replace(/^create role .*;$/gm, ''))
  for (const file of names) {
    if (!regression || file.slice(0,14) < '20261217001400') await db.query(read('migrations/' + file))
  }
  await db.query(read('bootstrap.sql')
    .replace('replace-me@example.invalid', 'admin@example.test')
    .replace('Replace with administrator name', 'Administrator')
    .replace('Replace with company name', 'Main Workspace')
    .replace('REPLACE-ME', 'MAIN'))
  if (regression) return { db, names, read }
  // Use exactly the same synthetic, transaction-scoped setup as projects.sql.
  const fixture = read('tests/project_fixture.sql')
  await db.query('begin;\n' + (createInUI
    ? fixture.split('  p:=pg_temp.pj(')[0]+'end $fixture$;'
    : fixture))
  const { rows: [demo] } = await db.query(`
    select current_setting('demo.company') as company, current_setting('demo.project',true) as project,
      current_setting('demo.line',true) as line, current_setting('demo.node',true) as node,
      current_setting('demo.contract') as contract, current_setting('demo.customer') as customer,
      current_setting('demo.admin') as admin, current_setting('demo.units')::jsonb as units`)
  if (secondAdmin) await db.query(`insert into public.employees(id,company_id,user_id,name,email,role)
    values(gen_random_uuid(),$1,$2,'Second approver','manager@example.test','admin')`, [demo.company, other])
  await db.query('commit')
  return { db, demo }
}

async function main() {
  const workOnly = process.argv.includes('--work-only')
  const { db, demo } = await prepare(workOnly)
  const users = await Promise.all([admin, other].map(async uid => {
    const client = await connect(dbName)
    await client.query('set role authenticated')
    await client.query("select set_config('request.jwt.claim.sub',$1,false)", [uid])
    return client
  }))
  async function rpc(client, action, body = {}) {
    const fn = action.startsWith('ppm_') ? 'projects_ppm' : action.startsWith('pf_') ? 'projects_finance' : 'projects_workspace'
    const data = { project_id: demo.project, request_key: randomUUID(), ...body }
    const { rows } = await client.query(`select public.${fn}($1,$2,$3) result`, [demo.company, action, data])
    return rows[0].result
  }
  const call = (action, body) => rpc(users[0], action, body)
  const submit = async body => call('event_submit', await call('event_save', body))

  // Hold the exact company lock until both independent transactions are
  // waiting. A sequential run or a skipped lock must fail the test.
  async function race(action, payloads, acceptableFailures = []) {
    await db.query('begin')
    await db.query('select pg_advisory_xact_lock(hashtextextended($1,119))', [demo.company])
    const pending = Promise.allSettled(users.map((u, i) => rpc(u, action, payloads[i])))
    let waiting = 0
    try {
      for (let i = 0; i < 120 && waiting < 2; i++) {
        const { rows } = await db.query(`
          select count(distinct pid)::int as waiting from pg_locks
          where locktype='advisory' and not granted and pid=any($1::int[])`, [users.map(u => u.processID)])
        waiting = rows[0].waiting
        if (waiting < 2) await delay(20)
      }
    } finally {
      await db.query('commit')
    }
    const results = await pending
    const failures = results.filter(x => x.status === 'rejected').map(x => x.reason.message)
    assert.equal(waiting, 2, action + ' did not queue both workers: ' + failures.join(', '))
    assert.ok(failures.length < 2 && failures.every(e => acceptableFailures.includes(e)),
      action + ' failed: ' + failures.join(', '))
    console.log('PASS', action, 'two queued sessions,', 2 - failures.length, 'successes', failures)
    return results
  }

  if (!workOnly) {
    const scope = {task:demo.node,day:'2026-01-10'}
    await call('ppm_apply',{rows:[{...scope,kind:'budget',ref:'Jan',amount:'1000000',revision:0,control:'block'}]})
    const orders = ['PR-A','PR-B'].map(ref=>({rows:[{...scope,ref,kind:'reserve',units:'8',price:'100000',
      description:'Pump service',expense:['01','01','500000','010','0001','00','00']}]}))
    const raceResult = await race('ppm_apply',orders,['ppm_funds'])
    assert.equal(raceResult.filter(x=>x.status==='fulfilled').length,1)
    const funds = (await call('ppm_load',{day:'2026-01-31'})).funds[0]
    assert.equal(Number(funds.available),200000)
    console.log('PASS blocking control 10000 less one 8000 reservation')
    const rule = {
      effective: '2026-01-01', billing: 'signed', formula: 'percent', repeat: 'once', percent: '100',
      revenue: 'deferred', evidence: 'accept', currency: 'EGP', accountant_id: demo.admin,
      reviewer_id: demo.admin, policy: 'Synthetic concurrency scenario',
      revenueAccount: ['01','01','400000','010','0001','00','00'],
      deferredAccount: ['01','01','210101','010','0001','00','00'],
    }
    const saved = await call('pf_rule_save', { line_id: demo.line, rule })
    await call('pf_rule_approve', { id: saved.id, version: saved.version })
  }
  const signature = await submit({
    kind: 'signed', line_id: demo.line, day: '2026-01-02', reference: 'S1', evidence: 'Test contract',
  })
  const signed = await race('event_approve', [signature, signature], ['stale'])
  assert.equal(signed.filter(x => x.status === 'fulfilled').length, 1)
  const facts = await call('load')
  assert.equal(facts.events.filter(x => x.kind === 'signed' && x.state === 'approved').length, 1)

  if (!workOnly) {
    const evaluate = { line_id: demo.line, day: '2026-01-02' }
    await race('pf_evaluate', [evaluate, evaluate])
    const { proposals } = await call('pf_load')
    assert.equal(proposals.length, 1)
    const [proposal] = proposals
    assert.equal(proposal.state, 'reserved')
    assert.equal(proposal.kind, 'invoice')
    assert.equal(proposal.amount, '10000000')
    const requests = ['RACE1', 'RACE2'].map(number => ({
      id: proposal.id, version: proposal.version, day: evaluate.day, number,
      description: 'Synthetic invoice', request_key: randomUUID(),
    }))
    const executed = await race('pf_execute', requests, ['stale', 'pf_stale', 'pf_changed'])
    const winner = executed.findIndex(r => r.status === 'fulfilled')
    const retry = await rpc(users[winner], 'pf_execute', requests[winner])
    assert.deepEqual(retry, executed[winner].value)
    const docs = await db.query(`select amount::text,kind,journal_id from agronova_private.ar_documents
      where company_id=$1`, [demo.company])
    assert.deepEqual(docs.rows, [{ amount: '10000000', kind: 'invoice', journal_id: null }])
    const state = await call('pf_load')
    assert.equal(state.proposals.length, 1)
    assert.equal(state.links.length, 1)
    assert.equal(state.links[0].proposal_id, proposal.id)
    console.log('PASS one reservation, one draft invoice, one source link, replay stable')
  }

  const competing = []
  for (const reference of ['WORK1', 'WORK2']) {
    competing.push(await submit({
      kind: 'execute', node_id: demo.node, day: '2026-01-10', unit_ids: demo.units.slice(0, 6),
      reference, evidence: 'Different reports of the same units',
    }))
  }
  const approved = await race('event_approve', competing, ['project_device'])
  assert.equal(approved.filter(x => x.status === 'fulfilled').length, 1)
  const work = await call('load')
  assert.equal(work.lines[0].executed_qty, 6)
  assert.equal(work.lines[0].accepted_qty, 0)
  assert.equal(work.events.filter(x => x.kind === 'execute' && x.state === 'approved').length, 1)
  console.log('PASS two event references, six distinct executed devices, no assumed acceptance')
}

module.exports = { prepare, connect, connections, dbName, admin }
if (require.main === module) main().catch(err => {
  console.error('FAIL', err.message, err.where || '')
  process.exitCode = 1
}).finally(async () => {
  await Promise.allSettled(connections.map(client => client.end()))
})
