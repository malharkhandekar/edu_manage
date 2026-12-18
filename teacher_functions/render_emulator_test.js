'use strict';
// Run only with fresh demo-edumanage Auth + Firestore emulators and local
// Render-compatible server; never accepts any live API endpoint.
const {spawnSync}=require('node:child_process');
const path=require('node:path');
(async()=>{
  if(!process.env.ERP_MAINTENANCE_TOKEN||process.env.ERP_MAINTENANCE_TOKEN.length<32)
    throw Error('Set the same local test maintenance token in both terminals.');
  const health=await fetch('http://127.0.0.1:8787/healthz');
  if(!health.ok)throw Error('Start the local Render-compatible server first.');
  for(const file of ['emulator_security_test.js','emulator_day5_test.js','emulator_day6_test.js']){
    const result=spawnSync(process.execPath,[path.join(__dirname,file)],{stdio:'inherit',
      env:{...process.env,ERP_TEST_RENDER:'1'}});
    if(result.status!==0)throw Error(file+' failed.');
  }
  console.log('PASS: Day 4, 5 and 6 tests via Render-compatible HTTP transport.');
})().catch(e=>{console.error(e.message);process.exitCode=1;});
