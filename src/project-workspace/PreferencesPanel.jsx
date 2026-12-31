import {showToast,notifyError} from '../notifications';
import React,{useEffect,useId,useRef,useState} from 'react';
import {BadgePercent,Check,FileText,FolderKanban,LoaderCircle} from 'lucide-react';
import {FormSkeleton,ListSkeleton} from '../components/Skeleton';
import './preferences.css';

const sections=[
  {id:'commissions',title:'Introduction commissions',menu:'Commissions',icon:BadgePercent,description:'Configure both commission amounts and choose the default for new projects.'},
  {id:'projects',title:'Project settings',menu:'Projects',icon:FolderKanban,description:'Set progress tracking and default project terms.'},
  {id:'invoices',title:'Invoice settings',menu:'Invoices',icon:FileText,description:'Configure billing and payment defaults.'},
];
const preferenceKeys=['employee_rate','client_rate','employee_commission_mode','client_commission_mode','employee_fixed_amount','client_fixed_amount','commission_trigger','progress_mode','currency','invoice_prefix','invoice_due_days','partial_payments','project_policy'];
const commissionModes=[['percentage','Percentage'],['fixed','Fixed amount']];
const preferenceDefaults=preferences=>({employee_commission_mode:'percentage',client_commission_mode:'percentage',employee_fixed_amount:0,client_fixed_amount:0,...preferences});

export function PreferencesSkeleton(){
  return <section className="panel preferences-panel"><div className="preferences-sidebar"><ListSkeleton count={3} label="Loading preference categories"/></div><FormSkeleton fields={3} label="Loading preferences"/></section>;
}

