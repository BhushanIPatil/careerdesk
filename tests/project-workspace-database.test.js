import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {loginIdentifier} from '../supabase/functions/_shared/login-identifier.js';

test('workspace migration installs and request save/delete reject mismatched types',async()=>{
  const db=new PGlite();
  const admin='11111111-1111-4111-8111-111111111111';
  try{
    // Only the existing schema objects referenced by migration 013 are needed.
    await db.exec(`
      create role anon;create role authenticated;create schema auth;
      create function auth.uid() returns uuid language sql stable as
        $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
      grant usage on schema auth to authenticated;
      create table public.roles(id bigint primary key,name text not null);
      create table auth.users(id uuid primary key,email text,phone text,raw_user_meta_data jsonb not null default '{}');
      create table public.profiles(id uuid primary key,display_name text,email text,phone text,role_id bigint references public.roles(id),updated_at timestamptz default now());
      insert into public.roles values(1,'Admin');
      insert into auth.users(id,email) values('${admin}','admin@example.com');
      insert into public.profiles(id,display_name,email,phone,role_id) values('${admin}','Admin','admin@example.com','',1);
    `);
    await db.exec(await readFile(new URL('../supabase/migrations/202612180013_project_workspace.sql',import.meta.url),'utf8'));
    await db.exec(await readFile(new URL('../supabase/migrations/202612180018_mobile_auth.sql',import.meta.url),'utf8'));
    await db.exec('create trigger careerdesk_user_profile after insert or update of email on auth.users for each row execute function public.sync_user_profile()');
    const mobileUser='22222222-2222-4222-8222-222222222222';
    await db.query("insert into auth.users(id,phone,raw_user_meta_data) values($1,'919876543210', '{}')",[mobileUser]);
    const profile=(await db.query('select email,phone from public.profiles where id=$1',[mobileUser])).rows[0];
    assert.deepEqual(profile,{email:'',phone:'+919876543210'});
    await db.query("update public.profiles set phone='1234567890' where id=$1",[mobileUser]);
    await db.query("select set_config('request.jwt.claim.sub',$1,false)",[admin]);
    await db.exec('set role authenticated');
    const save=async(kind,record)=>(await db.query('select public.work_save($1,$2::jsonb) id',[kind,JSON.stringify(record)])).rows[0].id;
    const list=async kind=>(await db.query('select public.work_list($1) result',[kind])).rows[0].result.rows;
    const remove=(kind,record)=>db.query('select public.work_delete($1,$2,$3)',[kind,record.id,record.version]);

    const mobileMatches=(await db.query("select public.work_list('users',1,'+919876543210') result")).rows[0].result.rows;
    assert.equal(mobileMatches.length,1);
    assert.equal(mobileMatches[0].id,mobileUser);
    assert.equal(mobileMatches[0].login_phone,'+919876543210');
    assert.equal(mobileMatches[0].phone,'1234567890');
    assert.deepEqual(loginIdentifier(' admin@example.com '),{email:'admin@example.com'});
    assert.deepEqual(loginIdentifier('+91 98765-43210'),{phone:'+919876543210'});
    assert.throws(()=>loginIdentifier('invalid'),/Enter a valid email/);
    const context=(await db.query('select public.work_context() result')).rows[0].result;
    await save('preferences',{...context.preferences,invoice_due_days:14});
    const client=await save('clients',{name:'Regression client'});
    const project=await save('projects',{title:'Regression project',client_id:client,amount:1000,origin:'employee'});
    await save('tickets',{project_id:project,title:'Original ticket'});
    let [ticket]=await list('tickets');
    await assert.rejects(save('requirements',{...ticket,title:'Wrong endpoint'}),/Wrong request type/);
    await save('tickets',{...ticket,title:'Updated ticket'});
    [ticket]=await list('tickets');
    assert.equal(ticket.title,'Updated ticket');
    await assert.rejects(remove('requirements',ticket),/Wrong request type/);
    await remove('tickets',ticket);
    assert.equal((await list('tickets')).length,0);

    await save('requirements',{project_id:project,title:'New requirement'});
    const [requirement]=await list('requirements');
    await assert.rejects(remove('tickets',requirement),/Wrong request type/);
    await remove('requirements',requirement);
    assert.equal((await list('requirements')).length,0);
    assert.equal((await list('earnings'))[0].amount,150);
    await assert.rejects(db.query('select * from public.work_projects'),/permission denied/);
  }finally{await db.close();}
});
