import React,{useEffect,useRef,useState} from 'react';
import {Check,ChevronLeft,ChevronRight,LoaderCircle,Plus,Search} from 'lucide-react';
import {loadDirectoryPage} from './storage';
import {newApplication} from './company-access';
import CareerEmailsField from './CareerEmailsField';
import {normalizeCareerEmails} from './company-emails';
import ApplicationMethods from './ApplicationMethods';

const today=()=>{const date=new Date();return `${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;};
const newCompany=()=>({id:crypto.randomUUID(),name:'',website:'',email:'',address:'',careerEmails:'',city:'',country:'',industry:'',category_id:'',category:'',contacts:[],applications:[],extra:{}});

export default function AddApplication({lookups,onSave,onCancel}){
  const [search,setSearch]=useState(''),[query,setQuery]=useState(''),[page,setPage]=useState(1);
  const [rows,setRows]=useState([]),[total,setTotal]=useState(0),[loading,setLoading]=useState(true),[searchError,setSearchError]=useState('');
  const [company,setCompany]=useState(null),[creating,setCreating]=useState(false),[newRecord,setNewRecord]=useState(newCompany);
  const [saving,setSaving]=useState(false),[error,setError]=useState('');
  const applicationId=useRef(crypto.randomUUID());
  const statuses=lookups.application_statuses;
  const [fields,setFields]=useState(()=>({role:'',status:statuses.find(s=>s.name==='Applied')?.name||statuses[0]?.name||'Applied',priority:'Normal',appliedDate:today(),followupDate:'',followup:'',notes:'',methods:[]}));
  useEffect(()=>{const timer=setTimeout(()=>{setQuery(search.trim());setPage(1);},300);return()=>clearTimeout(timer);},[search]);
  useEffect(()=>{
    if(creating||company)return;
    let active=true;setLoading(true);setSearchError('');setRows([]);
    loadDirectoryPage({search:query,sort:'name',today:today()},page,10).then(result=>{
      if(active){setRows(result.rows);setTotal(result.total);}
    }).catch(e=>{if(active)setSearchError(e.message);}).finally(()=>{if(active)setLoading(false);});
    return()=>{active=false;};
  },[query,page,creating,company]);
  const change=(key,value)=>setFields(previous=>({...previous,[key]:value}));
  async function submit(event){
    event.preventDefault();setError('');
    const base=creating?newRecord:company;
    if(!base?.name.trim()){setError('Select a company or enter a new company name.');return;}
    const status=statuses.find(s=>s.name===fields.status);
    if(!status){setError('Choose an application status.');return;}
    setSaving(true);
    try{
      await onSave({...newApplication({...base,name:base.name.trim(),careerEmails:creating?normalizeCareerEmails(base.careerEmails):base.careerEmails}),...fields,applicationId:applicationId.current,application_status_id:status.id});
    }catch(e){setError(e.message||'Could not save the application.');setSaving(false);}
  }
  return <section className="panel application-entry">
    <form onSubmit={submit}>
      <fieldset disabled={saving} className="application-entry-fields">
        <div className="application-company-step"><h2>1. Choose a company</h2>
          {!creating&&!company&&<>
            <div className="search"><Search size={17}/><input aria-label="Find a company for your application" placeholder="Search companies…" value={search} onChange={e=>setSearch(e.target.value)}/></div>
            {loading?<p className="application-search-status" role="status"><LoaderCircle className="spin" size={17}/>Finding companies…</p>:<>
              {searchError?<p className="error-box" role="alert">{searchError}</p>:<>
                <div className="application-company-options">{rows.map(row=><button type="button" key={row.id} onClick={()=>{setCompany(row);setError('');}}><strong>{row.name}</strong><small>{[row.website,row.city,row.country].filter(Boolean).join(' · ')||'Company details'}</small></button>)}</div>
                {!rows.length&&<p className="muted">No companies found. You can add the company below.</p>}
                {total>10&&<div className="application-company-pages"><button type="button" className="icon" aria-label="Previous company results" disabled={page===1} onClick={()=>setPage(p=>p-1)}><ChevronLeft size={17}/></button><span>Page {page} of {Math.max(1,Math.ceil(total/10))}</span><button type="button" className="icon" aria-label="Next company results" disabled={page>=Math.ceil(total/10)} onClick={()=>setPage(p=>p+1)}><ChevronRight size={17}/></button></div>}
              </>}
            </>}
            <button type="button" className="button secondary" onClick={()=>{setCreating(true);setNewRecord({...newRecord,name:search.trim()});setError('');}}><Plus size={16}/>Add a company</button>
          </>}
          {company&&!creating&&<div className="application-selected-company"><div><strong>{company.name}</strong><small>{[company.website,company.city,company.country].filter(Boolean).join(' · ')}</small></div><button type="button" className="text-button" onClick={()=>setCompany(null)}>Change company</button></div>}
          {creating&&<>
            <div className="section-inline"><p className="muted">The company will be shared with all members.</p><button type="button" className="text-button" onClick={()=>setCreating(false)}>Select an existing company</button></div>
            <div className="form-grid">
              <label className="field"><span>Company name</span><input required maxLength={300} value={newRecord.name} onChange={e=>setNewRecord({...newRecord,name:e.target.value})}/></label>
              <label className="field"><span>Website</span><input value={newRecord.website} placeholder="https://example.com" onChange={e=>setNewRecord({...newRecord,website:e.target.value})}/></label>
<label className="field"><span>Company email</span><input type="email" value={newRecord.email} onChange={event=>setNewRecord({...newRecord,email:event.target.value})}/></label><label className="field span-2"><span>Company address</span><textarea rows={3} value={newRecord.address} onChange={event=>setNewRecord({...newRecord,address:event.target.value})}/></label><CareerEmailsField value={newRecord.careerEmails} onChange={value=>setNewRecord({...newRecord,careerEmails:value})}/><label className="field"><span>Category</span><select value={newRecord.category_id} onChange={e=>setNewRecord({...newRecord,category_id:e.target.value,category:lookups.categories.find(c=>c.id===e.target.value)?.name||''})}><option value="">Uncategorized</option>{lookups.categories.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
              {['industry','city','country'].map(key=><label className="field" key={key}><span>{key[0].toUpperCase()+key.slice(1)}</span><input value={newRecord[key]} onChange={e=>setNewRecord({...newRecord,[key]:e.target.value})}/></label>)}
            </div>
          </>}
        </div>
        {(creating||company)&&<div className="application-details-step"><h2>2. Application details</h2><p className="muted">Your application details are private to your account.</p>
          <div className="form-grid">
            <label className="field"><span>Role / job title</span><input required value={fields.role} onChange={e=>change('role',e.target.value)}/></label>
            <label className="field"><span>Application status</span><select value={fields.status} onChange={e=>change('status',e.target.value)}>{statuses.map(status=><option key={status.id} value={status.name}>{status.name}</option>)}</select></label>
            <label className="field"><span>Priority</span><select value={fields.priority} onChange={e=>change('priority',e.target.value)}>{['Normal','High','Low'].map(value=><option key={value}>{value}</option>)}</select></label>
            <label className="field"><span>Applied date</span><input type="date" value={fields.appliedDate} onChange={e=>change('appliedDate',e.target.value)}/></label>
            <label className="field"><span>Follow-up date</span><input type="date" value={fields.followupDate} onChange={e=>change('followupDate',e.target.value)}/></label>
            <label className="field"><span>Follow-up action</span><input value={fields.followup} onChange={e=>change('followup',e.target.value)}/></label>
            <label className="field span-2"><span>My notes</span><textarea rows={4} value={fields.notes} onChange={e=>change('notes',e.target.value)}/></label>
          </div>
          <ApplicationMethods value={fields.methods} onChange={value=>change('methods',value)} disabled={saving}/>
        </div>}
      </fieldset>
      {error&&<p role="alert" className="error-box">{error}</p>}
      <div className="application-entry-actions"><button type="button" className="button secondary" disabled={saving} onClick={onCancel}>Cancel</button><button className="button primary" disabled={saving||(!creating&&!company)}>{saving?<LoaderCircle size={16} className="spin"/>:<Check size={16}/>}Save application</button></div>
    </form>
  </section>;
}
