// Credentials are provisioned only on the server. Never expose the service key
// to Vite or return/store passwords in database records or logs.
import {createClient} from 'npm:@supabase/supabase-js@2';

const cors={ 'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS' };
const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:{...cors,'Content-Type':'application/json'}});

Deno.serve(async request=>{
  if(request.method==='OPTIONS')return new Response('ok',{headers:cors});
  if(request.method!=='POST')return reply(405,{error:'POST required'});
  const url=Deno.env.get('SUPABASE_URL'),anon=Deno.env.get('SUPABASE_ANON_KEY'),key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if(!url||!anon||!key)return reply(503,{error:'User registration is not configured on the server.'});
  const token=request.headers.get('Authorization')||'';
  const caller=createClient(url,anon,{global:{headers:{Authorization:token}},auth:{persistSession:false,autoRefreshToken:false}});
  const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:{user},error:authError}=await caller.auth.getUser();
  if(authError||!user)return reply(401,{error:'Sign in required'});
  const permission=await caller.rpc('work_can',{p_permission:'users.manage'});
  if(permission.error||!permission.data)return reply(403,{error:'User management permission required'});
  let body;
  try{body=await request.json();}catch{return reply(400,{error:'Invalid request'});}
  if(!body||typeof body!=='object'||Array.isArray(body))return reply(400,{error:'Invalid request'});
  if(typeof body.password!=='string'||body.password.length<12||body.password.length>128)return reply(400,{error:'Use a password between 12 and 128 characters.'});
  if(body.action==='reset_password'){
    if(typeof body.user_id!=='string')return reply(400,{error:'Choose a user'});
    const targetPermission=await caller.rpc('work_can_manage_credentials',{p_user:body.user_id});
    if(targetPermission.error||!targetPermission.data)return reply(403,{error:'You cannot reset credentials for an account with higher privileges.'});
    const {error}=await admin.auth.admin.updateUserById(body.user_id,{password:body.password});
    return error?reply(400,{error:error.message}):reply(200,{id:body.user_id});
  }
  if(body.action!=='create'||typeof body.name!=='string'||!body.name.trim()||body.name.length>100||typeof body.email!=='string'||!/^\S+@\S+\.\S+$/.test(body.email))return reply(400,{error:'Enter a name and valid email address'});
  if(!Array.isArray(body.role_ids)||!body.role_ids.length||body.role_ids.some((id:unknown)=>typeof id!=='string'))return reply(400,{error:'Assign at least one role'});
  const rolesPermission=await caller.rpc('work_can',{p_permission:'roles.manage'});
  if(rolesPermission.error||!rolesPermission.data)return reply(403,{error:'Role management permission is required to register users with roles'});
  const {data,error}=await admin.auth.admin.createUser({email:body.email.trim(),password:body.password,email_confirm:true,user_metadata:{full_name:body.name.trim()}});
  if(error||!data.user)return reply(400,{error:error?.message||'Could not create user'});
  const assignment=await caller.rpc('work_save',{p_kind:'memberships',p_record:{user_id:data.user.id,role_ids:body.role_ids}});
  if(assignment.error){
    const cleanup=await admin.auth.admin.deleteUser(data.user.id);
    return reply(400,{error:cleanup.error?'The account was created but role assignment failed. Assign its roles from Users.':assignment.error.message});
  }
  return reply(200,{id:data.user.id});
});
