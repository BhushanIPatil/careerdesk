import {expect} from '@playwright/test';
import {createHash,randomUUID} from 'node:crypto';
export const USER_ID='11111111-1111-4111-8111-111111111111';
const publicKeys=['category','category_id','name','website','careers','email','city','state','country','location','hiringCountries','industry','size','employees','stage','companyStatus','hiring','remote','region','technologies','profile','source','sourceUpdated','description','retrieved','linkedin'];
const personalKeys=['role','status','priority','appliedDate','followupDate','followup','notes','extra'];
const values=(map,user,company)=>[...map.values()].filter(r=>r.user_id===user&&(!company||r.company_id===company));
export async function mockCloud(context,state={rows:new Map(),revision:0,sockets:new Set()},identity={id:USER_ID,email:'owner@example.com',name:'Owner User'}){
 state.sockets||=new Set();state.rows||=new Map();state.companies||=new Map();state.applications||=new Map();state.contacts||=new Map();state.references||=new Map();state.updates||=new Map();state.profiles||=new Map();state.uploads||=new Map();state.files||=new Map();state.seeded||=new Set();state.clock||=0;
 const timestamp=()=>new Date(Date.now()+state.clock++).toISOString();
 if(!state.profiles.has(identity.id))state.profiles.set(identity.id,{id:identity.id,display_name:identity.name,email:identity.email,phone:'',avatar_path:''});
 const user={id:identity.id,email:identity.email,aud:'authenticated',role:'authenticated',app_metadata:{},user_metadata:{full_name:identity.name}};
 const token=[{alg:'HS256',typ:'JWT'},{sub:identity.id,exp:Math.floor(Date.now()/1000)+3600,role:'authenticated'}].map(x=>Buffer.from(JSON.stringify(x)).toString('base64url')).join('.')+'.test';
 const personKey=(uid,cid,id)=>uid+':'+cid+':'+id;
 const contactsToken=cid=>createHash('md5').update([...values(state.contacts,identity.id,cid).map(p=>'contact:'+p.id+':'+p.version),...values(state.references,identity.id,cid).map(p=>'reference:'+p.id+':'+p.version)].sort().join(',')).digest('hex');
 const applicationsToken=cid=>createHash('md5').update(values(state.applications,identity.id,cid).map(a=>a.id+':'+a.version).sort().join(',')).digest('hex');
 const addUpdate=(cid,kind,message)=>{const id=randomUUID();state.updates.set(identity.id+':'+id,{id,company_id:cid,user_id:identity.id,kind,message,createdAt:timestamp(),persisted:'true'});};
 function seed(){for(const[id,row]of state.rows){if(state.seeded.has(id))continue;state.seeded.add(id);state.companies.set(id,{...Object.fromEntries(publicKeys.filter(k=>row[k]!==undefined).map(k=>[k,row[k]])),id,ownerId:USER_ID,companyVersion:'1',deletedAt:'',createdAt:timestamp(),updatedAt:timestamp()});
  if(row.notes||row.role||(row.status&&row.status!=='Not applied')||Object.keys(row.extra||{}).length){const aid=randomUUID();state.applications.set(USER_ID+':'+aid,{id:aid,user_id:USER_ID,company_id:id,status:row.status||'Not applied',priority:'Normal',role:'',appliedDate:'',followupDate:'',followup:'',notes:'',extra:{},...Object.fromEntries(personalKeys.filter(k=>row[k]!==undefined).map(k=>[k,row[k]])),version:'1',createdAt:timestamp(),updatedAt:timestamp()});}
  for(const p of row.contacts||[]){const map=p.kind==='reference'?state.references:state.contacts;map.set(personKey(USER_ID,id,p.id),{...p,user_id:USER_ID,company_id:id,kind:p.kind||'contact',version:'1'});}
 }}
 const broadcast=(table='companies',uid=identity.id)=>{for(const socket of state.sockets){if(!socket.topic)continue;const matches=(socket.bindings||[]).filter(c=>c.table===table&&(!c.filter||c.filter.endsWith('eq.'+uid)));if(!matches.length)continue;socket.ws.send(JSON.stringify([socket.join,null,socket.topic,'postgres_changes',{ids:matches.map(c=>c.id),data:{schema:'public',table,type:table==='companies'?'UPDATE':'INSERT',commit_timestamp:timestamp(),columns:[],errors:[],record:{id:'event',user_id:uid},old_record:{}}}]));}};
 let cached=[],cacheRevision=-1;
 const directory=()=>{seed();if(cacheRevision===state.revision)return cached;cached=[];
  for(const c of state.companies.values()){
   const apps=values(state.applications,identity.id,c.id).sort((a,b)=>b.updatedAt.localeCompare(a.updatedAt)),people=[...values(state.contacts,identity.id,c.id),...values(state.references,identity.id,c.id)],updates=values(state.updates,identity.id,c.id);
   if(c.deletedAt&&c.ownerId!==identity.id&&!apps.length&&!people.length&&!updates.length)continue;
   const clean=o=>Object.fromEntries(Object.entries(o).filter(([k])=>!['user_id','company_id'].includes(k)));
   cached.push({id:c.id,record:{status:'Not applied',priority:'Normal',role:'',notes:'',appliedDate:'',followupDate:'',followup:'',extra:{},...(apps[0]?clean(apps[0]):{}),...c,contributorName:state.profiles.get(c.ownerId)?.display_name||'Former member',sourceId:c.id,applicationId:apps[0]?.id||'',applicationVersion:apps[0]?.version||'',trackingId:apps.length||people.length||updates.length?c.id:'',applications:apps.map(clean),applicationsVersion:applicationsToken(c.id),contacts:people.map(clean),contactsVersion:contactsToken(c.id)}});
  }cached.sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);cacheRevision=state.revision;return cached;};
 function save(row,restore=false){
  seed();let c=state.companies.get(row.id);const details=Object.fromEntries(publicKeys.filter(k=>row[k]!==undefined).map(k=>[k,row[k]]));
  if(!row.name?.trim())throw Error('Invalid company record');
  if(!c){c={...details,id:row.id,ownerId:identity.id,companyVersion:'1',deletedAt:'',createdAt:timestamp(),updatedAt:timestamp()};state.companies.set(row.id,c);}
  else if(c.ownerId===identity.id){if(!restore&&row.companyVersion&&row.companyVersion!==c.companyVersion)throw Error('DATA_CONFLICT');if(JSON.stringify(details)!==JSON.stringify(Object.fromEntries(publicKeys.filter(k=>c[k]!==undefined).map(k=>[k,c[k]])))){Object.assign(c,details,{companyVersion:String(Number(c.companyVersion)+1),updatedAt:timestamp()});}if(restore||row.restoreCompany==='true')c.deletedAt='';}
  if(!restore&&row.applicationsVersion&&row.applicationsVersion!==applicationsToken(row.id))throw Error('DATA_CONFLICT');
  for(const a of row.applications||[]){const existing=values(state.applications,identity.id,row.id).sort((a,b)=>b.updatedAt.localeCompare(a.updatedAt));const id=a.id||existing[0]?.id||randomUUID(),key=identity.id+':'+id,old=state.applications.get(key);if(!restore&&a.version&&a.version!==old?.version)throw Error('DATA_CONFLICT');
   const app={role:'',status:'Not applied',priority:'Normal',appliedDate:'',followupDate:'',followup:'',notes:'',extra:{},...a,id,user_id:identity.id,company_id:row.id,version:String(Number(old?.version||0)+1),createdAt:old?.createdAt||timestamp(),updatedAt:timestamp()};state.applications.set(key,app);if(!old||old.status!==app.status)addUpdate(row.id,'application',(app.role||'Application')+': '+app.status);
  }
  if(!restore&&row.contactsVersion&&row.contactsVersion!==contactsToken(row.id))throw Error('DATA_CONFLICT');
  const contactKeys=new Set(),referenceKeys=new Set();
  for(const p of row.contacts||[]){const ref=p.kind==='reference',map=ref?state.references:state.contacts,key=personKey(identity.id,row.id,p.id);(ref?referenceKeys:contactKeys).add(key);const old=map.get(key);map.set(key,{...p,kind:ref?'reference':'contact',user_id:identity.id,company_id:row.id,version:String(Number(old?.version||0)+1)});}
  if(!restore&&row.contactsVersion){for(const[map,keys]of[[state.contacts,contactKeys],[state.references,referenceKeys]])for(const[key,p]of map)if(p.user_id===identity.id&&p.company_id===row.id&&!keys.has(key))map.delete(key);}
  for(const u of row.updates||[]){const key=identity.id+':'+u.id;if(!state.updates.has(key))state.updates.set(key,{...u,user_id:identity.id,company_id:row.id,persisted:'true'});}
  state.revision++;return c;
 }
 await context.routeWebSocket('wss://career-desk-test.supabase.co/**',ws=>{const socket={ws};state.sockets.add(socket);ws.onClose(()=>state.sockets.delete(socket));ws.onMessage(message=>{if(typeof message!=='string')return;const[join,ref,topic,event,payload]=JSON.parse(message);if(event==='phx_join'){socket.topic=topic;socket.join=join;socket.bindings=(payload.config.postgres_changes||[]).map((b,i)=>({...b,id:i+1}));}ws.send(JSON.stringify([join,ref,topic,'phx_reply',{status:'ok',response:event==='phx_join'?{postgres_changes:socket.bindings}:{}}]));});});
 await context.route('https://career-desk-test.supabase.co/**',async route=>{
  const req=route.request(),url=new URL(req.url());let body={};try{body=req.postDataJSON()||{};}catch{}
  const reply=(data,status=200)=>route.fulfill({status,contentType:'application/json',body:JSON.stringify(data)});
  const is=endpoint=>url.pathname.endsWith('/'+endpoint);
  try{
   if(is('token')){if(body.password==='wrong-password')return reply({msg:'Invalid login credentials'},400);return reply({access_token:token,token_type:'bearer',refresh_token:'test-refresh',expires_in:3600,user});}
   if(is('signup'))return reply({user,session:null});if(is('recover')||is('logout'))return reply({});if(is('user'))return reply(user);
   if(url.pathname.includes('/storage/v1/')){
    const marker='/profile-pictures/',pos=url.pathname.indexOf(marker),path=decodeURIComponent(url.pathname.slice(pos+marker.length));
    if(req.method()==='DELETE'){for(const p of body.prefixes||[])if(p.startsWith(identity.id+'/'))state.files.delete(p);return reply([]);}
    if(url.pathname.includes('/object/sign/')&&req.method()==='GET')return route.fulfill({contentType:'image/png',body:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1sAAAAASUVORK5CYII=','base64')});
    if(!path.startsWith(identity.id+'/'))return reply({message:'Forbidden'},403);
    if(url.pathname.includes('/object/sign/'))return reply({signedURL:'/object/sign/profile-pictures/'+path+'?token=test'});
    state.files.set(path,req.postDataBuffer());return reply({Key:'profile-pictures/'+path,Id:randomUUID()});
   }
   if(is('profiles')){const id=(url.searchParams.get('id')||'').replace('eq.','');return id===identity.id?reply(state.profiles.get(id)):reply({message:'Forbidden'},403);}
   if(is('app_lookups'))return reply({categories:[{id:'1',name:'Information Technology'},{id:'2',name:'Pharmacy'},{id:'3',name:'Mechanical'}],application_statuses:['Not applied','Shortlisted','Applied','In progress','Interview','Offer','Rejected','Withdrawn'].map((name,i)=>({id:String(i+1),name}))});
   if(is('save_company_batch')){state.confirmedRows||=0;if(state.appendDelay)await new Promise(r=>setTimeout(r,state.appendDelay));if(body.p_rows.length>(state.maxBatchRows??200))return reply({code:'57014',message:'statement timeout'},500);if(state.failAfterRows&&state.confirmedRows>=state.failAfterRows)throw Error('A test company record is invalid');for(const row of body.p_rows)save(row,body.p_mode==='restore');state.confirmedRows+=body.p_rows.length;await reply(body.p_rows.length);broadcast();return;}
   if(is('directory_companies'))return reply(directory().filter(c=>c.id>(body.p_after||'')).slice(0,body.p_limit||500));
   if(is('directory_members')){seed();return reply([...state.profiles.values()].filter(p=>p.id===identity.id&&(!body.p_after||p.id>body.p_after)).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,500).map(p=>({id:p.id,display_name:p.display_name,company_count:[...state.companies.values()].filter(c=>c.ownerId===p.id&&!c.deletedAt).length})));}
   if(body.p_user_id!==identity.id)return reply({message:'Authentication required'},403);
   if(is('update_profile')){if(body.p_avatar_path&&(!body.p_avatar_path.startsWith(identity.id+'/')||!state.files.has(body.p_avatar_path)))throw Error('Profile picture must be in your own folder');Object.assign(state.profiles.get(identity.id),{display_name:body.p_name,phone:body.p_phone,avatar_path:body.p_avatar_path});state.revision++;await reply(null);broadcast('profiles');return;}
   if(is('save_company_record')){save(body.p_record);await reply(null);broadcast('companies');broadcast('company_updates');return;}
   if(is('delete_company_record')){const c=state.companies.get(body.p_id);if(c.ownerId!==identity.id)throw Error('Only the creator can remove this company');if(Number(c.companyVersion)!==body.p_version)throw Error('DATA_CONFLICT');c.deletedAt=timestamp();c.companyVersion=String(Number(c.companyVersion)+1);state.revision++;await reply(null);broadcast();return;}
   if(is('delete_application')){const key=identity.id+':'+body.p_id,a=state.applications.get(key);if(!a)throw Error('Application not found');if(Number(a.version)!==body.p_version)throw Error('DATA_CONFLICT');state.applications.delete(key);addUpdate(a.company_id,'application','Removed application');state.revision++;await reply(null);broadcast('company_updates');return;}
   if(is('begin_import')){if(!state.uploads.has(body.p_upload_id))state.uploads.set(body.p_upload_id,{owner:identity.id,total:body.p_total_rows,mode:body.p_mode,processed:0,batches:new Set()});return reply(body.p_upload_id);}
   if(is('append_import_batch')){const job=state.uploads.get(body.p_upload_id);if(state.appendDelay)await new Promise(r=>setTimeout(r,state.appendDelay));if(body.p_rows.length>(state.maxBatchRows??200))return reply({code:'57014',message:'statement timeout'},500);if(state.failAfterRows&&job.processed>=state.failAfterRows)throw Error('A test company record is invalid');if(!job.batches.has(body.p_batch_id)){for(const row of body.p_rows)save(row,job.mode==='restore');job.batches.add(body.p_batch_id);job.processed+=body.p_rows.length;}await reply(job.processed);broadcast();return;}
   if(is('complete_import')){const job=state.uploads.get(body.p_upload_id);if(job.processed!==job.total)throw Error('Import incomplete');job.completed=true;return reply(job.processed);}
   if(is('cancel_import')){state.uploads.get(body.p_upload_id).cancelled=true;return reply(null);}
   return reply({message:'Unhandled endpoint '+url.pathname},400);
  }catch(error){return reply({code:error.message==='DATA_CONFLICT'?'P0001':'23514',message:error.message},400);}
 });
 return state;
}
export async function signIn(page,email='owner@example.com'){
 await page.goto('/');await page.getByLabel('Email address').fill(email);await page.getByLabel('Password',{exact:true}).fill('test-password');await page.getByRole('button',{name:'Sign in',exact:true}).click();await expect(page.getByRole('button',{name:'Add company',exact:true})).toBeEnabled();
}
