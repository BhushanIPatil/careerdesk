import React,{useRef,useState} from 'react';
import {CalendarDays,GripVertical} from 'lucide-react';

export default function ApplicationBoard({statuses,counts,applications,limits,onShowMore,onOpen,onMove,disabled}){
  const dragged=useRef(null),[draggedId,setDraggedId]=useState(''),[target,setTarget]=useState('');
  const columns=statuses.filter(status=>status!=='Not applied');
  function endDrag(){dragged.current=null;setDraggedId('');setTarget('');}
  return <div className="kanban">{columns.map(status=><section key={status} className={'kanban-column'+(target===status?' is-drop-target':'')} aria-label={`${status} applications`}
    onDragOver={event=>{if(disabled||!dragged.current)return;event.preventDefault();event.dataTransfer.dropEffect='move';setTarget(status);}}
    onDragLeave={event=>{if(!event.currentTarget.contains(event.relatedTarget))setTarget('');}}
    onDrop={event=>{event.preventDefault();const application=dragged.current;endDrag();if(!disabled&&application&&application.status!==status)onMove(application,status);}}>
    <header><span className={'badge s-'+status.toLowerCase().replaceAll(' ','-')}>{status}</span><span>{counts[status]||0}</span></header>
    {applications.filter(application=>application.status===status).slice(0,limits[status]||30).map(application=><article key={application.id+':'+application.applicationId} className={'kanban-card'+(draggedId===application.applicationId?' is-dragging':'')} draggable={!disabled}
      onDragStart={event=>{if(disabled){event.preventDefault();return;}dragged.current=application;setDraggedId(application.applicationId);event.dataTransfer.effectAllowed='move';event.dataTransfer.setData('text/plain',application.applicationId);}}
      onDragEnd={endDrag}>
      <button type="button" className="kanban-card-open" disabled={disabled} onClick={()=>onOpen(application)}><strong>{application.name}</strong><p>{application.role||application.industry||'Add a target role'}</p><small>{[application.city,application.country].filter(Boolean).join(', ')||'Location not specified'}</small><span className="kanban-applied-date"><CalendarDays size={13}/>Applied: {application.appliedDate||'—'}</span>{application.followupDate&&<span className="kanban-date"><CalendarDays size={13}/>Follow-up: {application.followupDate}</span>}</button>
      <div className="kanban-card-controls"><GripVertical size={15} aria-hidden="true"/><select aria-label={`Change status for ${application.role||'application'} at ${application.name}`} disabled={disabled} value={status} onChange={event=>onMove(application,event.target.value)}>{columns.map(value=><option key={value}>{value}</option>)}</select></div>
    </article>)}
    {!counts[status]&&<div className="kanban-empty">No applications yet.<br/>Add an application or move one here.</div>}
    {counts[status]>(limits[status]||30)&&<button className="text-button" onClick={()=>onShowMore(status)}>Show more of {counts[status]}</button>}
  </section>)}</div>;
}
