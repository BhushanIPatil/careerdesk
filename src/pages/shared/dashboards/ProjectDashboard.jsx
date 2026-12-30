import React from 'react';
import {DashboardSkeleton,TableSkeleton} from '../../../components/Skeleton';
import {money} from '../../../project-workspace/api';
import useDashboard from './useDashboard';
import {Metrics,DashboardToolbar,DashboardPagination,DashboardStatus} from './DashboardElements';

export default function ProjectDashboard({role,onNavigate}){
 const model=useDashboard({rpc:'work_dashboard',role,pageSize:20,initialStatus:role==='admin'?'all':'active'});
 const summary=model.data?.summary;
 const showAmounts=role==='admin'||role==='client';
 const metrics=summary?(role==='admin'?[
  ['All projects',summary.projects],['Active projects',summary.activeProjects],['Completed projects',summary.completedProjects],['Clients',summary.clients],
  ['Leads',summary.leads],['Average active progress',`${summary.averageProgress}%`],['Active tickets',summary.activeTickets],['Active requirements',summary.activeRequirements],
 ]:[['Active projects',summary.activeProjects],['Average active progress',`${summary.averageProgress}%`],['Active tickets',summary.activeTickets],['Active requirements',summary.activeRequirements]]):[];
 if(model.loading&&!model.data)return <DashboardSkeleton count={role==='admin'?8:4} label="Loading projects dashboard"/>;
 return <div className="role-dashboard">
  <DashboardStatus model={model}/>
  {summary&&<><Metrics items={metrics}/>
   {showAmounts&&<section className="role-dashboard-finances">
    <article className="panel role-dashboard-card"><h2>Project amounts</h2><p>Non-cancelled projects, grouped by currency.</p>{summary.amounts.length?summary.amounts.map(item=><strong key={item.currency}>{money(item.amount,item.currency)}</strong>):<p>No project amounts yet.</p>}</article>
    {!!summary.invoiceTotals.length&&<article className="panel role-dashboard-card"><h2>Invoices</h2>{summary.invoiceTotals.map(item=><div key={item.currency}><strong>{money(item.invoiced,item.currency)} invoiced</strong><small>{money(item.received,item.currency)} received · {money(item.outstanding,item.currency)} outstanding</small></div>)}</article>}
    {role==='admin'&&<article className="panel role-dashboard-card"><h2>Introduction commissions</h2>{summary.earnings.length?summary.earnings.map(item=><div key={item.currency}><strong>{money(item.total,item.currency)} total</strong><small>{money(item.payable,item.currency)} payable · {money(item.paid,item.currency)} paid</small></div>):<p>No commissions yet.</p>}</article>}
   </section>}
  </>}
  <section className="panel"><div className="panel-heading"><h2>{role==='admin'?'All-user projects':'Your projects'}</h2><button className="text-button" onClick={()=>onNavigate('work-projects')}>View projects</button></div>
   <DashboardToolbar model={model} label="Search dashboard projects"><select aria-label="Dashboard project status" value={model.status} onChange={event=>model.changeStatus(event.target.value)}>{['active','all','New','In progress','On hold','Completed','Cancelled'].map(value=><option key={value} value={value}>{value==='active'?'Active projects':value==='all'?'All statuses':value}</option>)}</select></DashboardToolbar>
   {model.loading?<TableSkeleton columns={showAmounts?7:6} label="Loading projects"/>:model.data&&<div className="table-scroll"><table><thead><tr><th>PROJECT / CLIENT</th><th>LEAD MANAGER / DEVELOPERS</th>{showAmounts&&<th>AMOUNT</th>}<th>PROGRESS</th><th>STATUS</th><th>ACTIVE TICKETS</th><th>ACTIVE REQUIREMENTS</th></tr></thead><tbody>{model.data.rows.map(project=><tr key={project.id}><td><strong>{project.title}</strong><small>{project.client}</small></td><td>{project.leadManager}<small>{project.developers||'No developer assigned'}</small></td>{showAmounts&&<td>{money(project.amount,project.currency)}</td>}<td><progress max={100} value={project.progress}/><small>{project.progress}%</small></td><td>{project.status}</td><td>{project.activeTickets}</td><td>{project.activeRequirements}</td></tr>)}</tbody></table>{!model.data.rows.length&&<div className="empty">No projects match this view.</div>}</div>}
   <DashboardPagination model={model} pageSize={20}/>
  </section>
  {model.data&&<div className="role-dashboard-requests">{[['ticket','Active tickets','work-tickets'],['requirement','Active requirements','work-requirements']].map(([kind,title,view])=><section className="panel role-dashboard-card" key={kind}><div className="section-inline"><h2>{title}</h2><button className="text-button" onClick={()=>onNavigate(view)}>View all</button></div>{model.data.requests.filter(item=>item.kind===kind).map(item=><article className="role-dashboard-request" key={item.id}><strong>{item.title}</strong><small>{item.project_title} · {item.status}</small></article>)}{!model.data.requests.some(item=>item.kind===kind)&&<p>No active {kind==='ticket'?'tickets':'requirements'}.</p>}</section>)}</div>}
 </div>;
}
