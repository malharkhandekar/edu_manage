'use strict';
const {initializeApp,cert}=require('firebase-admin/app');
const {getAuth}=require('firebase-admin/auth');
const {getFirestore}=require('firebase-admin/firestore');
const {getAppCheck}=require('firebase-admin/app-check');
const {HttpsError}=require('firebase-functions/v2/https');
const register=require('./functions_core');
const {createErpServer}=require('./render_http');
const {createMaintenance}=require('./render_maintenance');

function start(){
  const local=process.env.ERP_RENDER_EMULATOR==='true';
  let app;
  if(local){
    if(process.env.RENDER==='true'||process.env.FIREBASE_SERVICE_ACCOUNT_JSON)
      throw Error('Emulator cannot run with hosted credentials.');
    process.env.FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099';
    process.env.FIRESTORE_EMULATOR_HOST='127.0.0.1:8080';
    process.env.GCLOUD_PROJECT='demo-edumanage';
    app=initializeApp({projectId:'demo-edumanage'});
  }else{
    if(process.env.FIREBASE_AUTH_EMULATOR_HOST||process.env.FIRESTORE_EMULATOR_HOST)
      throw Error('Live backend must not use Emulator hosts.');
    const projectId=process.env.ERP_FIREBASE_PROJECT_ID;
    if(!projectId||projectId.startsWith('demo-'))throw Error('Set ERP_FIREBASE_PROJECT_ID.');
    if(projectId==='edu-manage-9679c'&&process.env.ERP_ALLOW_LIVE_FIREBASE!=='true')
      throw Error('Verify staging first; existing live project is blocked by default.');
    let key;
    try{key=JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON??'');}catch(_){throw Error('Set valid service account JSON as a secret.');}
    if(key.type!=='service_account'||key.project_id!==projectId)throw Error('Service account and project must match.');
    app=initializeApp({projectId,credential:cert(key)});
  }
  const db=getFirestore(app),auth=getAuth(app),hooks={};
  const wrap=kind=>(_options,handler)=>({kind,handler});
  const api=register({onCall:wrap('callable'),onDocumentWritten:wrap('trigger'),
    onSchedule:wrap('schedule'),HttpsError,db,auth,maintenanceHooks:hooks});
  const handlers=Object.fromEntries(Object.entries(api).filter(([_,v])=>v.kind==='callable').map(([name,v])=>[name,v.handler]));
  const secret=process.env.ERP_MAINTENANCE_TOKEN;
  if(secret&&secret.length<32)throw Error('Maintenance secret must have at least 32 characters.');
  const maintenance=secret?createMaintenance({db,archiveAccount:hooks.archiveAccount,
    reminders:api.eduWeeklyFeeReminders.handler}):undefined;
  const origins=(process.env.ERP_ALLOWED_ORIGINS??'').split(',').map(x=>x.trim()).filter(Boolean);
  if(origins.some(x=>{try{const u=new URL(x);return u.origin!==x||u.protocol!=='https:';}catch(_){return true;}}))
    throw Error('Allowed web origins must be exact HTTPS origins.');
  const server=createErpServer({handlers,verifyToken:t=>auth.verifyIdToken(t,true),HttpsError,
    maintenance,maintenanceToken:secret,origins,
    verifyAppCheck:process.env.ERP_REQUIRE_APP_CHECK==='true'?async t=>{
      if(!t)throw Error('App Check required');
      return getAppCheck(app).verifyToken(t);
    }:undefined});
  const port=local?8787:Number(process.env.PORT??10000);
  server.listen(port,local?'127.0.0.1':'0.0.0.0',()=>console.log('EduManage ERP API listening. '+Object.keys(handlers).length+' callable routes.'));
  process.on('SIGTERM',()=>server.close(()=>db.terminate().finally(()=>process.exit(0))));
}
try{start();}catch(_){console.error('ERP startup failed. Verify required project, secret and environment settings; no credentials are logged.');process.exitCode=1;}
