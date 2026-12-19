'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict');
const {createErpServer}=require('./render_http');
class HttpsError extends Error {constructor(code,message){super(message);this.code=code;}}
test('callable HTTP contract, authentication, role boundaries and maintenance',async t=>{
  const secret='test-maintenance-only-not-a-production-secret';
  let effects=0,maintenanceCalls=0;
  const requestLogs=[];
  const server=createErpServer({
    handlers:{eduEcho:async r=>({user:r.auth.uid,data:r.data}),
      eduOwner:async r=>{if(r.auth.token.role!=='owner')throw new HttpsError('permission-denied','Owner only.');effects++;return {saved:true};},
      eduFail:async()=>{throw Error('sensitive text');}},
    verifyToken:async token=>{
      if(token==='network-secret'){const e=Error('do not log secret');e.code='app/network-error';throw e;}
      if(token==='owner')return {uid:'a',role:'owner'};
      if(token==='student')return {uid:'b',role:'student'};
      throw Error('invalid or revoked');
    },HttpsError,maintenance:async()=>{maintenanceCalls++;},maintenanceToken:secret,
    origins:['https://example.test'],logRequest:e=>requestLogs.push(e)
  });
  await new Promise(r=>server.listen(0,'127.0.0.1',r));
  t.after(()=>new Promise(r=>server.close(r)));
  const root='http://127.0.0.1:'+server.address().port;
  async function req(path,{token,method='POST',body=JSON.stringify({data:{}}),origin,content='application/json'}={}){
    const res=await fetch(root+path,{method,headers:{'content-type':content,...(token?{authorization:'Bearer '+token}:{}),...(origin?{origin}:{})},
      ...(method==='POST'?{body}:{})});
    return {status:res.status,headers:res.headers,data:res.status===204?null:await res.json()};
  }
  assert.deepEqual((await req('/healthz',{method:'GET'})).data,{ok:true});
  assert.equal((await req('/api/eduEcho')).status,401);
  assert.equal((await req('/api/eduEcho',{token:'revoked'})).data.error.status,'UNAUTHENTICATED');
  const transient=await req('/api/eduOwner',{token:'network-secret'});
  assert.equal(transient.status,503);
  assert.equal(transient.data.error.status,'UNAVAILABLE');
  assert.equal(effects,0);
  const echo=await req('/api/eduEcho',{token:'student',body:'{"data":{"uid":"forged"}}'});
  assert.deepEqual(echo.data,{result:{user:'b',data:{uid:'forged'}}});
  assert.equal((await req('/api/eduOwner',{token:'student'})).status,403);
  assert.equal(effects,0);
  assert.equal((await req('/api/eduOwner',{token:'owner'})).status,200);
  assert.equal(effects,1);
  for(const path of ['/api/eduWeeklyFeeReminders','/api/eduReconcileStudentAccount','/api/eduEcho?x=1','/api/toString','/api/eduEcho/'])assert.equal((await req(path,{token:'owner'})).status,404);
  assert.equal((await req('/api/eduEcho',{method:'GET',token:'owner'})).status,400);
  assert.equal((await req('/api/eduEcho',{token:'owner',body:'{"data":{},"auth":{}}'})).status,400);
  assert.equal((await req('/api/eduEcho',{token:'owner',body:'{'})).status,400);
  assert.equal((await req('/api/eduEcho',{token:'owner',body:JSON.stringify({data:'x'.repeat(270000)})})).status,429);
  assert.equal((await req('/api/eduEcho',{token:'owner',content:'text/plain'})).status,400);
  const fail=await req('/api/eduFail',{token:'owner'});
  assert.equal(fail.status,500);assert.ok(!JSON.stringify(fail.data).includes('sensitive text'));
  assert.equal((await req('/api/eduEcho',{method:'OPTIONS',origin:'https://evil.test'})).status,403);
  const cors=await req('/api/eduEcho',{method:'OPTIONS',origin:'https://example.test'});
  assert.equal(cors.status,204);assert.equal(cors.headers.get('access-control-allow-origin'),'https://example.test');
  assert.equal((await req('/internal/maintenance',{token:'owner'})).status,403);
  assert.equal((await req('/internal/maintenance',{token:secret,origin:'https://example.test'})).status,403);
  assert.equal(maintenanceCalls,0);
  assert.equal((await req('/internal/maintenance',{token:secret})).status,200);
  assert.equal(maintenanceCalls,1);
  assert.ok(requestLogs.some(x=>x.route==='eduOwner'&&x.status===503&&x.stage==='auth'));
  assert.ok(requestLogs.some(x=>x.route==='eduOwner'&&x.status===200&&x.stage==='complete'&&typeof x.handlerMs==='number'));
  assert.ok(!JSON.stringify(requestLogs).includes('network-secret'));
  assert.ok(!JSON.stringify(requestLogs).includes('forged'));
  assert.ok(!JSON.stringify(requestLogs).includes('do not log secret'));
});
