import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile,readdir} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {prepareCompanyRecord} from '../src/company-access.js';
import {validateBackup} from '../src/data.js';
import {APPLICATION_STATUSES,COMPANY_CATEGORIES} from '../src/company-options.js';

test('private company aggregates migrate existing histories and isolate every API',async t=>{
 const db=new PGlite(),alice='11111111-1111-4111-8111-111111111111',bob='22222222-2222-4222-8222-222222222222';
 const as=async user=>{await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user]);await db.exec('set role authenticated');};
 const save=(record,user=alice)=>db.query('select public.save_company_record($1::jsonb,$2)',[JSON.stringify(record),user]);
 const list=async()=> (await db.query("select * from public.directory_companies('',500)")).rows.map(r=>r.record);
 const page=async(query={})=>(await db.query('select public.directory_page($1::jsonb,1,50) result',[JSON.stringify(query)])).rows[0].result;
 const summary=async()=>(await db.query("select public.directory_summary('2026-12-30') result")).rows[0].result;
 const app=(id,status='Applied')=>({id,status,role:'Engineer',notes:'Private notes',priority:'High',followupDate:'2026-12-01',extra:{jobDescription:'Build apps'},methods:[{id:'m',type:'linkedin_apply',reference:'https://linkedin.com/jobs/view/1',date:'2026-12-01',notes:''}]});
 try{
  await db.exec(`create role anon;create role authenticated;create schema auth;create publication supabase_realtime;
   create table auth.users(id uuid primary key,email text,raw_user_meta_data jsonb not null default '{}');
   create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
   grant usage on schema auth to authenticated,anon;
   create schema storage;grant usage on schema storage to authenticated,anon;
   create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
   create table storage.objects(id uuid default gen_random_uuid() primary key,bucket_id text,name text);
   alter table storage.objects enable row level security;grant select,insert,update,delete on storage.objects to authenticated;
   create function storage.foldername(text) returns text[] language sql immutable as $$select string_to_array($1,'/')$$;
   insert into auth.users values('${alice}','alice@example.com','{"full_name":"Alice"}'),('${bob}','bob@example.com','{"full_name":"Bob"}');`);
  const directory=new URL('../supabase/migrations/',import.meta.url);
  for(const file of (await readdir(directory)).filter(f=>f.endsWith('.sql')&&f<'202612180014').sort())await db.exec(await readFile(new URL(file,directory),'utf8'));
  // Codes must migrate by label even if a deployment used different lookup IDs.
  await db.exec('update public.company_categories set id=id+20;update public.application_statuses set id=id+20;');
  await as(alice);
  const aliceApp=crypto.randomUUID(),bobApp=crypto.randomUUID();
  await save({id:'original',name:'Alice company',country:'India',category:'Information Technology',applications:[app(aliceApp)],contacts:[{id:'a',name:'Alice contact',kind:'linkedin',linkedin:'https://linkedin.com/in/alice'},{id:'r',kind:'reference',name:'Alice referrer'}]});
  await save({id:'untouched',name:'Alice only',applications:[],contacts:[]});
  await as(bob);
  await save({id:'original',name:'Alice company',applications:[app(bobApp,'Interview')],contacts:[{id:'b',name:'Bob contact'}]},bob);
  await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub','',false)");
  await db.exec(await readFile(new URL('202612180014_private_company_records.sql',directory),'utf8'));
  await db.exec(await readFile(new URL('202612180015_hardcoded_company_options.sql',directory),'utf8'));
  await as(alice);

  await t.test('lookup tables are removed and database validation matches hardcoded dropdowns',async()=>{
   for(const table of ['application_statuses','company_categories'])assert.equal((await db.query('select to_regclass($1) t',['public.'+table])).rows[0].t,null);
   assert.equal((await db.query("select to_regprocedure('public.app_lookups()') t")).rows[0].t,null);
   await db.exec('reset role');
   for(const [fn,options] of [['application_status_options',APPLICATION_STATUSES],['company_category_options',COMPANY_CATEGORIES]]){
    const rows=(await db.query(`select id::text,name from careerdesk_internal.${fn}()`)).rows;
    assert.deepEqual(rows,options);
   }
   await as(alice);
   await assert.rejects(save({id:'bad-category',name:'Invalid category',category:'Unknown'}),/Unknown company category/);
   const before=(await list()).find(c=>c.id==='untouched');
   await save({...before,category_id:'2',category:'Pharmacy'});
   const record=(await list()).find(c=>c.id==='untouched');assert.equal(record.category,'Pharmacy');assert.equal(record.category_id,'2');
   assert.equal((await page({category_id:'2'})).total,1);
   await save({...record,category_id:'',category:''});
   assert.equal((await page({category_id:'2'})).total,0);
  });

  await t.test('migration stores JSON and status on companies and retires the old tables',async()=>{
   const original=(await list()).find(c=>c.id==='original');
   assert.equal(original.category,'Information Technology');assert.equal(original.category_id,'1');
   assert.equal(original.applications[0].application_status_id,'3');
   assert.equal(original.applications.length,1);assert.equal(original.applicationId,aliceApp);
   assert.equal(original.contacts.length,2);assert.equal(original.contacts[0].kind,'linkedin');
   const raw=(await db.query("select * from public.companies where id='original'")).rows[0];
   assert.equal(raw.application_status,'Applied');assert.equal(raw.contacts.length,1);assert.equal(raw.references.length,1);
   assert.equal(raw.applications[0].methods[0].type,'linkedin_apply');
   for(const table of ['applications','contacts','references'])assert.equal((await db.query('select to_regclass($1) t',['public.'+table])).rows[0].t,null);
   await assert.rejects(db.query('select * from careerdesk_company_archive.contacts'),/permission denied/);
   validateBackup({format:'career-desk',version:2,companies:await list()});
  });

  await t.test('other users see only their migrated copies through direct reads, pages, summaries and exports',async()=>{
   await as(bob);const rows=await list();assert.equal(rows.length,1);assert.notEqual(rows[0].id,'original');
   assert.equal(rows[0].ownerId,bob);assert.equal(rows[0].applicationId,bobApp);assert.equal(rows[0].contacts[0].name,'Bob contact');
   assert.equal((await db.query('select * from public.companies')).rows.length,1);
   for(const scope of [undefined,'personal','tracked'])assert.equal((await page({ids:['original'],scope})).total,0);
   assert.equal((await summary()).companyCount,1);assert.equal((await summary()).referenceCount,0);
   await assert.rejects(save({id:'original',name:'Forged',applications:[],contacts:[]},bob),/Only the creator/);
   await assert.rejects(db.query("select public.delete_company_record('original',1,$1)",[bob]),/Only the creator/);
   await assert.rejects(db.query('select public.delete_application($1,1,$2)',[aliceApp,bob]),/not found/);
   await assert.rejects(save({id:'forged',name:'Forged'},alice),/Authentication required/);
   await as(alice);
  });

  await t.test('edits, contact removals, status filters, search, due rows and stale writes use the aggregate',async()=>{
   const before=(await list()).find(c=>c.id==='original');
   await save(prepareCompanyRecord({...before,status:'Interview',notes:'Updated notes',contacts:before.contacts.filter(p=>p.kind==='reference')}));
   const current=(await list()).find(c=>c.id==='original');
   assert.equal(current.status,'Interview');assert.equal(current.contacts.length,1);assert.equal(current.notes,'Updated notes');
   assert.equal((await page({search:'Alice referrer',status:'Interview',hasContacts:true})).total,1);
   assert.equal((await page({status:'Applied'})).total,0);
   const result=await summary();assert.equal(result.companyCount,2);assert.equal(result.dueCount,1);assert.equal(result.dueRows[0].notes,'Updated notes');
   assert.equal(result.contactCount,0);assert.equal(result.referenceCount,1);
   await assert.rejects(save(prepareCompanyRecord({...before,name:'Stale'})),/DATA_CONFLICT/);
   await assert.rejects(save({...current,contacts:[{id:'invalid',name:'',kind:'contact'}]}),/Invalid contact/);
   await assert.rejects(save({...current,applications:[app(crypto.randomUUID(),'invalid')]}),/Unknown application status/);
  });

  await t.test('multiple applications and methods survive merges, restore and versioned deletion',async()=>{
   const before=(await list()).find(c=>c.id==='original'),secondId=crypto.randomUUID();
   await save({...before,applications:[app(secondId,'Offer')]});
   let current=(await list()).find(c=>c.id==='original');assert.equal(current.applications.length,2);assert.equal(current.status,'Offer');
   await save(prepareCompanyRecord({...current,address:'New address'}));
   current=(await list()).find(c=>c.id==='original');assert.equal(current.status,'Offer');assert.equal(current.address,'New address');
   await assert.rejects(save({...current,applications:[app(secondId),app(secondId)]}),/Duplicate application IDs/);
   await db.query("select public.save_company_batch($1::jsonb,$2,'restore')",[JSON.stringify([{...before,contacts:[{id:'restored',name:'Restored contact'}],applications:[]}]),alice]);
   current=(await list()).find(c=>c.id==='original');assert.equal(current.applications.length,2);assert.equal(current.contacts.length,2);
   const second=current.applications.find(a=>a.id===secondId);
   await assert.rejects(db.query('select public.delete_application($1,999,$2)',[secondId,alice]),/DATA_CONFLICT/);
   await db.query('select public.delete_application($1,$2,$3)',[secondId,second.version,alice]);
   current=(await list()).find(c=>c.id==='original');assert.equal(current.applications.length,1);assert.equal(current.status,'Interview');
   assert.equal(current.applications[0].methods[0].type,'linkedin_apply');
   await assert.rejects(save(before),/DATA_CONFLICT/);
  });

  await t.test('bounded batch saves remain atomic and company archival is private',async()=>{
   await assert.rejects(db.query("select public.save_company_batch($1::jsonb,$2,'merge')",[JSON.stringify([{id:'batch-good',name:'Good',applications:[]},{id:'batch-bad',name:'Bad',applications:[app(crypto.randomUUID(),'invalid')]}]),alice]),/Unknown application status/);
   assert.equal((await page({ids:['batch-good']})).total,0);
   const before=(await list()).find(c=>c.id==='original');
   await db.query('select public.delete_company_record($1,$2,$3)',[before.id,before.companyVersion,alice]);
   assert.equal((await page({ids:['original']})).total,0);assert.equal((await page({ids:['original'],scope:'personal'})).total,1);
   const archived=(await list()).find(c=>c.id==='original');await save({...archived,restoreCompany:'true'});
   assert.equal((await page({ids:['original']})).total,1);
   await as(bob);assert.equal((await list()).length,1);
   await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub','',false)");await db.exec('set role anon');
   await assert.rejects(db.query('select public.directory_summary()'),/permission denied/);
  });
 }finally{await db.close();}
});
