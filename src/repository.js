import {uploadBatches, uploadRecords} from './uploads.js';
import {prepareCompanyRecord} from './company-access.js';

export function createRepository(client,userId){
  let tail=Promise.resolve(),loading=null;
  const cache=new Map(),pending=new Map();let generation=0;
  const keyFor=(name,args)=>JSON.stringify([name,args]);
  const peek=(name,args)=>cache.get(keyFor(name,args))?.data;
  function invalidateCache(){generation++;cache.clear();pending.clear();}
  function cached(name,args,fetcher){
    const key=keyFor(name,args),entry=cache.get(key);
    if(entry&&Date.now()-entry.time<60000)return Promise.resolve(entry.data);
    if(pending.has(key))return pending.get(key);
    const version=generation;
    const request=Promise.resolve().then(fetcher).then(data=>{
      if(version===generation){cache.delete(key);cache.set(key,{data,time:Date.now()});if(cache.size>40)cache.delete(cache.keys().next().value);}
      return data;
    }).finally(()=>{if(pending.get(key)===request)pending.delete(key);});
    pending.set(key,request);return request;
  }
  const pageArgs=(query,page,pageSize)=>({p_query:query,p_page:page,p_page_size:pageSize});
  const fetchPage=async args=>{const{data,error}=await client.rpc('directory_page',args);check(error);return data;};
  const serial=fn=>{const next=tail.then(fn);tail=next.catch(()=>{});return next;};
  function check(error){
    if(!error)return;
    if(error.message?.includes('DATA_CONFLICT'))throw Error('This record changed on another device. Refresh the directory, reopen it, and review your unsaved changes before saving again.');
    if(['PGRST202','42P01','42703'].includes(error.code))throw Error('Database setup is missing. Apply all pending SQL migrations, including 202612180007_directory_pagination.sql.');
    if(error.code==='57014')throw Error('The database timed out. Completed import batches remain saved. Refresh and retry the remaining records.');
    throw Error(error.message||'Could not reach Supabase. Check your connection and try again.');
  }
  return {
    invalidateCache,
    peekDirectoryPage(query={},page=1,pageSize=50){return peek('page',pageArgs(query,page,pageSize));},
    loadDirectoryPage(query={},page=1,pageSize=50){const args=pageArgs(query,page,pageSize);return cached('page',args,()=>fetchPage(args));},
    loadDirectorySummary(day){return cached('summary',{p_today:day},async()=>{const{data,error}=await client.rpc('directory_summary',{p_today:day});check(error);return data;});},
    async loadAllDirectory(query={}){
      const rows=[];let page=1,total=Infinity;
      while(rows.length<total){const result=await fetchPage(pageArgs(query,page++,500));total=result.total;rows.push(...result.rows);if(!result.rows.length)break;}
      return rows;
    },
    loadPersonalCompanies(scope='personal'){return cached('personal',{scope},async()=>{
      const rows=[];let page=1,total=Infinity;
      while(rows.length<total){const result=await fetchPage(pageArgs({scope},page++,500));total=result.total;rows.push(...result.rows);if(!result.rows.length)break;}
      return rows;
    });},
    loadLookups(){return cached('lookups',{},async()=>{const{data,error}=await client.rpc('app_lookups');check(error);return data;});},
    loadCompanies(){
      if(loading)return loading;
      loading=serial(async()=>{
        const records=new Map();let after='';
        while(true){const{data,error}=await client.rpc('directory_companies',{p_after:after,p_limit:500});check(error);
          for(const row of data)records.set(row.id,row.record);
          if(data.length<500)break;after=data.at(-1).id;
        }
        return [...records.values()];
      }).finally(()=>{loading=null;});
      return loading;
    },
    saveCompanies(rows,restore=false,options={}){
      return serial(async()=>{
        invalidateCache();
        const prepared=rows.map(row=>prepareCompanyRecord(row,{restore}));
        const batches=uploadBatches(prepared);
        if(restore||options.staged||batches.length>1||rows.length>1){
          return uploadRecords(client,userId,prepared,check,{...options,mode:restore?'restore':'merge'});
        }
        if(!prepared.length)return;
        const{error}=await client.rpc('save_company_record',{p_record:prepared[0],p_user_id:userId});check(error);
      });
    },
    deleteCompany(id,version){return serial(async()=>{invalidateCache();const{error}=await client.rpc('delete_company_record',{p_id:id,p_version:Number(version),p_user_id:userId});check(error);});},
    deleteApplication(id,version){return serial(async()=>{invalidateCache();const{error}=await client.rpc('delete_application',{p_id:id,p_version:Number(version),p_user_id:userId});check(error);});},
  };
}
