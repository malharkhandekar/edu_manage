'use strict';
// Firebase callable-compatible transport. The actual ERP handlers retain all
// existing role, permission, institute and session checks.
const {createServer}=require('node:http');
const {timingSafeEqual}=require('node:crypto');
const {performance}=require('node:perf_hooks');
const status={
  'cancelled':499,'unknown':500,'invalid-argument':400,'deadline-exceeded':504,
  'not-found':404,'already-exists':409,'permission-denied':403,'resource-exhausted':429,
  'failed-precondition':400,'aborted':409,'out-of-range':400,'unimplemented':501,
  'internal':500,'unavailable':503,'data-loss':500,'unauthenticated':401
};
const MAX_BODY=256*1024;
function equal(a,b){
  if(typeof a!=='string'||typeof b!=='string')return false;
  const x=Buffer.from(a),y=Buffer.from(b);
  return x.length===y.length&&timingSafeEqual(x,y);
}
function send(res,code,body){
  if(res.destroyed||res.writableEnded)return;
  res.writeHead(code,{'Content-Type':'application/json; charset=utf-8',
    'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'});
  res.end(JSON.stringify(body));
}
function error(res,code,message){
  send(res,status[code]??500,{error:{status:code.toUpperCase().replace(/-/g,'_'),message}});
}
function body(req){
  return new Promise((resolve,reject)=>{
    let size=0,parts=[],exceeded=false;
    req.on('data',chunk=>{
      size+=chunk.length;
      if(size>MAX_BODY){exceeded=true;parts=[];}
      else if(!exceeded)parts.push(chunk);
    });
    req.on('end',()=>{
      if(exceeded)return reject(new Error('size'));
      try{
        const v=JSON.parse(Buffer.concat(parts).toString('utf8'));
        if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).length!==1||!Object.hasOwn(v,'data'))throw Error('envelope');
        resolve(v.data);
      }catch(_){reject(new Error('json'));}
    });
    req.on('error',reject);
    req.on('aborted',()=>reject(Error('aborted')));
  });
}
// Only known transient verifier failures are reported as unavailable. Unknown,
 // invalid, revoked and disabled identities continue to fail closed.
