import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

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
      create table public.profiles(id uuid primary key,display_name text,email text,phone text,role_id bigint references public.roles(id));
      insert into public.roles values(1,'Admin');
      insert into public.profiles values('${admin}','Admin','admin@example.com','',1);
    `);
    await db.exec(await readFile(new URL('../supabase/migrations/202612180013_project_workspace.sql',import.meta.url),'utf8'));
    await db.query("select set_config('request.jwt.claim.sub',$1,false)",[admin]);
    await db.exec('set role authenticated');
    const save=async(kind,record)=>(await db.query('select public.work_save($1,$2::jsonb) id',[kind,JSON.stringify(record)])).rows[0].id;
    const list=async kind=>(await db.query('select public.work_list($1) result',[kind])).rows[0].result.rows;
    const remove=(kind,record)=>db.query('select public.work_delete($1,$2,$3)',[kind,record.id,record.version]);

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
