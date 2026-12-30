import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test('admin dashboards include other users while employee/client dashboards keep separate scopes',async()=>{
 const db=new PGlite();
 const admin='11111111-1111-4111-8111-111111111111',employee='22222222-2222-4222-8222-222222222222',client='33333333-3333-4333-8333-333333333333',other='44444444-4444-4444-8444-444444444444';
 try{
  await db.exec(`create role anon;create role authenticated;create schema auth;
   create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
   grant usage on schema auth to authenticated;
   create table public.roles(id bigint primary key,name text);
   create table public.profiles(id uuid primary key,display_name text,email text,phone text,role_id bigint references public.roles(id));
   insert into public.roles values(1,'Admin');
   insert into public.profiles values('${admin}','Admin','admin@example.com','',1),('${employee}','Dual role','employee@example.com','',null),('${client}','Client','client@example.com','',null),('${other}','Other employee','other@example.com','',null);
   create table public.companies(id text primary key,name text,created_by uuid,deleted_at timestamptz,updated_at timestamptz default now(),website text default '',address text default '',linkedin_url text default '',applications jsonb default '[]',contacts jsonb default '[]',"references" jsonb default '[]');
   insert into public.companies(id,name,created_by,applications) values('one','Employee company','${employee}','[{"id":"application","status":"Interview"}]'),('two','Other company','${other}','[]');
  `);
  for(const migration of ['202612180013_project_workspace.sql','202612180016_role_dashboards.sql'])await db.exec(await readFile(new URL(`../supabase/migrations/${migration}`,import.meta.url),'utf8'));
  const as=async id=>{await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[id]);await db.exec('set role authenticated');};
  const save=async(kind,record)=>(await db.query('select public.work_save($1,$2::jsonb) id',[kind,JSON.stringify(record)])).rows[0].id;
  const dashboard=async role=>(await db.query("select public.work_dashboard($1,1,'','all') result",[role])).rows[0].result;
  await as(admin);
  const context=(await db.query('select public.work_context() result')).rows[0].result;
  const employeeRole=context.roles.find(role=>role.name==='Employee').id,clientRole=context.roles.find(role=>role.name==='Client').id;
  await save('memberships',{user_id:employee,role_ids:[employeeRole,clientRole]});
  await save('memberships',{user_id:client,role_ids:[clientRole]});
  await save('memberships',{user_id:other,role_ids:[employeeRole]});

  await as(employee);
  const customer=await save('clients',{name:'Employee customer'});
  const employeeProject=await save('projects',{title:'Employee project',client_id:customer,amount:1000,origin:'employee'});
  const clientProject=await save('projects',{title:'Client introduction',client_id:customer,amount:250,origin:'client'});
  await save('tickets',{title:'Employee ticket',project_id:employeeProject});
  await save('requirements',{title:'Client requirement',project_id:clientProject});
  await as(admin);
  const customerRecord=(await db.query("select public.work_list('clients') result")).rows[0].result.rows.find(row=>row.id===customer);
  await save('clients',{...customerRecord,user_id:client});
  await as(other);
  const otherCustomer=await save('clients',{name:'Other customer'});
  await save('projects',{title:'Other project',client_id:otherCustomer,amount:2000,origin:'employee'});

  await as(employee);
  const staff=await dashboard('employee'),referrer=await dashboard('client');
  assert.deepEqual(staff.rows.map(row=>row.title),['Employee project']);
  assert.equal(staff.summary.activeTickets,1);assert.equal(staff.summary.activeRequirements,0);
  assert.deepEqual(referrer.rows.map(row=>row.title),['Client introduction']);
  assert.equal(referrer.summary.activeTickets,0);assert.equal(referrer.summary.activeRequirements,1);
  assert.equal(referrer.summary.amounts[0].amount,250);
  await assert.rejects(dashboard('admin'),/Administrator access required/);
  await assert.rejects(db.query('select public.admin_companies_dashboard()'),/Administrator access required/);
  const access=(await db.query('select public.work_access() result')).rows[0].result;
  assert.equal(access.isEmployee,true);assert.equal(access.isClient,true);assert.equal(access.isAdmin,false);

  await as(client);
  const customerDashboard=await dashboard('client');
  assert.equal(customerDashboard.summary.projects,2);
  assert.equal(customerDashboard.summary.amounts[0].amount,1250);
  assert.ok(customerDashboard.rows.every(row=>row.title!=='Other project'));
  await assert.rejects(dashboard('employee'),/corresponding role/);

  await as(admin);
  const projects=await dashboard('admin');
  assert.equal(projects.summary.projects,3);assert.equal(projects.rows.length,3);
  assert.equal(projects.summary.amounts[0].amount,3250);
  assert.equal(projects.summary.activeTickets,1);assert.equal(projects.summary.activeRequirements,1);
  const companies=(await db.query('select public.admin_companies_dashboard() result')).rows[0].result;
  assert.equal(companies.summary.companies,2);assert.equal(companies.summary.contributors,2);
  assert.equal(companies.summary.applications,1);assert.equal(companies.summary.interviews,1);
  assert.equal(companies.rows.length,2);
 }finally{await db.close();}
});
