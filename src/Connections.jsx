import React from 'react';
import {Plus,Trash2} from 'lucide-react';
import {safeUrl} from './data';
import {CONNECTION_TYPES,connectionFields,saveConnection} from './connection-fields';

export function ConnectionValue({person}){
  const {type,value}=connectionFields(person);
  return type==='LinkedIn'&&safeUrl(value)?<a href={safeUrl(value)} target="_blank" rel="noopener noreferrer">{value}</a>:<span>{value||'—'}</span>;
}

function ConnectionEditor({person,onKeep,onCancel,onEdit}){
  const initial=connectionFields(person);
  const name=person.name||'',{type,value}=initial;
  return <form className="contact-editor" onSubmit={event=>{event.preventDefault();if(name.trim())onKeep(saveConnection({...person,name},type,value));}}>
    <h3>{person.kind==='reference'?'Reference':'Contact'}</h3><div className="form-grid">
      <label className="field"><span>Type</span><select value={type} onChange={event=>onEdit({...person,role:event.target.value,phone:value})}>{CONNECTION_TYPES.map(option=><option key={option}>{option}</option>)}</select></label>
      <label className="field"><span>Name</span><input required value={name} onChange={event=>onEdit({...person,name:event.target.value})}/></label>
      <label className="field"><span>URL / number</span><input type="text" value={value} placeholder={type==='LinkedIn'?'https://linkedin.com/in/…':'+91…'} onChange={event=>onEdit({...person,role:type,phone:event.target.value})}/></label>
    </div><div className="button-row"><button type="submit" className="button primary">Keep {person.kind==='reference'?'reference':'contact'}</button><button type="button" className="button secondary" onClick={onCancel}>Cancel</button></div><small>Save the company to persist your changes.</small>
  </form>;
}

export default function Connections({company,person,onEdit,onChange}){
  return <><div className="section-inline"><p>Contacts and references</p>{['contact','reference'].map(kind=><button key={kind} className="button secondary" onClick={()=>onEdit({id:crypto.randomUUID(),kind,name:'',role:'Phone',phone:''})}><Plus size={15}/>Add {kind}</button>)}</div>
    {person&&<ConnectionEditor key={person.id} person={person} onEdit={onEdit} onCancel={()=>onEdit(null)} onKeep={entry=>{onChange({...company,contacts:[...company.contacts.filter(item=>item.id!==entry.id),entry]});onEdit(null);}}/>}
    {company.contacts.map(entry=><div className="contact-card" key={entry.id}><span className="company-avatar">{entry.name.slice(0,2).toUpperCase()}</span><div><strong>{entry.name}</strong><small>{entry.kind==='reference'?'Reference · ':''}{connectionFields(entry).type}</small><ConnectionValue person={entry}/></div><button className="text-button" onClick={()=>onEdit({...entry})}>Edit</button><button className="icon danger" aria-label={`Remove ${entry.name}`} onClick={()=>onChange({...company,contacts:company.contacts.filter(item=>item.id!==entry.id)})}><Trash2 size={16}/></button></div>)}
    {!company.contacts.length&&!person&&<p className="muted">Add a contact or reference. You can add as many as you need.</p>}
  </>;
}
