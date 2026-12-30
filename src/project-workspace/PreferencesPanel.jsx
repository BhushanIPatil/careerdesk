import React,{useEffect,useId,useRef,useState} from 'react';
import {BadgePercent,Check,FileText,FolderKanban,LoaderCircle} from 'lucide-react';
import {FormSkeleton,ListSkeleton} from '../components/Skeleton';
import './preferences.css';

const sections=[
  {id:'commissions',title:'Introduction commissions',icon:BadgePercent,description:'Set employee and client rates and when commissions become payable.'},
  {id:'projects',title:'Projects and policy',icon:FolderKanban,description:'Set progress tracking and default terms for new projects.'},
  {id:'invoices',title:'Invoices and billing',icon:FileText,description:'Set currency, invoice numbering, and payment defaults.'},
];
const preferenceKeys=['employee_rate','client_rate','commission_trigger','progress_mode','currency','invoice_prefix','invoice_due_days','partial_payments','project_policy'];

export function PreferencesSkeleton(){
  return <section className="panel preferences-panel"><div className="preferences-sidebar"><ListSkeleton count={3} label="Loading preference categories"/></div><FormSkeleton fields={3} label="Loading preferences"/></section>;
}

export default function PreferencesPanel({preferences,onSave,onDirtyChange}){
  const [draft,setDraft]=useState(()=>({...preferences})),[section,setSection]=useState('commissions');
  const [saving,setSaving]=useState(false),[error,setError]=useState(''),[message,setMessage]=useState('');
  const form=useRef(),tabs=useRef([]),pending=useRef(false),id=useId();
  const dirty=preferenceKeys.some(key=>String(draft[key]??'')!==String(preferences[key]??''));
  useEffect(()=>{setDraft({...preferences});},[preferences]);
  useEffect(()=>{onDirtyChange?.(dirty);},[dirty,onDirtyChange]);
  useEffect(()=>()=>onDirtyChange?.(false),[onDirtyChange]);
  const change=(key,value)=>{setDraft(previous=>({...previous,[key]:value}));setError('');setMessage('');};
  function field(key,label,{type='text',min,max,step,choices,area=false,suffix,pattern,maxLength,hint}={}){
    const props={value:draft[key]??'',onChange:event=>change(key,event.target.value),required:!area};
    return <label className={`preferences-setting${area?' preferences-setting--area':''}`}><span><strong>{label}</strong>{hint&&<small>{hint}</small>}</span><span className="field preferences-control">{choices?<select {...props}>{choices.map(([value,text])=><option key={value} value={value}>{text}</option>)}</select>:area?<textarea {...props} rows={4}/>:<input {...props} type={type} min={min} max={max} step={step} pattern={pattern} maxLength={maxLength}/>} {suffix&&<span className="preferences-suffix" aria-hidden="true">{suffix}</span>}</span></label>;
  }
  async function submit(event){
    event.preventDefault();if(pending.current||!dirty)return;
    const invalid=form.current.querySelector('input:invalid,select:invalid,textarea:invalid');
    if(invalid){setSection(invalid.closest('[data-preference-section]').dataset.preferenceSection);requestAnimationFrame(()=>{invalid.focus();invalid.reportValidity();});return;}
    pending.current=true;setSaving(true);setError('');setMessage('');
    try{await onSave({...draft,employee_rate:Number(draft.employee_rate),client_rate:Number(draft.client_rate),invoice_due_days:Number(draft.invoice_due_days),currency:draft.currency.trim().toUpperCase(),invoice_prefix:draft.invoice_prefix.trim()});setMessage('Preferences saved.');}
    catch(e){setError(e.message||'Could not save preferences.');}
    finally{pending.current=false;setSaving(false);}
  }
  function cancel(){setDraft({...preferences});setError('');setMessage('');}
  function tabKey(event,index){
    const next=event.key==='Home'?0:event.key==='End'?sections.length-1:['ArrowDown','ArrowRight'].includes(event.key)?(index+1)%sections.length:['ArrowUp','ArrowLeft'].includes(event.key)?(index+sections.length-1)%sections.length:null;
    if(next!==null){event.preventDefault();setSection(sections[next].id);tabs.current[next]?.focus();}
  }
  return <section className="panel preferences-panel">
    <div className="preferences-sidebar"><p className="preferences-label">WORKSPACE SETTINGS</p><div role="tablist" aria-label="Preference categories" aria-orientation="vertical">{sections.map(({id:key,title,icon:Icon},index)=><button key={key} ref={element=>{tabs.current[index]=element;}} type="button" role="tab" id={`${id}-tab-${key}`} aria-controls={`${id}-panel-${key}`} aria-selected={section===key} tabIndex={section===key?0:-1} onKeyDown={event=>tabKey(event,index)} onClick={()=>setSection(key)}><Icon size={18} aria-hidden="true"/><span>{title}</span></button>)}</div></div>
    <form ref={form} className="preferences-form" noValidate onSubmit={submit} aria-busy={saving}>
      <fieldset disabled={saving} className="preferences-fields">
        {sections.map(({id:key,title,description})=><section key={key} role="tabpanel" id={`${id}-panel-${key}`} aria-labelledby={`${id}-tab-${key}`} data-preference-section={key} hidden={section!==key} className="preferences-content">
          <header><h2>{title}</h2><p>{description}</p></header>
          {key==='commissions'&&<>
            {field('employee_rate','Employee introduction commission (%)',{type:'number',min:0,max:100,step:'.01',suffix:'%'})}
            {field('client_rate','Client introduction commission (%)',{type:'number',min:0,max:100,step:'.01',suffix:'%'})}
            {field('commission_trigger','Commission becomes payable',{choices:[['manual','Admin approval'],['project_completed','Project completed'],['invoice_paid','Full project amount received']]})}
          </>}
          {key==='projects'&&<>
            {field('progress_mode','Project progress tracking',{choices:[['percentage','Manual percentage'],['milestones','Completed milestones']]})}
            {field('project_policy','Default project policy / terms',{area:true})}
          </>}
          {key==='invoices'&&<>
            {field('currency','Currency (three-letter code)',{pattern:'[A-Za-z]{3}',maxLength:3})}
            {field('invoice_prefix','Invoice number prefix',{maxLength:20,pattern:'.*\\S.*'})}
            {field('invoice_due_days','Default payment term (days)',{type:'number',min:0,max:365,step:1,suffix:'days'})}
            <label className="preferences-setting"><span><strong>Allow partial invoice payments</strong></span><span className="preferences-checkbox"><input type="checkbox" checked={Boolean(draft.partial_payments)} onChange={event=>change('partial_payments',event.target.checked)}/><span>Enabled</span></span></label>
          </>}
        </section>)}
      </fieldset>
      <footer className="preferences-footer"><div className="preferences-feedback">{error?<p className="preferences-error" role="alert">{error}</p>:message?<p role="status">{message}</p>:<small>Project defaults apply to new projects. Invoice defaults apply on save.</small>}</div><div className="preferences-actions"><button type="button" className="button secondary" disabled={saving||!dirty} onClick={cancel}>Cancel</button><button className="button primary" disabled={saving||!dirty}>{saving?<LoaderCircle size={16} className="spin"/>:<Check size={16}/>} {saving?'Saving…':'Save'}</button></div></footer>
    </form>
  </section>;
}
