const { test } = require('node:test');
const assert = require('node:assert/strict');
const tutorials = require('../api/tutorials.js');

test('video catalog requires an authenticated user and never redirects or caches credentials', async (t) => {
  const token = 'Bearer ' + 'x'.repeat(30);
  const original = process.env.AGRO_TUTORIALS;
  t.after(() => {
    if (original === undefined) delete process.env.AGRO_TUTORIALS;
    else process.env.AGRO_TUTORIALS = original;
  });
  process.env.AGRO_TUTORIALS = '[{"title":"تسجيل الدخول"}]';
  const send = async (authorization,method='GET') => {
    const res = {
      headers: {},
      setHeader(key,value){this.headers[key]=value;},
      status(code){this.code=code;return this;},
      json(body){this.body=body;},
      end(){},
    };
    await tutorials({method, headers:{authorization}},res);
    assert.match(res.headers['Cache-Control'],/no-store/);
    if (res.code !== 200) assert.equal(res.body,undefined);
    return res;
  };
  let reply, entry = null, workspace = {member:{id:"example"}};
  const verify = t.mock.method(global,'fetch',async (url,config) => {
    if(url.pathname==='/rest/v1/rpc/catalog_entry') {
      assert.equal(config.headers.authorization,token);
      assert.deepEqual(JSON.parse(config.body),{p_action:'context'});
      return Response.json(entry);
    }
    if(url.pathname==='/rest/v1/rpc/workspace_snapshot') {
      assert.equal(config.headers.authorization,token);
      assert.deepEqual(JSON.parse(config.body),{p_preferred:null,p_claim:false});
      return Response.json(workspace);
    }
    assert.equal(url.pathname,'/auth/v1/user');
    assert.equal(config.redirect,'error');
    assert.equal(config.headers.authorization,token);
    return reply;
  });
  assert.equal((await send('')).code,401);
  assert.equal((await send(token,'POST')).code,405);
  assert.equal(verify.mock.calls.length,0);
  reply = new Response(null,{status:401});
  assert.equal((await send(token)).code,401);
  reply = Response.json({id:'guest',is_anonymous:true});
  assert.equal((await send(token)).code,403);
  reply = Response.json({id:'demo'});
  assert.deepEqual((await send(token)).body,[{title:'تسجيل الدخول'}]);
  reply = Response.json({id:'demo'});
  workspace = null;
  assert.equal((await send(token)).code,403);
  process.env.AGRO_TUTORIALS = JSON.stringify(['finance','entry-item','login','entry-asset','entry-labels','entry-serial','entry-register','contracts','entry-other','manager-item','manager-asset','manager-quantity','manager-edit','manager-print','manager-csv','manager-cost','manager-specs','manager-pages','manager-cleanup','manager-other'].map(slug=>({slug})));
  reply = Response.json({id:'demo'});
  entry = {active:true};
  assert.deepEqual((await send(token)).body,[{slug:'entry-item'},{slug:'entry-asset'},{slug:'entry-labels'},{slug:'entry-serial'},{slug:'entry-register'}]);
  reply = Response.json({id:'demo'});
  entry = {active:true, manager:true};
  assert.deepEqual((await send(token)).body.map(item => item.slug),
    ['manager-item','manager-asset','manager-quantity','manager-edit','manager-print','manager-csv','manager-cost','manager-specs','manager-pages','manager-cleanup']);
  reply = Response.json({id:'demo'});
  entry = {active:false, manager:true};
  assert.equal((await send(token)).code,403);
  workspace = {member:{id:"example"}};
  reply = Response.json({id:'demo'});
  const full = (await send(token)).body.map(v => v.slug);
  assert.ok(full.includes('manager-pages'));
  assert.equal(full.some(slug => slug.startsWith('entry-')), false);
  reply = Response.json({id:'demo'});
  delete process.env.AGRO_TUTORIALS;
  assert.equal((await send(token)).code,503);
});
