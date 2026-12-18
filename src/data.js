export const STATUSES=['Not applied','Shortlisted','Applied','In progress','Interview','Offer','Rejected','Withdrawn'];
export const FIELDS={name:'Company',website:'Website',careers:'Careers / apply links',email:'Public application email',city:'City (source office)',state:'State / province',country:'Country (source office)',location:'Full source location',hiringCountries:'Hiring countries (not HQ)',industry:'Industry / sector',size:'Size band (source / derived)',employees:'Employees (source reported)',stage:'Stage',companyStatus:'Company status (source)',hiring:'Hiring flag (source)',remote:'Remote policy',region:'Remote hiring region',technologies:'Technology stack',profile:'Company / contact profile',source:'Source URLs',sourceUpdated:'Source record updated',description:'Details / application instructions',status:'My application status',appliedDate:'My applied date',followup:'My follow-up',retrieved:'Retrieved date',linkedin:'LinkedIn URL',role:'Target role',priority:'Priority',notes:'My notes',followupDate:'Follow-up date'};
const norm=s=>String(s??'').toLowerCase().replace(/[^a-z0-9]/g,'');
const aliases={name:['company name','name','organization'],careers:['careers','career url','jobs url','apply link'],email:['email','contact email'],city:['city'],state:['state','province'],country:['country'],industry:['industry','sector'],size:['size'],status:['status','application status'],notes:['notes'],linkedin:['linkedin','linkedin profile'],appliedDate:['applied date'],followupDate:['follow up date'],description:['description'],companyStatus:['company status']};
const lookup=new Map(Object.entries(FIELDS).flatMap(([k,v])=>[k,v,...(aliases[k]||[])].map(v=>[norm(v),k])));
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
  headers.forEach((h,i)=>{const v=String(row[i]??'').trim();if(!h)return;const k=lookup.get(norm(h));if(k)c[k]=v;else c.extra[h]=v;});
  if(!c.name){if(row.some(v=>String(v??'').trim()))skipped++;return [];}
  c.status=normalizeStatus(c.status);return [c];
 });
 return {companies,skipped,headers};
}
export function mergeCompanies(existing,incoming){
 const map=new Map(existing.map(c=>[identity(c),c]));let added=0,merged=0;
 const changed=new Map();
 for(const c of incoming){const key=identity(c),old=map.get(key);let next=c;
  if(old){next={...c,...old,extra:{...c.extra,...old.extra},updatedAt:new Date().toISOString()};for(const [k,v]of Object.entries(c))if(!next[k]&&v)next[k]=v;const contactKey=p=>norm(p.email||p.name)+'|'+norm(p.role);const people=new Map((c.contacts||[]).map(p=>[contactKey(p),p]));for(const p of old.contacts||[])people.set(contactKey(p),p);next.contacts=[...people.values()];merged++;}
  else added++;
  map.set(key,next);changed.set(next.id,next);
 }
 return {changed:[...changed.values()],added,merged};
}
export function filterCompanies(companies,{search='',status='',country='',priority='',due=false,hasContacts=false}={}){
 const q=search.trim().toLowerCase();const d=new Date();const today=`${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`;
 return companies.filter(c=>(!status||c.status===status)&&(!country||c.country===country)&&(!priority||c.priority===priority)&&(!hasContacts||c.contacts?.length)&&(!due||(c.followupDate&&c.followupDate<=today&&!['Rejected','Withdrawn','Offer'].includes(c.status)))&&(!q||[c.name,c.country,c.city,c.industry,c.technologies,c.role,c.notes,c.website,...(c.contacts||[]).flatMap(p=>[p.name,p.email,p.role])].join(' ').toLowerCase().includes(q)));
}
export function validateBackup(data){if(data?.format!=='career-desk'||data.version!==1||!Array.isArray(data.companies))throw Error('This is not a supported Career Desk backup.');
 const ids=new Set();for(const c of data.companies){if(!c||typeof c.id!=='string'||!c.id||ids.has(c.id)||typeof c.name!=='string'||!c.name.trim()||!Array.isArray(c.contacts)||!STATUSES.includes(c.status))throw Error('Backup contains invalid or duplicate company records.');ids.add(c.id);for(const [k,v]of Object.entries(c)){if(['contacts','extra'].includes(k))continue;if(typeof v!=='string')throw Error('Backup contains invalid field values.');}if(c.extra&&(typeof c.extra!=='object'||Array.isArray(c.extra)||Object.values(c.extra).some(v=>typeof v!=='string')))throw Error('Invalid extra fields.');for(const p of c.contacts){if(!p||typeof p.id!=='string'||Object.values(p).some(v=>typeof v!=='string'))throw Error('Invalid contact record.');}}
 return data.companies;
}
