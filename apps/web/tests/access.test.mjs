import test from 'node:test';
import assert from 'node:assert/strict';
import {chromium} from '@playwright/test';
import {build,preview} from 'vite';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
test('synthetic admin session requires an active database role before loading orders',async()=>{
 const outDir=await mkdtemp(join(tmpdir(),'gas-connect-access-'));
 let server,browser;
 try{
 await build({publicDir:false,logLevel:'silent',define:{__ROLE__:'"admin"','import.meta.env.VITE_SUPABASE_URL':'"http://127.0.0.1:54321"','import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY':'"sb_publishable_synthetic"'},build:{outDir}});
 server=await preview({build:{outDir},preview:{host:'127.0.0.1',port:0}});
 browser=await chromium.launch({channel:process.env.BROWSER_CHANNEL||'msedge'});
 const page=await browser.newPage();
 const id='11111111-1111-4111-8111-111111111111';
 const token=['eyJhbGciOiJIUzI1NiJ9',Buffer.from(JSON.stringify({sub:id,exp:Math.floor(Date.now()/1000)+3600})).toString('base64url'),'synthetic'].join('.');
 let permitted=false,reads=0;
 await page.route('http://127.0.0.1:54321/**',async route=>{
 const path=new URL(route.request().url()).pathname;
 let payload;
 if(path==='/auth/v1/token')payload={access_token:token,refresh_token:'synthetic',token_type:'bearer',expires_in:3600,user:{id,email:'admin@example.test',user_metadata:{role:'admin'},app_metadata:{},aud:'authenticated'}};
 else if(path==='/rest/v1/user_roles')payload=permitted?[{role:'admin'}]:[];
 else if(path==='/rest/v1/orders'){reads++;payload=[{public_code:'DEMO-42',status:'bidding_open'}]}
 else payload={};
 await route.fulfill({json:payload});
 });
 await page.goto('http://127.0.0.1:'+server.httpServer.address().port);
 await page.getByLabel('Email address').fill('admin@example.test');
 await page.getByLabel('Password').fill('Synthetic-passphrase');
 await page.getByRole('button',{name:'Sign in'}).click();
 await page.getByRole('heading',{name:'Access unavailable'}).waitFor();
 assert.equal(reads,0);
 permitted=true;await page.reload();
 await page.getByText('public code: DEMO-42').waitFor();
 assert.equal(reads,1);
 }finally{await browser?.close();await server?.close();await rm(outDir,{recursive:true,force:true})}
});