export default function PreferencesPanel({preferences,onSave,onDirtyChange}){
  const [draft,setDraft]=useState(()=>preferenceDefaults(preferences)),[section,setSection]=useState('commissions');
  const [saving,setSaving]=useState(false);
  const form=useRef(),tabs=useRef([]),pending=useRef(false),id=useId();
  const dirty=preferenceKeys.some(key=>String(draft[key]??'')!==String(preferenceDefaults(preferences)[key]??''));
  useEffect(()=>{setDraft(preferenceDefaults(preferences));},[preferences]);
  useEffect(()=>{onDirtyChange?.(dirty);},[dirty,onDirtyChange]);
  useEffect(()=>()=>onDirtyChange?.(false),[onDirtyChange]);
  const change=(key,value)=>{setDraft(previous=>({...previous,[key]:value}));};
  function field(key,label,{type='text',min,max,step,choices,area=false,suffix,pattern,maxLength,hint}={}){
    const props={value:draft[key]??'',onChange:event=>change(key,event.target.value),required:!area};
    return <label className={`preferences-setting${area?' preferences-setting--area':''}`}><span><strong>{label}</strong>{hint&&<small>{hint}</small>}</span><span className="field preferences-control">{choices?<select {...props}>{choices.map(([value,text])=><option key={value} value={value}>{text}</option>)}</select>:area?<textarea {...props} rows={4}/>:<input {...props} type={type} min={min} max={max} step={step} pattern={pattern} maxLength={maxLength}/>} {suffix&&<span className="preferences-suffix" aria-hidden="true">{suffix}</span>}</span></label>;
  }
  async function submit(event){
    event.preventDefault();if(pending.current||!dirty)return;
    const invalid=form.current.querySelector('input:invalid,select:invalid,textarea:invalid');
    if(invalid){showToast('Review the highlighted preference before saving.','warning');setSection(invalid.closest('[data-preference-section]').dataset.preferenceSection);requestAnimationFrame(()=>{invalid.focus();invalid.reportValidity();});return;}
    pending.current=true;setSaving(true);
    try{await onSave({...draft,employee_rate:Number(draft.employee_rate),client_rate:Number(draft.client_rate),employee_fixed_amount:Number(draft.employee_fixed_amount),client_fixed_amount:Number(draft.client_fixed_amount),invoice_due_days:Number(draft.invoice_due_days),currency:draft.currency.trim().toUpperCase(),invoice_prefix:draft.invoice_prefix.trim()});showToast('Preferences saved.');}
    catch(e){notifyError(e,'Could not save preferences.');}
    finally{pending.current=false;setSaving(false);}
  }
  function cancel(){setDraft(preferenceDefaults(preferences));}
  function tabKey(event,index){
    const next=event.key==='Home'?0:event.key==='End'?sections.length-1:['ArrowDown','ArrowRight'].includes(event.key)?(index+1)%sections.length:['ArrowUp','ArrowLeft'].includes(event.key)?(index+sections.length-1)%sections.length:null;
    if(next!==null){event.preventDefault();setSection(sections[next].id);tabs.current[next]?.focus();}
  }
  return <section className="panel preferences-panel">
    <div className="preferences-sidebar"><div role="tablist" aria-label="Preference categories" aria-orientation="vertical">{sections.map(({id:key,menu,icon:Icon},index)=><button key={key} ref={element=>{tabs.current[index]=element;}} type="button" role="tab" id={`${id}-tab-${key}`} aria-controls={`${id}-panel-${key}`} aria-selected={section===key} tabIndex={section===key?0:-1} onKeyDown={event=>tabKey(event,index)} onClick={()=>setSection(key)}><Icon size={18} aria-hidden="true"/><span>{menu}</span></button>)}</div></div>
    <form ref={form} className="preferences-form" noValidate onSubmit={submit} aria-busy={saving}>
      <fieldset disabled={saving} className="preferences-fields">
        {sections.map(({id:key,title,description})=><section key={key} role="tabpanel" id={`${id}-panel-${key}`} aria-labelledby={`${id}-tab-${key}`} data-preference-section={key} hidden={section!==key} className="preferences-content">
          <header><h2>{title}</h2><p>{description}</p></header>
          {key==='commissions'&&<>
            {['employee','client'].map(origin=><fieldset className="preferences-commission-group" key={origin}>
              <legend>{origin==='employee'?'Employee introductions':'Client introductions'}</legend>
              <div className="preferences-input-grid preferences-commission-grid">
                {field(`${origin}_rate`,'Percentage',{type:'number',min:0,max:100,step:'.01',suffix:'%'})}
                {field(`${origin}_fixed_amount`,'Fixed amount',{type:'number',min:0,max:999999999999.99,step:'.01',suffix:draft.currency})}
                {field(`${origin}_commission_mode`,'Default type',{choices:commissionModes})}
              </div>
            </fieldset>)}
            <div className="preferences-input-grid preferences-payment-setting">
              {field('commission_trigger','Commission payable when',{choices:[['manual','Admin approves'],['project_completed','Project is completed'],['invoice_paid','Full project amount is received']]})}
            </div>
          </>}
          {key==='projects'&&<div className="preferences-input-grid">
            {field('progress_mode','Progress tracking',{choices:[['percentage','Manual percentage'],['milestones','Completed milestones']]})}
            {field('project_policy','Default project terms',{area:true})}
          </div>}
          {key==='invoices'&&<div className="preferences-input-grid">
            {field('currency','Currency code',{pattern:'[A-Za-z]{3}',maxLength:3})}
            {field('invoice_prefix','Invoice prefix',{maxLength:20,pattern:'.*\\S.*'})}
            {field('invoice_due_days','Payment term',{type:'number',min:0,max:365,step:1,suffix:'days'})}
            <label className="preferences-setting"><span><strong>Partial payments</strong></span><span className="preferences-checkbox"><input type="checkbox" checked={Boolean(draft.partial_payments)} onChange={event=>change('partial_payments',event.target.checked)}/><span>Allowed</span></span></label>
          </div>}
        </section>)}
      </fieldset>
      <footer className="preferences-footer"><div className="preferences-actions"><button type="button" className="button secondary" disabled={saving||!dirty} onClick={cancel}>Cancel</button><button className="button primary" disabled={saving||!dirty}>{saving?<LoaderCircle size={16} className="spin"/>:<Check size={16}/>} {saving?'Saving…':'Save'}</button></div></footer>
    </form>
  </section>;
}
