import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

test('shared directory: public companies, private tracking, users, safe uploads and permissions', async t => {
  const db=new PGlite(),alice='11111111-1111-4111-8111-111111111111',bob='22222222-2222-4222-8222-222222222222';
  const row=(id,extra={})=>({id,name:'Acme',website:'https://acme.example',email:'jobs@acme.example',status:'Interview',contacts:[{id:'alice-person',name:'Alice private recruiter'}],notes:'Alice private note',extra:{Secret:'Alice extra'},...extra});
  const as=async user=>{await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user]);await db.exec('set role authenticated');};
  const save=async(user,rows,rev)=>db.query('select public.save_companies($1::jsonb,false,$2,$3)',[JSON.stringify(rows),rev,user]);
  const directory=async()=> (await db.query("select * from public.directory_companies('',500)")).rows;
  const globalRevision=async()=> (await db.query('select public.directory_revision() as n')).rows[0].n;
  try{
    await db.exec(`create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key,raw_user_meta_data jsonb not null default '{}');
      create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
      grant usage on schema auth to anon,authenticated;
      insert into auth.users values('${alice}','{"full_name":"Alice"}'),('${bob}','{"full_name":"Bob"}');`);
    for(const file of ['202612180001_career_desk.sql','202612180002_large_uploads.sql'])await db.exec(await readFile(new URL(`../supabase/migrations/${file}`,import.meta.url),'utf8'));
    await as(alice);await save(alice,[row('legacy')],0);
    await db.exec('reset role');await db.exec(await readFile(new URL('../supabase/migrations/202612180003_shared_directory_users.sql',import.meta.url),'utf8'));
    await as(bob);await db.query('select public.workspace_revision($1)',[bob]);
    await t.test('a second user sees existing companies, but not the contributor’s personal fields',async()=>{
      const list=await directory();assert.equal(list.length,1);
      const c=list[0].record;assert.equal(c.name,'Acme');assert.equal(c.email,'jobs@acme.example');
      assert.equal(c.ownerId,alice);assert.equal(c.contributorName,'Alice');assert.equal(c.status,'Not applied');
      assert.deepEqual(c.contacts,[]);assert.deepEqual(c.extra,{});assert.equal(c.notes,undefined);
      assert.equal((await db.query('select * from public.companies')).rows.length,0);
      await assert.rejects(db.query('select * from careerdesk_private.directory_records'),/permission denied/);
    });
    await t.test('personal tracking is private and does not overwrite the original company',async()=>{
      await save(bob,[row('ref:test',{sharedOwnerId:alice,sharedCompanyId:'legacy',notes:'Bob private note',status:'Applied',contacts:[{id:'bob-person',name:'Bob contact'}],extra:{Secret:'Bob extra'}})],0);
      assert.equal((await directory()).length,1);
      const b=(await directory())[0].record;assert.equal(b.notes,'Bob private note');assert.equal(b.status,'Applied');assert.equal(b.contacts[0].name,'Bob contact');
      await as(alice);const a=(await directory())[0].record;
      assert.equal(a.notes,'Alice private note');assert.equal(a.status,'Interview');assert.equal(a.contacts[0].name,'Alice private recruiter');
      await assert.rejects(save(bob,[row('forged')],1),/Authentication required/);
    });
    await t.test('owner edits update public fields while other users retain their private progress',async()=>{
      const before=await globalRevision();await save(alice,[row('legacy',{name:'Acme Updated'})],1);assert.ok(await globalRevision()>before);
      await as(bob);const c=(await directory())[0].record;
      assert.equal(c.name,'Acme Updated');assert.equal(c.notes,'Bob private note');assert.equal(c.status,'Applied');
      await save(bob,[row('legacy',{name:'Bob company',notes:'Bob only',contacts:[],extra:{}})],1);
      const list=await directory();assert.equal(list.length,2);assert.notEqual(list[0].id,list[1].id);
    });
    await t.test('members expose display names and contribution counts, without account emails',async()=>{
      const members=(await db.query('select * from public.directory_members(null)')).rows;
      assert.deepEqual(members.map(m=>m.display_name),['Alice','Bob']);assert.deepEqual(members.map(m=>Number(m.company_count)),[1,1]);
      assert.ok(members.every(m=>!Object.hasOwn(m,'email')));
      await assert.rejects(db.query("update public.profiles set display_name='Forged'"),/permission denied/);
      await db.exec('reset role');const before=await globalRevision();
      await db.query("update auth.users set raw_user_meta_data='{"+'"full_name":"Robert"'+"}' where id=$1",[bob]);
      await as(bob);assert.ok(await globalRevision()>before);
      assert.equal((await db.query('select display_name from public.profiles where id=$1',[bob])).rows[0].display_name,'Robert');
    });
    await t.test('bulk restore changes only the current user’s contributions and retains others',async()=>{
      const id=crypto.randomUUID();await db.query('select public.begin_company_upload($1,0,2,$2)',[id,bob]);
      assert.equal((await directory()).length,2);
      await db.query('select public.finish_company_upload($1,$2)',[id,bob]);
      const list=await directory();assert.equal(list.length,1);assert.equal(list[0].record.name,'Acme Updated');
      assert.equal(list[0].record.status,'Not applied');assert.equal(list[0].record.notes,undefined);
      await db.query('select public.cleanup_company_uploads($1)',[bob]);
      assert.equal((await directory()).length,1);
      await as(alice);assert.equal((await directory())[0].record.notes,'Alice private note');
    });
    await t.test('the shared API paginates a full directory without exposing contributor notes',async()=>{
      const id=crypto.randomUUID();await db.query('select public.begin_company_upload($1,17874,2,$2)',[id,alice]);
      for(let i=0;i<17874;i+=200){const rows=Array.from({length:Math.min(200,17874-i)},(_,n)=>row(String(i+n).padStart(6,'0')));
        await db.query('select public.append_company_upload($1,$2,$3::jsonb,$4)',[id,crypto.randomUUID(),JSON.stringify(rows),alice]);}
      await db.query('select public.finish_company_upload($1,$2)',[id,alice]);await as(bob);
      let after='',count=0;while(true){const rows=(await db.query('select * from public.directory_companies($1,500)',[after])).rows;
        count+=rows.length;assert.ok(rows.every(c=>c.record.notes===undefined&&c.record.contacts.length===0));
        if(rows.length<500)break;after=rows.at(-1).id;}
      assert.equal(count,17874);
    });
    await t.test('anonymous callers cannot use the shared directory or user modules',async()=>{
      await db.exec('reset role;set role anon');
      await assert.rejects(directory(),/permission denied/);
      await assert.rejects(db.query('select * from public.directory_members(null)'),/permission denied/);
      await assert.rejects(db.query('select * from public.profiles'),/permission denied/);
      await assert.rejects(globalRevision(),/permission denied/);
    });
  }finally{await db.close();}
});