const transientVerificationCodes=new Set([
  'app/network-error','app/network-timeout','auth/internal-error',
  'auth/too-many-requests','auth/quota-exceeded','ETIMEDOUT','ECONNRESET',
  'EAI_AGAIN','ECONNREFUSED','UNAVAILABLE','DEADLINE_EXCEEDED'
]);
function verificationUnavailable(e){
  return transientVerificationCodes.has(e?.code) || e?.code===14 || e?.code===4;
}
function createErpServer({handlers,verifyToken,HttpsError,maintenance,maintenanceToken,origins=[],verifyAppCheck,
  logRequest=event=>console.info(JSON.stringify(event))}){
  // Pilot-level concurrency and per-identity throttles, not a durable DDoS shield.
  let active=0,maintaining=false;
  const buckets=new Map();
  function allowed(uid){
    const now=Date.now();
    for(const [key,v] of buckets)if(v.until<=now)buckets.delete(key);
    let b=buckets.get(uid);
    if(!b){if(buckets.size>=3000)return false;b={until:now+60000,count:0};buckets.set(uid,b);}
    return ++b.count<=180;
  }
  const server=createServer({maxHeaderSize:16384,requestTimeout:30000,headersTimeout:15000},async(req,res)=>{
    const path=req.url,origin=req.headers.origin;
    if(origin){
      if(!origins.includes(origin)){error(res,'permission-denied','Origin not allowed.');return;}
      res.setHeader('Access-Control-Allow-Origin',origin);
      res.setHeader('Vary','Origin');
      res.setHeader('Access-Control-Allow-Headers','Authorization, Content-Type, X-Firebase-AppCheck, Firebase-Instance-ID-Token');
      res.setHeader('Access-Control-Allow-Methods','POST, GET, OPTIONS');
    }
    if(path==='/healthz'&&req.method==='GET'){send(res,200,{ok:true});return;}
    const match=/^\/api\/(edu[A-Za-z0-9]+)$/.exec(path??'');
    const handler=match&&Object.hasOwn(handlers,match[1])?handlers[match[1]]:null;
    if(req.method==='OPTIONS'&&origin&&handler){res.writeHead(204);res.end();return;}
    if(path==='/internal/maintenance'){
      if(req.method!=='POST'||origin||!maintenance||!maintenanceToken||
        !equal(req.headers.authorization,'Bearer '+maintenanceToken)){
        error(res,'permission-denied','Maintenance not authorized.');return;
      }
      if(maintaining){error(res,'aborted','Maintenance already running.');return;}
      maintaining=true;
      try{await maintenance();send(res,200,{result:{ok:true}});}
      catch(_){console.warn('ERP maintenance needs retry.');error(res,'internal','Maintenance needs retry.');}
      finally{maintaining=false;}
      return;
    }
    if(!handler){error(res,'not-found','ERP endpoint not found.');return;}
    const started=performance.now();
    let verificationMs=null,handlerMs=null,stage='validation';
    // Log only registered route name, status, stage and elapsed times. Never
    // include identity, request body, headers, credentials, or raw error text.
    res.once('finish',()=>{
      try{logRequest({event:'erp_request',route:match[1],status:res.statusCode,
        stage,ms:Math.round(performance.now()-started),verificationMs,handlerMs});}catch(_){}
    });
    if(req.method!=='POST'){error(res,'invalid-argument','Use POST.');return;}
    if(!/^application\/json(?:\s*;|$)/i.test(req.headers['content-type']??'')){
      error(res,'invalid-argument','JSON required.');return;
    }
    const auth=/^Bearer ([^\s]+)$/.exec(req.headers.authorization??'');
    if(!auth||auth[1].length>8192){error(res,'unauthenticated','Sign in again.');return;}
    if(active>=24){res.setHeader('Retry-After','10');error(res,'resource-exhausted','Server busy. Retry shortly.');return;}
    active++;
    try{
      let token,app;
      stage='auth';
      const verificationStarted=performance.now();
      try{
        token=await verifyToken(auth[1]);
        if(!token||typeof token.uid!=='string'||!token.uid)throw Error('identity');
        if(verifyAppCheck)app=await verifyAppCheck(req.headers['x-firebase-appcheck']);
      }catch(e){
        if(verificationUnavailable(e)){
          error(res,'unavailable','Login verification is temporarily unavailable. Please retry shortly.');
        }else{
          error(res,'unauthenticated','Session is invalid or expired. Sign in again.');
        }
        return;
      }finally{verificationMs=Math.round(performance.now()-verificationStarted);}
      if(!allowed(token.uid)){res.setHeader('Retry-After','60');error(res,'resource-exhausted','Too many requests. Retry in one minute.');return;}
      stage='body';
      let data;
      try{data=await body(req);}catch(e){error(res,e.message==='size'?'resource-exhausted':'invalid-argument','Invalid or oversized request.');return;}
      stage='handler';
      const handlerStarted=performance.now();
      let result;
      try{result=await handler({data,auth:{uid:token.uid,token},app,rawRequest:req});}
      finally{handlerMs=Math.round(performance.now()-handlerStarted);}
      stage='complete';
      send(res,200,{result:result??null});
    }catch(e){
      if(e instanceof HttpsError&&Object.hasOwn(status,e.code)){
        // Only intentional, existing handler messages; do not expose raw stack/details.
        error(res,e.code,e.message);
      }else{
        console.warn('ERP handler failed.');
        error(res,'internal','Request could not finish. Refresh and retry.');
      }
    }finally{active--;}
  });
  server.maxConnections=100;
  return server;
}
module.exports={createErpServer};
