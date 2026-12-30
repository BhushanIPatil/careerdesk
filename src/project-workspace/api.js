import {supabase} from '../supabase';

export async function workspaceCall(name,args={}){
  const {data,error}=await supabase.rpc(name,args);
  if(error){
    if(['PGRST202','42P01','3F000'].includes(error.code))throw Error(['work_access','work_dashboard','admin_companies_dashboard'].includes(name)?'Role dashboards need database setup. Apply all pending migrations, including 202612180016_role_dashboards.sql.':'Project management needs database setup. Apply migration 202612180013_project_workspace.sql.');
    if(error.code==='23503')throw Error('This record is linked to other records. Update or remove those links first.');
    throw Error(error.message||'Could not save your changes.');
  }
  return data;
}

export async function manageCredentials(body){
  const {data,error}=await supabase.functions.invoke('workspace-users',{body});
  if(error){
    let message='User registration needs the workspace-users Supabase Edge Function. Check its deployment and configuration.';
    try{message=(await error.context.json()).error||message;}catch{}
    throw Error(message);
  }
  if(data?.error)throw Error(data.error);
  return data;
}

export const hasPermission=(context,key)=>Boolean(context?.isAdmin||context?.permissions?.includes(key));
export const canView=(context,module)=>hasPermission(context,`${module}.view.own`)||hasPermission(context,`${module}.view.all`);
export const money=(value,currency='INR')=>`${currency} ${Number(value||0).toLocaleString(undefined,{minimumFractionDigits:2,maximumFractionDigits:2})}`;
