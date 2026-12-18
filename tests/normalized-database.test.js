import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile,readdir} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test('historical normalized migration 004/005, permissions, profiles and retryable imports',async t=>{
 const db=new PGlite(),alice='11111111-1111-4111-8111-111111111111',bob='22222222-2222-4222-8222-222222222222';
 const as=async user=>{await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user]);await db.exec('set role authenticated');};
 const save=(row,user=bob)=>db.query('select public.save_company_record($1::jsonb,$2)',[JSON.stringify(row),user]);
 const list=async()=> (await db.query("select * from public.directory_companies('',500)")).rows.map(r=>r.record);
 const entry=(id,more={})=>({id,name:'Company '+id,status:'Applied',contacts:[],extra:{},...more});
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
  const migrationDirectory=new URL('../supabase/migrations/',import.meta.url);
  const files=(await readdir(migrationDirectory)).filter(f=>f.endsWith('.sql')&&f<'202612180006').sort();
  for(const file of files){
   await db.exec('reset role');await db.exec(await readFile(new URL(file,migrationDirectory),'utf8'));
   if(file.startsWith('202612180003')){
    await as(alice);await db.query('select public.save_companies($1::jsonb,false,0,$2)',[JSON.stringify([entry('old',{notes:'Alice private',contacts:[{id:'c',name:'Alice recruiter'},{id:'r',name:'Alice referral',kind:'reference'}],extra:{Secret:'Alice extra'}})]),alice]);
    await as(bob);await db.query('select public.save_companies($1::jsonb,false,0,$2)',[JSON.stringify([entry('ref:old',{sharedOwnerId:alice,sharedCompanyId:'old',notes:'Bob private',contacts:[{id:'b',name:'Bob contact'}]})]),bob]);
   }
  }
  const companyId=alice+':old';await as(bob);
  await t.test('migration separates existing business data and removes active workspace/state tables',async()=>{
   assert.equal((await db.query("select to_regclass('public.workspaces') as t")).rows[0].t,null);
   assert.equal((await db.query("select to_regclass('public.directory_state') as t")).rows[0].t,null);
   const c=(await list()).find(c=>c.id===companyId);assert.equal(c.notes,'Bob private');assert.equal(c.contacts[0].name,'Bob contact');
   assert.equal((await db.query('select * from public.applications')).rows.length,1);
   assert.equal((await db.query('select * from public.contacts')).rows[0].name,'Bob contact');
   assert.equal((await db.query('select * from public."references"')).rows.length,0);
   const publicRow=(await db.query('select * from public.companies where id=$1',[companyId])).rows[0];
   assert.equal(publicRow.notes,undefined);assert.equal(publicRow.contacts,undefined);assert.equal(publicRow.source_data.Secret,undefined);
   await assert.rejects(db.query('select * from careerdesk_legacy.companies'),/permission denied/);
   await db.exec('reset role');
   assert.equal((await db.query("select has_table_privilege('authenticated','careerdesk_legacy.companies','select') as allowed")).rows[0].allowed,false);
   assert.equal((await db.query("select * from pg_publication_tables where pubname='supabase_realtime' and schemaname='careerdesk_legacy'")).rows.length,0);
   await as(bob);
  });
  await t.test('profiles store email/phone/avatar path privately; member directory exposes names only',async()=>{
   const rows=(await db.query('select * from public.profiles')).rows;assert.equal(rows.length,1);assert.equal(rows[0].email,'bob@example.com');
   await db.query("select public.update_profile('Robert','+91 9876543210','',$1)",[bob]);
   assert.equal((await db.query('select phone from public.profiles')).rows[0].phone,'+91 9876543210');
   const members=(await db.query('select * from public.directory_members(null)')).rows;assert.equal(members.length,1);assert.equal(members[0].id,bob);assert.ok(members.every(m=>!m.email&&!m.phone&&!m.avatar_path));
   await assert.rejects(db.query("select public.update_profile('Forged','','',$1)",[alice]),/Authentication required/);
   await db.exec('reset role');await db.query("update auth.users set email='newbob@example.com' where id=$1",[bob]);await as(bob);
   assert.equal((await db.query('select email,display_name from public.profiles')).rows[0].email,'newbob@example.com');
   assert.equal((await db.query('select display_name from public.profiles')).rows[0].display_name,'Robert');
  });
  await t.test('private avatar files cannot be uploaded, read, selected or deleted for another user',async()=>{
   const path=bob+'/photo.png';await db.query("insert into storage.objects(bucket_id,name) values('profile-pictures',$1)",[path]);
   await db.query("select public.update_profile('Robert','123',$1,$2)",[path,bob]);
   assert.equal((await db.query('select avatar_path from public.profiles')).rows[0].avatar_path,path);
   await assert.rejects(db.query("insert into storage.objects(bucket_id,name) values('profile-pictures',$1)",[alice+'/forged.png']),/row-level security/);
   await as(alice);assert.equal((await db.query('select * from storage.objects')).rows.length,0);
   await assert.rejects(db.query("select public.update_profile('Alice','',$1,$2)",[path,alice]),/own folder/);
   assert.equal((await db.query('delete from storage.objects where name=$1 returning *',[path])).rows.length,0);
   await db.query("insert into storage.objects(bucket_id,name) values('profile-pictures',$1)",[alice+'/own.png']);
   await assert.rejects(db.query('update storage.objects set name=$1 where name=$2',[bob+'/forged.png',alice+'/own.png']),/row-level security/);
   await as(bob);
  });
  await t.test('one company supports multiple applications and private contacts/references/timeline',async()=>{
   const first=(await list()).find(c=>c.id===companyId),newId=crypto.randomUUID();
   await save({...first,applications:[{id:newId,role:'Backend Engineer',status:'Interview',notes:'Second application',priority:'High',extra:{}}],contacts:[...first.contacts,{id:'b-ref',kind:'reference',name:'Bob referral',role:'Former colleague'}],updates:[{id:crypto.randomUUID(),kind:'note',message:'Discussed a referral'}]});
   const c=(await list()).find(c=>c.id===companyId);assert.equal(c.applications.length,2);assert.equal(c.role,'Backend Engineer');
   assert.equal((await db.query('select * from public."references"')).rows[0].name,'Bob referral');
   assert.ok((await db.query('select * from public.company_updates')).rows.some(u=>u.message==='Discussed a referral'));
   await as(alice);const a=(await list()).find(c=>c.id===companyId);assert.equal(a.notes,'Alice private');assert.equal(a.contacts.length,2);assert.equal(a.applications.length,1);
   assert.ok(!(await db.query('select * from public.company_updates')).rows.some(u=>u.message==='Discussed a referral'));await as(bob);
  });
  await t.test('only the creator changes public fields, and stale private edits are rejected',async()=>{
   const before=(await list()).find(c=>c.id===companyId);await save({...before,name:'Forged name',applications:[{...before.applications[0],notes:'Updated Bob notes'}]});
   assert.equal((await db.query('select name from public.companies where id=$1',[companyId])).rows[0].name,'Company old');
   await assert.rejects(save({...before,applications:[{...before.applications[0],notes:'Stale'}]}),/DATA_CONFLICT/);
   await assert.rejects(db.query('select public.delete_company_record($1,1,$2)',[companyId,bob]),/Only the creator/);
   for(const table of ['companies','applications','contacts','"references"','company_updates','profiles'])await assert.rejects(db.query(`delete from public.${table}`),/permission denied/);
  });
  await t.test('a newly created application cannot be overwritten by an older empty editor',async()=>{
   await as(alice);await save(entry('empty-shared',{applications:[],status:'Not applied'}),alice);await as(bob);
   const empty=(await list()).find(c=>c.id==='empty-shared');assert.equal(empty.applicationId,'');
   await save({...empty,applications:[{id:crypto.randomUUID(),status:'Applied',notes:'First device',extra:{}}]});
   await assert.rejects(save({...empty,applications:[{id:crypto.randomUUID(),status:'Interview',notes:'Stale device',extra:{}}]}),/DATA_CONFLICT/);
   assert.equal((await db.query("select count(*)::int n from public.applications where company_id='empty-shared'")).rows[0].n,1);
  });
  await t.test('bounded import receipts prevent duplicate saves after lost responses; a failed batch rolls back only itself',async()=>{
   const job=crypto.randomUUID(),batch=crypto.randomUUID(),records=[entry('new-a'),entry('new-b')];
   await db.query("select public.begin_import($1,3,'merge',$2)",[job,bob]);
   const append=(rows,id=batch)=>db.query('select public.append_import_batch($1,$2,$3::jsonb,$4)',[job,id,JSON.stringify(rows),bob]);
   await append(records);await append(records);assert.equal((await db.query('select processed_rows from public.imports where id=$1',[job])).rows[0].processed_rows,2);
   await assert.rejects(append([entry('bad',{status:'invalid'})],crypto.randomUUID()),/check constraint/);
   assert.equal((await db.query("select * from public.companies where id='bad'")).rows.length,0);
   assert.equal((await db.query("select * from public.companies where id='new-a'")).rows.length,1);
   await append([entry('new-c')],crypto.randomUUID());await db.query('select public.complete_import($1,$2)',[job,bob]);
   await db.query('select public.complete_import($1,$2)',[job,bob]);assert.equal((await db.query('select * from public.applications where company_id=$1',['new-a'])).rows.length,1);
  });
  await t.test('removing a public company preserves another user’s private history',async()=>{
   await as(alice);const c=(await list()).find(c=>c.id===companyId);await db.query('select public.delete_company_record($1,$2,$3)',[companyId,c.companyVersion,alice]);
   await as(bob);assert.ok((await list()).find(c=>c.id===companyId).deletedAt);assert.equal((await db.query('select * from public.contacts where company_id=$1',[companyId])).rows.length,1);
   assert.equal((await db.query('select * from public.applications where company_id=$1',[companyId])).rows.length,2);
  });
  await t.test('normalized imports and reads support more than one API page without making empty applications',async()=>{
   const id=crypto.randomUUID();await db.query("select public.begin_import($1,1001,'merge',$2)",[id,bob]);
   for(let i=0;i<1001;i+=200){const records=Array.from({length:Math.min(200,1001-i)},(_,n)=>entry('bulk-'+String(i+n).padStart(6,'0'),{applications:[],status:'Not applied'}));await db.query('select public.append_import_batch($1,$2,$3::jsonb,$4)',[id,crypto.randomUUID(),JSON.stringify(records),bob]);}
   await db.query('select public.complete_import($1,$2)',[id,bob]);let after='',count=0;
   while(true){const rows=(await db.query('select * from public.directory_companies($1,500)',[after])).rows;count+=rows.filter(r=>r.id.startsWith('bulk-')).length;if(rows.length<500)break;after=rows.at(-1).id;}
   assert.equal(count,1001);assert.equal((await db.query("select count(*)::int n from public.applications where company_id like 'bulk-%'")).rows[0].n,0);
  });
  await t.test('anonymous callers cannot read private data, avatars, or the authenticated company directory',async()=>{
   await db.exec('reset role;set role anon');for(const table of ['companies','applications','contacts','"references"','company_updates','profiles'])await assert.rejects(db.query(`select * from public.${table}`),/permission denied/);
   await assert.rejects(list(),/permission denied/);await assert.rejects(db.query('select * from storage.objects'),/permission denied/);
  });
 }finally{await db.close();}
});
