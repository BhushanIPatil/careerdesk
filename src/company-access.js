import {identity} from './data.js';
export const PERSONAL_FIELDS=['status','application_status_id','priority','role','appliedDate','followupDate','followup','notes','extra','methods'];
export const canEditCompany=(company,userId)=>company.ownerId===undefined||company.ownerId===userId;
export const personalBackup=(companies,userId)=>companies.filter(c=>canEditCompany(c,userId));

export function chooseApplication(company,application){
  const empty={role:'',status:'Not applied',application_status_id:'',priority:'Normal',appliedDate:'',followupDate:'',followup:'',notes:'',extra:{},methods:[]};
  return {...company,...empty,...Object.fromEntries(PERSONAL_FIELDS.filter(k=>application?.[k]!==undefined).map(k=>[k,application[k]])),applicationId:application?.id||'',applicationVersion:application?.version||''};
}
export const newApplication=company=>chooseApplication(company,{id:crypto.randomUUID(),version:'',role:'Software Engineer'});

export function companyApplications(company){
  const rows=[...(company.applications||[])];
  if(company.applicationId){
    const index=rows.findIndex(application=>application.id===company.applicationId);
    const selected={...(index>=0?rows[index]:{}),id:company.applicationId,version:company.applicationVersion||'',...Object.fromEntries(PERSONAL_FIELDS.filter(key=>company[key]!==undefined).map(key=>[key,company[key]]))};
    if(index<0)rows.push(selected);else rows[index]=selected;
  }
  return rows;
}

export function switchApplication(company,application){
  const apps=[...(company.applications||[])];
  if(company.applicationId){const current={id:company.applicationId,version:company.applicationVersion||'',...Object.fromEntries(PERSONAL_FIELDS.map(k=>[k,company[k]]))};
    const index=apps.findIndex(a=>a.id===current.id);if(index<0)apps.push(current);else apps[index]=current;
  }
  return chooseApplication({...company,applications:apps},application);
}

export function prepareCompanyRecord(company,{restore=false}={}){
  const {contributorName,ownerId,sourceId,trackingId,createdAt,updatedAt,deletedAt,applications,importApplications,updates,...record}=company;
  const hasApplication=Boolean(company.methods?.length||company.applicationId||company.role||company.notes||company.appliedDate||company.followupDate||company.followup||Object.keys(company.extra||{}).length||(company.status&&company.status!=='Not applied'));
  const selected={id:company.applicationId||'',version:company.applicationVersion||'',...Object.fromEntries(PERSONAL_FIELDS.filter(k=>company[k]!==undefined).map(k=>[k,company[k]]))};
  let appRows=importApplications?.length?importApplications:[...(applications||[])];
  if(!restore&&!importApplications?.length&&hasApplication){const index=appRows.findIndex(a=>a.id===selected.id);if(index<0)appRows.push(selected);else appRows[index]=selected;}
  if(restore&&!appRows.length&&hasApplication)appRows=[selected];
  return {...record,applications:appRows,contacts:(company.contacts||[]).map(p=>({...p,kind:p.kind||'contact'}))};
}

export function matchBackupRecords(existing,records,userId){
  existing=existing.filter(c=>canEditCompany(c,userId));
  const byId=new Map(existing.map(c=>[c.id,c]));
  const grouped=new Map();for(const c of existing){const key=identity(c);const list=grouped.get(key)||[];list.push(c);grouped.set(key,list);}
  return records.map(record=>{
    const candidates=grouped.get(identity(record))||[];
    const match=byId.get(record.id)||byId.get(`${record.ownerId||userId}:${record.sourceId||record.id}`)||candidates.find(c=>canEditCompany(c,userId))||candidates[0];
    if(!match)return record.ownerId&&record.ownerId!==userId?{...record,id:crypto.randomUUID(),ownerId:userId,companyVersion:'',contactsVersion:'',applicationsVersion:''}:record;
    const next={...match,...record,id:match.id,ownerId:match.ownerId,companyVersion:match.companyVersion};
    // Version-1 backups had one application flattened into each company.
    if(!Array.isArray(record.applications))next.applications=[{id:match.applicationId||record.applicationId||'',...Object.fromEntries(PERSONAL_FIELDS.filter(k=>record[k]!==undefined).map(k=>[k,record[k]]))}];
    return next;
  });
}
