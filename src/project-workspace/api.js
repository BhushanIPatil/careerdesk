import {supabase} from '../supabase';
import {apiError} from '../api-errors';

export async function workspaceCall(name,args={}){
  const {data,error}=await supabase.rpc(name,args);
  if(error){
    if(['PGRST202','42P01','3F000'].includes(error.code))throw Error(['work_access','work_dashboard','admin_companies_dashboard'].includes(name)?'Role dashboards need database setup. Apply all pending migrations, including 202612180016_role_dashboards.sql.':'Project management needs database setup. Apply migration 202612180013_project_workspace.sql.');
    throw apiError(error);
  }
  return data;
}

export async function manageCredentials(body){
  const {data,error}=await supabase.functions.invoke('workspace-users',{body});
  if(error){
    let message='User registration needs the workspace-users Supabase Edge Function. Check its deployment and configuration.';
    let payload;
    try{payload=await error.context.json();message=payload?.message||payload?.error||message;}catch{}
    throw apiError({...payload,message,code:payload?.code||error.code});
  }
  if(data?.error||data?.severity==='error')throw apiError({...data,message:data.message||data.error});
  return data;
}

export const hasPermission=(context,key)=>Boolean(context?.isAdmin||context?.permissions?.includes(key));
export const canView=(context,module)=>hasPermission(context,`${module}.view.own`)||hasPermission(context,`${module}.view.all`);
export const money=(value,currency='INR')=>`${currency} ${Number(value||0).toLocaleString(undefined,{minimumFractionDigits:2,maximumFractionDigits:2})}`;
