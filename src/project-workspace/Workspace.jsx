import {showToast,notifyError} from '../notifications';
import React,{useEffect,useRef,useState} from 'react';
import {Plus,RefreshCw,X,ChevronLeft,ChevronRight,Pencil,KeyRound,ShieldCheck} from 'lucide-react';
import {createPortal} from 'react-dom';
import {workspaceCall,manageCredentials,hasPermission,canView,money} from './api';
import './workspace.css';
import {registrationIdentifiers} from '../../supabase/functions/_shared/login-identifier';
import PasswordField from '../components/PasswordField';
import PreferencesPanel,{PreferencesSkeleton} from './PreferencesPanel';
import PermissionAccordion from './PermissionAccordion';
import {ListSkeleton,TableSkeleton} from '../components/Skeleton';

const MODULES=[['projects','Projects'],['clients','Clients'],['leads','Leads'],['milestones','Milestones'],['tickets','Tickets'],['requirements','Requirements'],['invoices','Invoices'],['earnings','Earnings'],['users','Users'],['roles','Roles & permissions'],['preferences','Preferences']];
const PROJECT_STATUSES=['New','In progress','On hold','Completed','Cancelled'];
const AUDITED_MODULES=new Set(['clients','leads','projects','milestones','tickets','requirements']);
const today=()=>{const date=new Date();return `${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;};
function auditDate(value){return value?new Date(value).toLocaleString(undefined,{dateStyle:'medium',timeStyle:'short'}):'—';}
const options=values=>values.map(value=>({id:value,name:value}));
const roleLabel=role=>`${role.name}${role.kind==='designation'?' (designation)':''}`;
function configuredCommissionChoices(preferences,origin,currency){
  const prefix=origin==='client'?'client':'employee';
  return [
    {id:'percentage',name:`Percentage (${preferences[`${prefix}_rate`]}%)`},
    {id:'fixed',name:`Fixed amount (${money(preferences[`${prefix}_fixed_amount`]??0,currency)})`},
  ];
}
function defaultCommission(preferences,origin){
  const prefix=origin==='client'?'client':'employee';
  const mode=preferences[`${prefix}_commission_mode`]||'percentage';
  const value=mode==='fixed'?preferences[`${prefix}_fixed_amount`]??0:preferences[`${prefix}_rate`];
  return {mode,value};
}
function commissionLabel(mode,value,currency){return mode==='fixed'?`${money(value,currency)} fixed`:`${value}%`;}
function Field({label,value,onChange,type='text',choices,required=false,disabled=false,area=false,min,max,step}){
  return <label className={`field ${area?'span-2':''}`}><span>{label}</span>{choices?<select value={value??''} required={required} disabled={disabled} onChange={event=>onChange(event.target.value)}><option value="">Select…</option>{choices.map(option=><option key={option.id} value={option.id}>{option.name||option.title}</option>)}</select>:area?<textarea rows={3} disabled={disabled} value={value??''} onChange={event=>onChange(event.target.value)}/>:<input type={type} required={required} disabled={disabled} min={min} max={max} step={step} value={value??''} onChange={event=>onChange(event.target.value)}/>}</label>;
}
function Toggle({label,checked,onChange,disabled=false}){return <label className="work-toggle"><input type="checkbox" checked={Boolean(checked)} disabled={disabled} onChange={event=>onChange(event.target.checked)}/><span>{label}</span></label>;}

export default function Workspace({user,module='projects',onContextChange,headerActionsTarget}){
  const tab=module;
  const [context,setContext]=useState(null),[rows,setRows]=useState([]),[total,setTotal]=useState(0),[page,setPage]=useState(1);
  const [search,setSearch]=useState(''),[query,setQuery]=useState(''),[loading,setLoading]=useState(true),[busy,setBusy]=useState(false);
  const [editor,setEditor]=useState(null),[deleting,setDeleting]=useState(null),[revision,setRevision]=useState(0);
  const [preferencesDirty,setPreferencesDirty]=useState(false);
  const locked=useRef(false),request=useRef(0);
  const has=key=>hasPermission(context,key);
  useEffect(()=>{
    const resume=()=>{if(!locked.current&&!editor&&!preferencesDirty&&!deleting)setRevision(value=>value+1);};
    window.addEventListener('careerdesk:resume',resume);
    return()=>window.removeEventListener('careerdesk:resume',resume);
  },[editor,preferencesDirty,deleting]);
  useEffect(()=>{const timer=setTimeout(()=>{setQuery(search.trim());setPage(1);},300);return()=>clearTimeout(timer);},[search]);
  useEffect(()=>{
    let active=true;setLoading(true);
    workspaceCall('work_context').then(data=>{if(active){setContext(data);onContextChange?.(data);}}).catch(e=>{if(active){notifyError(e);setLoading(false);}});
    return()=>{active=false;};
  },[user.id,revision,onContextChange]);
  useEffect(()=>{
    if(!context)return;
    const id=++request.current;setLoading(true);
    if(['roles','preferences'].includes(tab)){setRows([]);setTotal(0);setLoading(false);return;}
    workspaceCall('work_list',{p_kind:tab,p_page:page,p_search:query}).then(data=>{if(request.current===id){const lastPage=Math.max(1,Math.ceil(data.total/50));if(page>lastPage){setPage(lastPage);return;}setRows(data.rows);setTotal(data.total);}}).catch(e=>{if(request.current===id){setRows([]);notifyError(e);}}).finally(()=>{if(request.current===id)setLoading(false);});
    return()=>{request.current++;};
  },[context,tab,page,query]);
  useEffect(()=>{if(!editor||busy)return;const close=event=>{if(event.key==='Escape')setEditor(null);};document.addEventListener('keydown',close);return()=>document.removeEventListener('keydown',close);},[editor,busy]);
  async function perform(action,message){
    if(locked.current)return;locked.current=true;setBusy(true);
    try{const result=await action();setEditor(null);setDeleting(null);showToast(result?.message||message,result?.severity==='warning'?'warning':'success');setRevision(value=>value+1);}
    catch(e){notifyError(e);}finally{locked.current=false;setBusy(false);}
  }
  const visibleTabs=MODULES.filter(([key])=>key==='preferences'?has('preferences.manage'):key==='roles'?has('roles.manage'):key==='users'?has('users.manage')||has('roles.manage'):key==='milestones'?canView(context,'projects'):canView(context,key)||has(`${key}.create`));
  const person=id=>context?.people.find(item=>item.id===id)?.name||'Not assigned';
  const project=id=>context?.projects.find(item=>item.id===id);
  const client=id=>context?.clients.find(item=>item.id===id)?.name||'Client';
  const set=(key,value)=>setEditor(previous=>({...previous,record:{...previous.record,[key]:value}}));
  function begin(kind,record){
    setDeleting(null);
    const defaults={
      clients:{name:'',email:'',phone:'',notes:'',user_id:'',added_by:user.id},
      leads:{title:'',client_id:'',description:'',amount:0,status:'New',added_by:user.id},
      projects:{title:'',client_id:'',description:'',amount:0,origin:context.isEmployee?'employee':'client',status:'New',progress:0,lead_manager_id:context.isEmployee?user.id:'',developer_ids:[],lead_id:'',policy:context.preferences.project_policy},
      milestones:{title:'',project_id:'',completed:false},tickets:{title:'',project_id:'',description:'',status:'Open',response:''},requirements:{title:'',project_id:'',description:'',status:'Open',response:''},
      invoices:{project_id:'',amount:0,paid_amount:0,issued_on:today(),due_on:'',notes:''},roles:{name:'',kind:'designation',permissions:[]},
      register:{name:'',email:'',phone:'',password:'',role_ids:[]},credentials:{user_id:record?.id,password:''},
    };
    const next=record?{...record}:defaults[kind]||{};
    if(['clients','leads'].includes(kind))next.added_by=next.added_by||next.owner_id||user.id;
    setEditor({kind,record:next});
  }
  async function save(event){
    event.preventDefault();
    const {kind,record}=editor;
    if(kind==='register'&&!record.role_ids.length){showToast('Assign at least one role before registering a user.','warning');return;}
    await perform(async()=>{
      if(kind==='register'){const {email,phone,...details}=record;return manageCredentials({action:'create',...details,...registrationIdentifiers({email,phone})});}
      if(kind==='credentials')return manageCredentials({action:'reset_password',user_id:record.user_id,password:record.password});
      await workspaceCall('work_save',{p_kind:kind,p_record:record});
    },editor.kind==='register'?'User registered. Provide their login details and password to them securely.':editor.kind==='credentials'?'Password updated successfully.':'Changes saved.');
  }
  async function savePreferences(record){
    if(locked.current)throw Error('A save is already in progress.');
    locked.current=true;setBusy(true);
    try{
      await workspaceCall('work_save',{p_kind:'preferences',p_record:record});
      // The preferences update increments its version in the same transaction.
      const next={...record,version:Number(record.version)+1};
      setContext(previous=>({...previous,preferences:next}));
    }finally{locked.current=false;setBusy(false);}
  }
  function canCreate(){return tab==='milestones'?context.projects.some(item=>item.can_progress):has(`${tab}.create`);}
  function field(key,label,config={}){return <Field key={key} label={label} value={editor.record[key]} onChange={value=>set(key,value)} {...config}/>;}
  function checks(key,items){return <div className="work-checks">{items.map(item=><Toggle key={item.id} label={item.name} checked={(editor.record[key]||[]).includes(item.id)} onChange={checked=>set(key,checked?[...(editor.record[key]||[]),item.id]:(editor.record[key]||[]).filter(id=>id!==item.id))}/>)}</div>;}
  function renderForm(){
    const {kind,record}=editor;
    const commission=defaultCommission(context.preferences,record.origin);
    if(kind==='clients')return <>{field('name','Client name',{required:true})}{field('email','Email',{type:'email'})}{field('phone','Phone')}{has('users.manage')&&field('user_id','Client account',{choices:context.people.filter(item=>item.client)})}{context.isAdmin&&field('added_by','Added by',{choices:context.people,required:true})}{field('notes','Notes',{area:true})}</>;
    if(kind==='leads')return <>{field('title','Lead title',{required:true})}{field('client_id','Client',{choices:context.clients,required:true})}{field('amount',`Estimated amount (${context.preferences.currency})`,{type:'number',min:0,step:'.01',required:true})}{field('status','Status',{choices:options(['New','Contacted','Qualified','Won','Lost']),required:true})}{context.isAdmin&&field('added_by','Added by',{choices:context.people,required:true})}{field('description','Details',{area:true})}</>;
    if(kind==='projects')return <>
      {field('title','Project name',{required:true})}{field('client_id','Client',{choices:context.clients,required:true})}
      {!record.id&&context.isEmployee&&context.isClient&&field('origin','Introduced as',{choices:options(['employee','client']),required:true})}
      {field('amount',`Project amount (${record.currency||context.preferences.currency})`,{type:'number',min:0,step:'.01',required:true})}
      {field('status','Status',{choices:options(PROJECT_STATUSES),required:true})}
      {has('earnings.manage')&&<>
        <Field label="Introduction commission type" value={record.commission_mode||'default'} disabled={record.commission_paid} choices={[...(!record.id?[{id:'default',name:`Use default (${commissionLabel(commission.mode,commission.value,context.preferences.currency)})`}]:[]),...configuredCommissionChoices(context.preferences,record.origin,record.currency||context.preferences.currency)]} required onChange={mode=>setEditor(previous=>{
          const next={...previous.record};
          if(mode==='default'){delete next.commission_mode;delete next.commission_value;}
          else{next.commission_mode=mode;next.commission_value=mode==='fixed'?(context.preferences[`${next.origin}_fixed_amount`]??0):(context.preferences[`${next.origin}_rate`]??0);}
          return {...previous,record:next};
        })}/>
        {record.commission_mode&&field('commission_value',record.commission_mode==='fixed'?`Fixed commission (${record.currency||context.preferences.currency})`:'Commission (%)',{type:'number',min:0,max:record.commission_mode==='fixed'?999999999999.99:100,step:'.01',required:true,disabled:record.commission_paid})}
      </>}
      {has('projects.assign')&&<>{field('lead_manager_id','Lead manager',{choices:context.people.filter(item=>item.employee)})}<div className="field span-2"><span>Developers</span>{checks('developer_ids',context.people.filter(item=>item.employee))}</div></>}
      {record.id&&record.progress_mode==='percentage'&&record.can_progress&&field('progress','Progress (%)',{type:'number',min:0,max:100,step:'.01',required:true})}
      {field('description','Project description',{area:true})}{field('policy','Project policy',{area:true})}
      <p className="info-note span-2">{record.id?`Introduced by ${person(record.introduced_by)} · ${record.origin} introduction.${record.commission_paid?' Commission already paid.':''}`:`${commissionLabel(record.commission_mode||commission.mode,record.commission_value??commission.value,context.preferences.currency)} introduction commission. ${record.origin==='employee'?'You become the lead manager.':'A lead manager is assigned separately.'}`}</p>
    </>;
    if(kind==='progress')return <>{field('progress','Progress (%)',{type:'number',min:0,max:100,step:'.01',required:true})}{field('status','Status',{choices:options(PROJECT_STATUSES),required:true})}</>;
    if(kind==='milestones')return <>{field('project_id','Project',{choices:context.projects.filter(item=>item.can_progress),required:true,disabled:Boolean(record.id)})}{field('title','Milestone',{required:true})}<Toggle label="Completed" checked={record.completed} onChange={checked=>set('completed',checked)}/><p className="info-note span-2">Progress updates from completed milestones.</p></>;
    if(['tickets','requirements'].includes(kind))return <>{field('project_id','Project',{choices:context.projects,required:true,disabled:Boolean(record.id)})}{field('title','Title',{required:true})}{field('description','Description',{area:true})}{record.id&&<>{field('status','Status',{choices:options(['Open','In progress','Resolved','Closed']),required:true})}{field('response','Response',{area:true})}</>}</>;
    if(kind==='invoices')return <>{field('project_id','Project',{choices:context.projects,required:true,disabled:Boolean(record.id)})}{field('amount',`Amount (${project(record.project_id)?.currency||context.preferences.currency})`,{type:'number',min:'.01',step:'.01',required:true})}{field('paid_amount','Amount received',{type:'number',min:0,max:record.amount,step:'.01',required:true})}{field('issued_on','Issue date',{type:'date',required:true})}{field('due_on','Due date',{type:'date',min:record.issued_on})}{field('notes','Invoice notes',{area:true})}<p className="info-note span-2">{record.number||`Invoice number is assigned on save. Default payment term: ${context.preferences.invoice_due_days} days.`}</p></>;
    if(kind==='earnings')return <>
      <p className="info-note span-2">{money(record.amount,record.project_currency||project(record.project_id)?.currency)} · {commissionLabel(record.commission_mode,record.commission_mode==='fixed'?record.fixed_amount:record.rate,record.project_currency||project(record.project_id)?.currency)} · {person(record.beneficiary_id)}. Payment records are final once marked paid.</p>
      <Toggle label="Eligible for payment" checked={record.eligible} disabled={(record.commission_trigger||project(record.project_id)?.commission_trigger)!=='manual'} onChange={checked=>set('eligible',checked)}/>
      <Toggle label="Mark paid" checked={record.paid} disabled={!record.eligible} onChange={checked=>set('paid',checked)}/>
      {record.paid&&<>{field('paid_on','Payment date',{type:'date',required:true})}{field('payment_reference','Payment reference',{required:true})}</>}
    </>;
    if(kind==='roles')return <>
      {field('name','Role name',{required:true,disabled:record.system_role})}{field('kind','Role type',{choices:options(['employee','client','designation','admin']),required:true,disabled:record.system_role})}
      <p className="info-note span-2">Users combine permissions from every assigned role. Assign Employee alongside employee designations. Admin roles always have full workspace access. “Own” includes introduced, managed, developed, or client-owned projects; “all” permits records from everyone.</p>
    </>;
    if(kind==='memberships')return <><p className="info-note span-2">Select roles and designations.</p><div className="span-2">{checks('role_ids',context.roles.map(role=>({id:role.id,name:roleLabel(role)})))}</div></>;
    if(kind==='user_profile')return <>{field('display_name','Full name',{required:true})}{field('phone','Contact phone')}</>;
    if(kind==='register')return <>{field('name','Full name',{required:true})}{field('email','Email address',{type:'email'})}{field('phone','Mobile number (with country code)',{type:'tel'})}<PasswordField label="Password (12–128 characters)" autoComplete="new-password" minLength={12} maxLength={128} required value={record.password} onChange={event=>set('password',event.target.value)}/><div className="field span-full work-role-picker"><span>Roles</span>{checks('role_ids',context.roles.map(role=>({id:role.id,name:roleLabel(role)})))}</div><p className="info-note span-2">No invitation is sent. Share the login credentials securely.</p></>;
    if(kind==='credentials')return <PasswordField label="New password (12–128 characters)" autoComplete="new-password" required minLength={12} maxLength={128} value={record.password} onChange={event=>set('password',event.target.value)}/>;
    return null;
  }
  function columns(){
    if(tab==='projects')return ['Project / client','Lead manager / developers','Amount','Progress','Status'];
    if(tab==='clients')return ['Client','Email','Phone','Account'];
    if(tab==='leads')return ['Lead','Client','Estimated amount','Status'];
    if(tab==='milestones')return ['Milestone','Project','Completed'];
    if(['tickets','requirements'].includes(tab))return ['Title / description','Project','Status / response'];
    if(tab==='invoices')return ['Invoice / project','Amount','Received','Due'];
    if(tab==='earnings')return ['Project / beneficiary','Commission','Earnings','Payment status'];
    return ['Name','Email','Phone','Roles'];
  }
  function cells(row){
    const associated=project(row.project_id)||{title:row.project_title,currency:row.project_currency};
    if(tab==='projects')return <><td><strong>{row.title}</strong><small>{client(row.client_id)}</small><small>{row.description}</small>{row.policy&&<details><summary>Project policy</summary><p className="work-prose">{row.policy}</p></details>}</td><td>{person(row.lead_manager_id)}<small>{row.developer_ids.map(person).join(', ')||'No developer assigned'}</small><small>Introduced by {person(row.introduced_by)}</small></td><td>{money(row.amount,row.currency)}</td><td><progress max={100} value={row.progress}/><small>{row.progress}% · {row.progress_mode}</small></td><td>{row.status}</td></>;
    if(tab==='clients')return <><td><strong>{row.name}</strong><small>{row.notes}</small></td><td>{row.email||'—'}</td><td>{row.phone||'—'}</td><td>{row.user_id?person(row.user_id):'Not linked'}</td></>;
    if(tab==='leads')return <><td><strong>{row.title}</strong><small>{row.description}</small></td><td>{client(row.client_id)}</td><td>{money(row.amount,context.preferences.currency)}</td><td>{row.status}</td></>;
    if(tab==='milestones')return <><td>{row.title}</td><td>{associated?.title||'Project'}</td><td>{row.completed?'Yes':'No'}</td></>;
    if(['tickets','requirements'].includes(tab))return <><td><strong>{row.title}</strong><small className="work-prose">{row.description}</small></td><td>{associated?.title||'Project'}</td><td>{row.status}<small className="work-prose">{row.response}</small></td></>;
    if(tab==='invoices')return <><td><strong>{row.number}</strong><small>{associated?.title}</small><small className="work-prose">{row.notes}</small></td><td>{money(row.amount,associated?.currency)}</td><td>{money(row.paid_amount,associated?.currency)}<small>{Number(row.paid_amount)>=Number(row.amount)?'Paid':Number(row.paid_amount)>0?'Part paid':'Unpaid'}</small></td><td>{row.due_on}</td></>;
    if(tab==='earnings')return <><td><strong>{associated?.title||'Project'}</strong><small>{row.beneficiary_name||person(row.beneficiary_id)}</small></td><td>{commissionLabel(row.commission_mode,row.commission_mode==='fixed'?row.fixed_amount:row.rate,associated?.currency)}</td><td>{money(row.amount,associated?.currency)}</td><td>{row.paid?'Paid':row.eligible?'Payable':'Pending eligibility'}<small>{row.paid_on} {row.payment_reference}</small></td></>;
    const assignedRoles=row.role_ids.map(id=>context.roles.find(role=>role.id===id)).filter(Boolean);
    return <><td>{row.display_name}</td><td>{row.email||'—'}</td><td>{row.login_phone||row.phone||'—'}{row.login_phone&&row.phone&&row.phone!==row.login_phone&&<small>Contact: {row.phone}</small>}</td><td>{assignedRoles.length?<div className="user-role-badges">{assignedRoles.map(role=><span key={role.id} className={`user-role-badge user-role-${role.kind}`}>{role.name}</span>)}</div>:<span className="muted">No workspace roles</span>}</td></>;
  }
  function auditCells(row){
    if(!AUDITED_MODULES.has(tab))return null;
    return <>
      <td data-label="Added by / at" className="workspace-audit-cell">
        <strong>{row.added_by_name||'Unknown'}</strong>
        <small>{auditDate(row.added_at||row.created_at)}</small>
        {row.created_by&&row.created_by!==row.added_by&&<small>Recorded by {row.created_by_name||'Unknown'}</small>}
      </td>
      <td data-label="Updated by / at" className="workspace-audit-cell">
        <strong>{row.updated_by_name||'Unknown'}</strong>
        <small>{auditDate(row.updated_at)}</small>
      </td>
    </>;
  }
  const activeVisible=visibleTabs.some(([key])=>key===tab);
  const pageActions=<><button className="button secondary" disabled={busy||loading||preferencesDirty} onClick={()=>setRevision(value=>value+1)}><RefreshCw size={15}/>Refresh</button>{context&&activeVisible&&(
    tab==='preferences'?null:
    tab==='roles'?<button className="button primary" disabled={busy||loading} onClick={()=>begin('roles')}><Plus size={15}/>Add role</button>:
    tab==='users'?has('users.manage')&&has('roles.manage')&&<button className="button primary" disabled={busy||loading} onClick={()=>begin('register')}><Plus size={15}/>Register user</button>:
    canCreate()&&<button className="button primary" disabled={busy||loading} onClick={()=>begin(tab)}><Plus size={15}/>Add {({projects:'project',clients:'client',leads:'lead',milestones:'milestone',tickets:'ticket',requirements:'requirement',invoices:'invoice'})[tab]}</button>
  )}</>;
  return <div className="work-space">
    {headerActionsTarget?createPortal(pageActions,headerActionsTarget):<div className="workspace-heading-actions">{pageActions}</div>}
    
    {!context?loading?(tab==='preferences'?<PreferencesSkeleton/>:tab==='roles'?<section className="panel"><ListSkeleton label="Loading roles"/></section>:<section className="panel"><TableSkeleton toolbar columns={5} label="Loading workspace"/></section>):<div className="empty"><p>Workspace unavailable.</p><button className="button secondary" onClick={()=>setRevision(value=>value+1)}>Retry</button></div>:!visibleTabs.length?<section className="panel"><div className="empty">Your account has no project workspace access yet. Ask an administrator to assign your roles.</div></section>:!activeVisible?<div className="empty">You do not have permission to view this section.</div>:tab==='preferences'?<PreferencesPanel preferences={context.preferences} onSave={savePreferences} onDirtyChange={setPreferencesDirty}/>:tab==='roles'?<PermissionAccordion roles={context.roles} catalog={context.permissionCatalog} busy={busy||loading} onSave={record=>perform(()=>workspaceCall('work_save',{p_kind:'roles',p_record:record}),'Role permissions saved.')} onDelete={record=>setDeleting({kind:'roles',record})}/>:<section className="panel">
      <div className="table-toolbar"><input aria-label={`Search ${tab}`} placeholder={`Search ${tab}…`} value={search} onChange={event=>setSearch(event.target.value)}/><span className="muted">{total} records</span></div>
      {loading?<TableSkeleton columns={columns().length+(AUDITED_MODULES.has(tab)?3:1)} label={`Loading ${tab}`}/>:<div className="table-scroll"><table><thead><tr>{columns().map(label=><th key={label}>{label}</th>)}{AUDITED_MODULES.has(tab)&&<><th>ADDED BY / AT</th><th>UPDATED BY / AT</th></>}<th>ACTIONS</th></tr></thead><tbody>{rows.map(row=><tr key={row.id}>{React.Children.map(cells(row).props.children,(cell,index)=>React.cloneElement(cell,{'data-label':columns()[index]}))}{auditCells(row)}<td data-label="Actions"><div className="work-actions">
        {row.can_edit&&<button className="text-button" disabled={busy} onClick={()=>begin(tab,row)}>{tab==='earnings'?'Manage payment':'Edit'}</button>}
        {tab==='projects'&&row.can_progress&&row.progress_mode==='percentage'&&<button className="text-button" onClick={()=>begin('progress',row)}>Update progress</button>}
        {tab==='leads'&&has('projects.create')&&(context.isEmployee||context.isClient)&&<button className="text-button" onClick={()=>begin('projects',{title:row.title,client_id:row.client_id,lead_id:row.id,description:row.description,amount:row.amount,status:'New',origin:context.isEmployee?'employee':'client',lead_manager_id:context.isEmployee?user.id:'',developer_ids:[],policy:context.preferences.project_policy})}>Create project</button>}
        {tab==='users'&&<>{has('users.manage')&&<><button type="button" className="user-action user-action-edit" title="Edit user" aria-label="Edit user" onClick={()=>begin('user_profile',row)}><Pencil size={17}/></button>{row.can_credentials&&<button type="button" className="user-action user-action-password" title="Set password" aria-label="Set password" onClick={()=>begin('credentials',{user_id:row.id,password:''})}><KeyRound size={17}/></button>}</>}{has('roles.manage')&&<button type="button" className="user-action user-action-roles" title="Assign roles" aria-label="Assign roles" onClick={()=>begin('memberships',{user_id:row.id,role_ids:row.role_ids})}><ShieldCheck size={17}/></button>}</>}
        {row.can_delete&&<button className="text-button danger" disabled={busy} onClick={()=>setDeleting({kind:tab,record:row})}>Delete</button>}
      </div></td></tr>)}</tbody></table>{!rows.length&&<div className="empty">No {tab} found.</div>}</div>}
      <footer className="pagination"><span>Page {page} of {Math.max(1,Math.ceil(total/50))}</span><div><button className="icon" aria-label="Previous workspace page" disabled={loading||page===1} onClick={()=>setPage(value=>value-1)}><ChevronLeft size={17}/></button><button className="icon" aria-label="Next workspace page" disabled={loading||page*50>=total} onClick={()=>setPage(value=>value+1)}><ChevronRight size={17}/></button></div></footer>
    </section>}
    {deleting&&<div className="overlay"><section className="modal" role="dialog" aria-modal="true" aria-label="Delete workspace record"><header><h2>Delete record?</h2></header><div className="modal-body"><p>This permanently removes this record. Records with financial history or linked records may need to be cancelled or unlinked instead.</p></div><footer className="modal-footer"><button className="button secondary" disabled={busy} onClick={()=>setDeleting(null)}>Cancel</button><button className="button danger" disabled={busy} onClick={()=>perform(()=>workspaceCall('work_delete',{p_kind:deleting.kind,p_id:deleting.kind==='roles'?(deleting.record.permission_id||deleting.record.id):deleting.record.id,p_version:deleting.record.version}),'Record deleted.')}>Delete</button></footer></section></div>}
    {editor&&<div className="overlay"><section className="modal wide work-editor" role="dialog" aria-modal="true" aria-label={`Manage ${editor.kind}`}><header><h2>{editor.kind==='register'?'Register user':editor.kind==='roles'?(editor.record.id?`Manage permissions · ${editor.record.name}`:'Add role'):`Manage ${editor.kind.replaceAll('_',' ')}`}</h2><button className="icon" type="button" aria-label="Close workspace editor" disabled={busy} onClick={()=>{setEditor(null);}}><X size={19}/></button></header><form onSubmit={save}><div className="modal-body"><fieldset disabled={busy} className="form-grid work-fields">{renderForm()}</fieldset></div><footer className="modal-footer"><button type="button" className="button secondary" disabled={busy} onClick={()=>{setEditor(null);}}>Cancel</button><button className="button primary" disabled={busy}>{busy?'Saving…':'Save'}</button></footer></form></section></div>}
  </div>;
}
