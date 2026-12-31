import {showToast,notifyError} from './notifications';
import React,{useEffect,useRef,useState} from 'react';
import {ChevronLeft,ChevronRight,Search} from 'lucide-react';
import {supabase} from './supabase';
import {TableSkeleton} from './components/Skeleton';

export default function AdminUsers({refreshToken}){
  const [rows,setRows]=useState([]),[total,setTotal]=useState(0),[page,setPage]=useState(1),[pageSize,setPageSize]=useState(25);
  const [search,setSearch]=useState(''),[query,setQuery]=useState(''),[loading,setLoading]=useState(true),[error,setError]=useState('');
  const pending=useRef(new Map());
  useEffect(()=>{const timer=setTimeout(()=>{setQuery(search.trim());setPage(1);},300);return()=>clearTimeout(timer);},[search]);
  useEffect(()=>{
    let active=true;setLoading(true);setError('');
    const args={p_page:page,p_page_size:pageSize,p_search:query};
    const key=JSON.stringify([refreshToken,args]);
    let request=pending.current.get(key);
    if(!request){request=Promise.resolve(supabase.rpc('admin_users',args)).finally(()=>pending.current.delete(key));pending.current.set(key,request);}
    request.then(({data,error})=>{
      if(!active)return;
      if(error)throw Error(error.code==='PGRST202'?'Apply migration 202612180008_admin_users.sql to enable the Users page.':error.message);
      const pages=Math.max(1,Math.ceil(data.total/pageSize));
      if(page>pages){setPage(pages);return;}
      setRows(data.rows);setTotal(data.total);
    }).catch(e=>{if(active){setError(e.message);notifyError(e);setRows([]);}}).finally(()=>{if(active)setLoading(false);});
    return()=>{active=false;};
  },[page,pageSize,query,refreshToken]);
  const pages=Math.max(1,Math.ceil(total/pageSize));
  return <section className="panel admin-users">
    <div className="table-toolbar"><div className="search"><Search size={17}/><input aria-label="Search users" placeholder="Search name, email, phone, or role…" value={search} onChange={e=>setSearch(e.target.value)}/></div><span className="muted">{total.toLocaleString()} users</span></div>
    {error&&<p className="muted">Unable to load users.</p>}
    {loading?<TableSkeleton columns={7} label="Loading users"/>:!error&&<>
      <div className="table-scroll"><table><thead><tr><th>NAME</th><th>EMAIL</th><th>PHONE</th><th>ROLE</th><th>COMPANIES</th><th>JOINED</th><th>UPDATED</th></tr></thead><tbody>{rows.map(member=><tr key={member.id}><td><strong>{member.display_name}</strong></td><td>{member.email||'—'}</td><td>{member.phone||'—'}</td><td>{member.role_name}</td><td>{Number(member.company_count).toLocaleString()}</td><td>{new Date(member.created_at).toLocaleDateString()}</td><td>{new Date(member.updated_at).toLocaleDateString()}</td></tr>)}</tbody></table></div>
      {!rows.length&&<div className="empty">No matching users.</div>}
    </>}
    <footer className="pagination"><label>Rows per page <select aria-label="Users per page" value={pageSize} onChange={e=>{setPageSize(Number(e.target.value));setPage(1);}}>{[10,25,50,100].map(n=><option key={n} value={n}>{n}</option>)}</select></label><span>{total.toLocaleString()} users</span><div><button className="icon" aria-label="Previous users page" disabled={loading||page===1} onClick={()=>setPage(p=>p-1)}><ChevronLeft size={17}/></button><span>Page {page} of {pages}</span><button className="icon" aria-label="Next users page" disabled={loading||page>=pages} onClick={()=>setPage(p=>p+1)}><ChevronRight size={17}/></button></div></footer>
  </section>;
}
