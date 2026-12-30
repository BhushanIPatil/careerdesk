import React from 'react';
import {DashboardSkeleton,TableSkeleton} from '../../../components/Skeleton';
import {safeUrl} from '../../../data';
import {connectionFields} from '../../../connection-fields';
import useDashboard from '../../shared/dashboards/useDashboard';
import {Metrics,DashboardToolbar,DashboardPagination,DashboardStatus} from '../../shared/dashboards/DashboardElements';

function Website({value}){const url=safeUrl(value);return url?<a href={url} target="_blank" rel="noopener noreferrer">{value}</a>:null;}
export default function CompaniesDashboard(){
 const model=useDashboard({rpc:'admin_companies_dashboard',pageSize:25});
 const summary=model.data?.summary;
 if(model.loading&&!model.data)return <DashboardSkeleton count={6} label="Loading companies dashboard"/>;
 return <div className="role-dashboard"><DashboardStatus model={model}/>
  {summary&&<><Metrics items={[
   ['Active companies',summary.companies],['Contributing users',summary.contributors],['Applications',summary.applications],['Interviews',summary.interviews],['Offers',summary.offers],['Archived companies',summary.archived],
  ]}/><section className="panel role-dashboard-card"><h2>Application statuses across all users</h2><div className="role-dashboard-statuses">{Object.entries(summary.statusCounts).map(([status,count])=><span key={status}>{status}: <strong>{count}</strong></span>)}{!Object.keys(summary.statusCounts).length&&<p>No applications yet.</p>}</div></section></>}
  <section className="panel"><div className="panel-heading"><h2>Companies from all users</h2></div><DashboardToolbar model={model} label="Search companies or contributors"/>
   {model.loading?<TableSkeleton columns={5} label="Loading companies"/>:model.data&&<div className="table-scroll"><table><thead><tr><th>COMPANY</th><th>CONTRIBUTOR</th><th>ADDRESS</th><th>APPLICATIONS</th><th>DETAILS</th></tr></thead><tbody>{model.data.rows.map(company=><tr key={company.id}><td><strong>{company.name}</strong><Website value={company.website}/></td><td>{company.ownerName}<small>{company.ownerEmail}</small></td><td className="role-dashboard-prose">{company.address||'—'}</td><td>{company.applications.length}<small>{company.applications.map(application=>application.status).join(', ')}</small></td><td><details><summary>View details</summary><div className="role-dashboard-company-details"><Website value={company.linkedin}/>{company.applications.map(application=><article key={application.id}><strong>{application.role||'Application'} · {application.status}</strong><small>{application.appliedDate||'No applied date'}</small>{application.extra?.jobDescription&&<p className="role-dashboard-prose">Job description: {application.extra.jobDescription}</p>}{application.notes&&<p className="role-dashboard-prose">Preparation notes: {application.notes}</p>}</article>)}{[...company.contacts,...company.references].map(person=><article key={`${person.kind}:${person.id}`}><strong>{person.name}</strong><small>{person.kind==='reference'?'Reference · ':''}{connectionFields(person).type}: {connectionFields(person).value}</small></article>)}</div></details></td></tr>)}</tbody></table>{!model.data.rows.length&&<div className="empty">No companies match this view.</div>}</div>}
   <DashboardPagination model={model} pageSize={25}/>
  </section>
 </div>;
}
