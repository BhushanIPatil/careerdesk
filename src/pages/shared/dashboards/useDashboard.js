import {showToast,notifyError} from '../../../notifications';
import {useEffect,useState} from 'react';
import {workspaceCall} from '../../../project-workspace/api';

export default function useDashboard({rpc,role,pageSize,initialStatus='active'}){
 const [data,setData]=useState(null),[loading,setLoading]=useState(true),[error,setError]=useState('');
 const [page,setPage]=useState(1),[search,setSearch]=useState(''),[query,setQuery]=useState(''),[status,setStatus]=useState(initialStatus),[revision,setRevision]=useState(0);
 useEffect(()=>{const timer=setTimeout(()=>{setQuery(search.trim());setPage(1);},300);return()=>clearTimeout(timer);},[search]);
 useEffect(()=>{const resume=()=>setRevision(value=>value+1);window.addEventListener('careerdesk:resume',resume);return()=>window.removeEventListener('careerdesk:resume',resume);},[]);
 useEffect(()=>{
  let active=true;setLoading(true);setError('');
  const args={p_page:page,p_search:query,...(role?{p_role:role,p_status:status}:{})};
  workspaceCall(rpc,args).then(result=>{
   if(!active)return;
   const last=Math.max(1,Math.ceil(result.total/pageSize));
   if(page>last){setPage(last);return;}
   setData(result);
  }).catch(e=>{if(active){setError(e.message);notifyError(e);setData(null);}}).finally(()=>{if(active)setLoading(false);});
  return()=>{active=false;};
 },[rpc,role,pageSize,page,query,status,revision]);
 return {data,loading,error,page,setPage,search,setSearch,status,changeStatus:value=>{setStatus(value);setPage(1);},refresh:()=>setRevision(value=>value+1)};
}
