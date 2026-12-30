import {LayoutDashboard,Building2,Columns3,Users,UserRound,ContactRound,CheckCheck,Mail,FileText,FileSpreadsheet,Database,ShieldCheck,SlidersHorizontal} from 'lucide-react';
import {hasPermission,canView} from '../project-workspace/api';

export const WORK_NAV=[['work-projects','Projects',Columns3],['work-clients','Clients',Users],['work-leads','Leads',ContactRound],['work-milestones','Milestones',CheckCheck],['work-tickets','Tickets',Mail],['work-requirements','Requirements',FileText],['work-invoices','Invoices',FileSpreadsheet],['work-earnings','Earnings',Database],['work-roles','Roles & permissions',ShieldCheck],['work-preferences','Preferences',SlidersHorizontal]];
export const WORK_PAGES=Object.fromEntries(WORK_NAV.map(([key,title])=>[key,{module:key.slice(5),title}]));
export const DASHBOARD_PAGES={
 'admin-companies-dashboard':{title:'Admin Companies dashboard',description:'Company contributions and application activity across all users.',role:'admin',area:'companies'},
 'admin-projects-dashboard':{title:'Admin Projects dashboard',description:'Projects, progress, client requests and finances across all users.',role:'admin',area:'projects'},
 'employee-dashboard':{title:'Employee dashboard',description:'Your introduced and assigned projects, progress, tickets and requirements.',role:'employee',area:'projects'},
 'client-dashboard':{title:'Client dashboard',description:'Your projects, amounts, progress, tickets and requirements.',role:'client',area:'projects'},
};
export function defaultPage(context,isAdmin){return isAdmin?'admin-companies-dashboard':context?.isEmployee?'employee-dashboard':context?.isClient?'client-dashboard':'members';}
export function roleNavigation(context,isAdmin){
 if(isAdmin)return [['admin-companies-dashboard','Companies dashboard',LayoutDashboard],['admin-projects-dashboard','Projects dashboard',Columns3],['companies','Companies',Building2],...WORK_NAV,['users','Users',Users]];
 const dashboards=[];
 if(context?.isEmployee)dashboards.push(['employee-dashboard','Employee dashboard',LayoutDashboard]);
 if(context?.isClient)dashboards.push(['client-dashboard','Client dashboard',LayoutDashboard]);
 const pages=WORK_NAV.filter(([key])=>{
  const module=WORK_PAGES[key].module;
  if(module==='roles')return hasPermission(context,'roles.manage');
  if(module==='preferences')return hasPermission(context,'preferences.manage');
  if(module==='milestones')return canView(context,'projects');
  return canView(context,module)||hasPermission(context,`${module}.create`);
 });
 return [...dashboards,...pages,...(!context?.isEmployee&&!context?.isClient?[['pipeline','Applications',Columns3]]:[]),['members','My Profile',UserRound]];
}
