import {validateApplicationMethods} from './application-methods.js';
export let STATUSES=['Not applied','Shortlisted','Applied','In progress','Interview','Offer','Rejected','Withdrawn'];
export function configureApplicationStatuses(rows){if(rows?.length)STATUSES=rows.map(row=>row.name);}
export const FIELDS={category:'Category',name:'Company',website:'Website',careers:'Careers / apply links',email:'Company email',careerEmails:'Career email addresses',address:'Company address',city:'City (source office)',state:'State / province',country:'Country (source office)',location:'Full source location',hiringCountries:'Hiring countries (not HQ)',industry:'Industry / sector',size:'Size band (source / derived)',employees:'Employees (source reported)',stage:'Stage',companyStatus:'Company status (source)',hiring:'Hiring flag (source)',remote:'Remote policy',region:'Remote hiring region',technologies:'Technology stack',profile:'Company / contact profile',source:'Source URLs',sourceUpdated:'Source record updated',description:'Details / application instructions',status:'My application status',appliedDate:'My applied date',followup:'My follow-up',retrieved:'Retrieved date',linkedin:'LinkedIn URL',role:'Target role',priority:'Priority',notes:'My notes',followupDate:'Follow-up date'};
const norm=s=>String(s??'').toLowerCase().replace(/[^a-z0-9]/g,'');
const aliases={category:['company category','company type'],name:['company name','name','organization'],careers:['careers','career url','jobs url','apply link'],email:['email','contact email','company mail','company mail id','public application email'],careerEmails:['career email','career emails','career mail','career mail id','hr emails','recruitment emails'],address:['address','office address','company address'],city:['city'],state:['state','province'],country:['country'],industry:['industry','sector'],size:['size'],status:['status','application status'],notes:['notes'],linkedin:['linkedin','linkedin profile'],appliedDate:['applied date'],followupDate:['follow up date'],description:['description'],companyStatus:['company status']};
const lookup=new Map(Object.entries(FIELDS).flatMap(([k,v])=>[k,v,...(aliases[k]||[])].map(v=>[norm(v),k])));lookup.set('companyid','id');lookup.set('applicationid','applicationId');lookup.set('categoryid','category_id');lookup.set('applicationstatusid','application_status_id');
export const guessImportField=header=>lookup.get(norm(header))||'';
export function safeUrl(value){try{const s=String(value||'').trim();if(!s)return '';const u=new URL(/^[a-z][a-z0-9+.-]*:/i.test(s)?s:'https://'+s);return ['https:','http:'].includes(u.protocol)?u.href:'';}catch{return '';}}
export const links=value=>String(value||'').split(/\s*\|\s*|\n/).map(safeUrl).filter(Boolean);
export function identity(c){try{const host=new URL(safeUrl(c.website)).hostname.replace(/^www\./,'').toLowerCase();if(host)return 'host:'+host;}catch{}return 'name:'+norm(c.name);}
export function normalizeStatus(s){return STATUSES.find(v=>norm(v)===norm(s))||({notstarted:'Not applied',inprogress:'In progress',submitted:'Applied',interviewing:'Interview',offered:'Offer'}[norm(s)])||'Not applied';}
export function matrixToCompanies(matrix,idFactory=()=>crypto.randomUUID()){
 const headerIndex=matrix.findIndex(row=>row.some(v=>lookup.get(norm(v))==='name'));
 if(headerIndex<0)throw Error('No Company or Company Name header found. Choose the company worksheet.');
 const headers=matrix[headerIndex].map(v=>String(v??'').trim());let skipped=0;
 const companies=matrix.slice(headerIndex+1).flatMap(row=>{
  const c={id:idFactory(),contacts:[],extra:{},status:'Not applied',priority:'Normal',createdAt:new Date().toISOString(),updatedAt:new Date().toISOString()};
  headers.forEach((h,i)=>{const v=String(row[i]??'').trim();if(!h)return;const k=lookup.get(norm(h));if(k){if(!['id','applicationId'].includes(k)||v)c[k]=v;}else c.extra[h]=v;});
  if(!c.name){if(row.some(v=>String(v??'').trim()))skipped++;return [];}
  c.status=normalizeStatus(c.status);return [c];
 });
 return {companies,skipped,headers};
}
export function mergeCompanies(existing,incoming){
 const map=new Map(existing.map(c=>[identity(c),c]));let added=0,merged=0;
 const changed=new Map();
 for(const c of incoming){const key=identity(c),old=map.get(key);let next=c;
  if(old){next={...c,...old,extra:{...c.extra,...old.extra},updatedAt:new Date().toISOString()};for(const [k,v]of Object.entries(c))if(!next[k]&&v)next[k]=v;const contactKey=p=>(p.kind||'contact')+'|'+norm(p.email||p.name)+'|'+norm(p.role);const people=new Map((c.contacts||[]).map(p=>[contactKey(p),p]));for(const p of old.contacts||[])people.set(contactKey(p),p);next.contacts=[...people.values()];if(c.importApplications?.length)next.importApplications=c.importApplications.map(a=>{const prior=(old.applications||[]).find(p=>p.id===a.id)||((a.role&&(old.applications||[]).filter(p=>norm(p.role)===norm(a.role)&&p.appliedDate===a.appliedDate).length===1)?old.applications.find(p=>norm(p.role)===norm(a.role)&&p.appliedDate===a.appliedDate):null);if(!prior)return a;const result={...a,...prior,extra:{...a.extra,...prior.extra}};for(const[k,v]of Object.entries(a))if(!result[k]&&v)result[k]=v;return result;});merged++;}
  else added++;
  map.set(key,next);changed.set(next.id,next);
 }
 return {changed:[...changed.values()],added,merged};
}
export function filterCompanies(companies,{search='',status='',country='',priority='',due=false,hasContacts=false,category_id=''}={}){
 const q=search.trim().toLowerCase();const d=new Date();const today=`${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`;
 return companies.filter(c=>(!status||c.status===status)&&(!country||c.country===country)&&(!category_id||String(c.category_id)===String(category_id))&&(!priority||c.priority===priority)&&(!hasContacts||c.contacts?.length)&&(!due||(c.followupDate&&c.followupDate<=today&&!['Rejected','Withdrawn','Offer'].includes(c.status)))&&(!q||[c.name,c.country,c.city,c.industry,c.technologies,c.role,c.notes,c.website,...(c.contacts||[]).flatMap(p=>[p.name,p.email,p.role])].join(' ').toLowerCase().includes(q)));
}
export function validateBackup(data){
 if(data?.format!=='career-desk'||![1,2].includes(data.version)||!Array.isArray(data.companies))throw Error('This is not a supported CareerDesk backup.');
 const ids=new Set();
 for(const c of data.companies){
  if(!c||typeof c.id!=='string'||!c.id||c.id.length>300||ids.has(c.id)||typeof c.name!=='string'||!c.name.trim()||!Array.isArray(c.contacts)||!STATUSES.includes(c.status))throw Error('Backup contains invalid or duplicate company records.');ids.add(c.id);
  if(c.methods!==undefined)validateApplicationMethods(c.methods);
  for(const[k,v]of Object.entries(c)){if(['methods','contacts','extra','applications','updates'].includes(k))continue;if(typeof v!=='string')throw Error('Backup contains invalid field values.');}
  if(c.extra&&(typeof c.extra!=='object'||Array.isArray(c.extra)||Object.values(c.extra).some(v=>typeof v!=='string')))throw Error('Invalid extra fields.');
  for(const p of c.contacts){if(!p||typeof p.id!=='string'||!p.id||Object.values(p).some(v=>typeof v!=='string'))throw Error('Invalid contact or reference record.');}
  if(c.applications!==undefined){if(data.version!==2||!Array.isArray(c.applications))throw Error('Invalid applications.');const appIds=new Set();for(const a of c.applications){if(!a||typeof a.id!=='string'||!a.id||appIds.has(a.id)||!STATUSES.includes(a.status))throw Error('Invalid or duplicate application.');appIds.add(a.id);for(const[k,v]of Object.entries(a)){if(k==='methods'){validateApplicationMethods(v);}else if(k==='extra'){if(!v||typeof v!=='object'||Array.isArray(v)||Object.values(v).some(x=>typeof x!=='string'))throw Error('Invalid application extra fields.');}else if(typeof v!=='string')throw Error('Invalid application values.');}}}
  if(c.updates!==undefined){if(data.version!==2||!Array.isArray(c.updates)||c.updates.some(u=>!u||typeof u.id!=='string'||typeof u.message!=='string'||!u.message.trim()||Object.values(u).some(v=>typeof v!=='string')))throw Error('Invalid private updates.');}
 }
 return data.companies;
}
