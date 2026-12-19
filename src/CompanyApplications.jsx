import React from 'react';
import {Eye,Plus} from 'lucide-react';
import {companyApplications,switchApplication} from './company-access';
import ApplicationMethods from './ApplicationMethods';
import {APPLICATION_METHODS} from './application-methods';

export default function CompanyApplications({company,statuses,onChange,onAdd,onDelete,disabled}){
  const rows=companyApplications(company).sort((a,b)=>(b.appliedDate||'').localeCompare(a.appliedDate||''));
  function change(key,value){
    const next={...company,[key]:value};
    if(key==='status')next.application_status_id=statuses.find(status=>status.name===value)?.id||'';
    onChange(next);
  }
  return <section className="company-applications">
    <div className="section-inline"><div><h2>Your applications</h2><p>You can apply to this company multiple times. Each application is saved separately and stays private.</p></div><button type="button" className="button primary" disabled={disabled} onClick={onAdd}><Plus size={16}/>Add application</button></div>
    {rows.length?<div className="table-scroll"><table><thead><tr><th>ROLE</th><th>STATUS</th><th>APPLIED DATE</th><th>FOLLOW-UP DATE</th><th>PRIORITY</th><th>METHODS</th><th/></tr></thead><tbody>{rows.map(application=><tr key={application.id} className={application.id===company.applicationId?'selected-application':''}><td><strong>{application.role||'Application'}</strong>{!application.version&&<small>Not saved yet</small>}</td><td>{application.status}</td><td>{application.appliedDate||'—'}</td><td>{application.followupDate||'—'}</td><td>{application.priority||'Normal'}</td><td className="application-method-summary">{application.methods?.length?application.methods.map(method=><div key={method.id}><strong>{APPLICATION_METHODS[method.type]}</strong>{method.reference&&<small>{method.reference}</small>}{method.date&&<small>{method.date}</small>}</div>):'—'}</td><td><button type="button" className="icon" disabled={disabled} aria-label={`View application ${application.role||''} from ${application.appliedDate||'unspecified date'}`} title="View application" onClick={()=>onChange(switchApplication(company,application))}><Eye size={18}/></button></td></tr>)}</tbody></table></div>:<div className="empty"><h3>No applications yet</h3><p>Add your first application for this company.</p></div>}
    {company.applicationId&&<div className="company-application-editor"><div className="section-inline"><h3>{company.applicationVersion?'Selected application':'New application'}</h3>{company.applicationVersion&&<button type="button" className="text-button danger" disabled={disabled} onClick={onDelete}>Delete application</button>}</div>
      <fieldset disabled={disabled} className="form-grid">
        <label className="field"><span>Role / job title</span><input value={company.role||''} onChange={event=>change('role',event.target.value)}/></label>
        <label className="field"><span>Application status</span><select value={company.status} onChange={event=>change('status',event.target.value)}>{statuses.map(status=><option key={status.id} value={status.name}>{status.name}</option>)}</select></label>
        <label className="field"><span>Applied date</span><input type="date" value={company.appliedDate||''} onChange={event=>change('appliedDate',event.target.value)}/></label>
        <label className="field"><span>Follow-up date</span><input type="date" value={company.followupDate||''} onChange={event=>change('followupDate',event.target.value)}/></label>
        <label className="field"><span>Priority</span><select value={company.priority||'Normal'} onChange={event=>change('priority',event.target.value)}>{['Normal','High','Low'].map(priority=><option key={priority}>{priority}</option>)}</select></label>
        <label className="field"><span>Follow-up action</span><input value={company.followup||''} onChange={event=>change('followup',event.target.value)}/></label>
        <label className="field span-2"><span>My notes</span><textarea rows={3} value={company.notes||''} onChange={event=>change('notes',event.target.value)}/></label>
      </fieldset><ApplicationMethods value={company.methods||[]} onChange={value=>change('methods',value)} disabled={disabled}/><p className="info-note">Click Save company below to save your application changes.</p>
    </div>}
  </section>;
}
