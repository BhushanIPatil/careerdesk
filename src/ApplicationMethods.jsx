import React from 'react';
import {Plus,X} from 'lucide-react';
import {APPLICATION_METHODS} from './application-methods';

export default function ApplicationMethods({value=[],onChange,disabled=false}){
  function update(id,key,next){onChange(value.map(method=>method.id===id?{...method,[key]:next}:method));}
  return <section className="application-methods span-full"><div className="section-inline"><div><h3>Application methods</h3><p>Record each email, message, call, or website used for this application.</p></div><button type="button" className="button secondary" disabled={disabled||value.length>=100} onClick={()=>onChange([...value,{id:crypto.randomUUID(),type:'email',reference:'',date:'',notes:''}])}><Plus size={15}/>Add method</button></div>
    {!value.length&&<p className="muted">No methods recorded.</p>}
    {value.map((method,index)=><div className="application-method-row" key={method.id}><div className="form-grid">
      <label className="field"><span>Method {index+1}</span><select disabled={disabled} value={method.type} onChange={event=>update(method.id,'type',event.target.value)}>{Object.entries(APPLICATION_METHODS).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label>
      <label className="field"><span>{method.type==='email'?'Email address':method.type==='linkedin'?'Profile / conversation URL':['whatsapp','call'].includes(method.type)?'Phone number':method.type==='career_site'?'Application URL':'Reference'}</span><input disabled={disabled} type={['whatsapp','call'].includes(method.type)?'tel':'text'} maxLength={1000} value={method.reference} onChange={event=>update(method.id,'reference',event.target.value)}/></label>
      <label className="field"><span>Date</span><input disabled={disabled} type="date" value={method.date} onChange={event=>update(method.id,'date',event.target.value)}/></label>
      <label className="field"><span>Notes</span><textarea disabled={disabled} rows={2} maxLength={4000} value={method.notes} onChange={event=>update(method.id,'notes',event.target.value)}/></label>
    </div><button type="button" className="icon" aria-label={`Remove method ${index+1}`} disabled={disabled} onClick={()=>onChange(value.filter(item=>item.id!==method.id))}><X size={17}/></button></div>)}
  </section>;
}
