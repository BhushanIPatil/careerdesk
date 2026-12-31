// Credentials are provisioned only on the server. Never expose the service key
// to Vite or return/store passwords in database records or logs.
import {createClient} from 'npm:@supabase/supabase-js@2';
import {registrationIdentifiers} from '../_shared/login-identifier.js';

const cors={ 'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS' };
const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:{...cors,'Content-Type':'application/json'}});
const failure=(status:number,message:string,code:string,severity:'error'|'warning'='error')=>reply(status,{error:message,message,code,severity});
const success=(id:string,message:string)=>reply(200,{id,message,severity:'success'});

Deno.serve(async request=>{
  if(request.method==='OPTIONS')return new Response('ok',{headers:cors});
  if(request.method!=='POST')return failure(405,'POST required','METHOD_NOT_ALLOWED');
  const url=Deno.env.get('SUPABASE_URL'),anon=Deno.env.get('SUPABASE_ANON_KEY'),key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if(!url||!anon||!key)return failure(503,'User registration is not configured on the server.','SERVICE_UNAVAILABLE');
  const token=request.headers.get('Authorization')||'';
  const caller=createClient(url,anon,{global:{headers:{Authorization:token}},auth:{persistSession:false,autoRefreshToken:false}});
  const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:{user},error:authError}=await caller.auth.getUser();
  if(authError||!user)return failure(401,'Sign in required.','AUTH_REQUIRED');
  const permission=await caller.rpc('work_can',{p_permission:'users.manage'});
  if(permission.error)return failure(503,'Could not verify user management permissions. Try again.','PERMISSION_CHECK_FAILED');
  if(!permission.data)return failure(403,'User management permission required.','FORBIDDEN');
  let body;
  try{body=await request.json();}catch{return failure(400,'Invalid request.','INVALID_REQUEST','warning');}
  if(!body||typeof body!=='object'||Array.isArray(body))return failure(400,'Invalid request.','INVALID_REQUEST','warning');
  if(typeof body.password!=='string'||body.password.length<12||body.password.length>128)return failure(400,'Use a password between 12 and 128 characters.','INVALID_PASSWORD','warning');
  if(body.action==='reset_password'){
    if(typeof body.user_id!=='string'||!body.user_id)return failure(400,'Choose a user.','USER_REQUIRED','warning');
    const targetPermission=await caller.rpc('work_can_manage_credentials',{p_user:body.user_id});
    if(targetPermission.error)return failure(503,'Could not verify password management permissions. Try again.','PERMISSION_CHECK_FAILED');
    if(!targetPermission.data)return failure(403,'You cannot reset credentials for an account with higher privileges.','FORBIDDEN');
    const {error}=await admin.auth.admin.updateUserById(body.user_id,{password:body.password});
    return error?failure(error.status||400,error.message,error.code||'PASSWORD_UPDATE_FAILED',error.status&&error.status>=500?'error':'warning'):success(body.user_id,'Password updated successfully.');
  }
  if(body.action!=='create'||typeof body.name!=='string'||!body.name.trim()||body.name.length>100)return failure(400,'Enter a valid name.','INVALID_USER','warning');
  let credentials;
  try{
    const identifiers=registrationIdentifiers({email:body.email,phone:body.phone});
    credentials={...identifiers,...(identifiers.email?{email_confirm:true}:{}),...(identifiers.phone?{phone_confirm:true}:{})};
  }catch(error){return failure(400,error instanceof Error?error.message:'Enter a valid email or mobile number.','INVALID_USER','warning');}
  if(!Array.isArray(body.role_ids)||!body.role_ids.length||body.role_ids.some((id:unknown)=>!(typeof id==='string'&&/^[1-9]\d*$/.test(id))&&!(typeof id==='number'&&Number.isSafeInteger(id)&&id>0)))return failure(400,'Assign at least one valid role.','ROLE_REQUIRED','warning');
  const roleIds=[...new Set(body.role_ids.map((id:string|number)=>String(id)))];
  const rolesPermission=await caller.rpc('work_can',{p_permission:'roles.manage'});
  if(rolesPermission.error)return failure(503,'Could not verify role management permissions. Try again.','PERMISSION_CHECK_FAILED');
  if(!rolesPermission.data)return failure(403,'Role management permission is required to register users with roles.','FORBIDDEN');
  const {data,error}=await admin.auth.admin.createUser({...credentials,password:body.password,user_metadata:{full_name:body.name.trim()}});
  if(error||!data.user)return failure(error?.status||400,error?.message||'Could not create user.',error?.code||'USER_CREATION_FAILED',error?.status&&error.status>=500?'error':'warning');
  const assignment=await caller.rpc('work_save',{p_kind:'memberships',p_record:{user_id:data.user.id,role_ids:roleIds}});
  if(assignment.error){
    const cleanup=await admin.auth.admin.deleteUser(data.user.id);
    if(cleanup.error)return reply(200,{id:data.user.id,severity:'warning',code:'ROLE_ASSIGNMENT_INCOMPLETE',message:'The account was created but role assignment failed. Assign its roles from Users.'});
    return failure(400,`User registration cancelled because roles could not be assigned. ${assignment.error.message}`,'ROLE_ASSIGNMENT_FAILED');
  }
  return success(data.user.id,'User registered. Provide their login details and password to them securely.');
});
