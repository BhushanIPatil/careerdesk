import {supabase} from './supabase';
import {createRepository} from './repository';
let repository,signedInUser;
export function configureUser(userId){if(signedInUser!==userId){signedInUser=userId;repository=userId?createRepository(supabase,userId):null;}}
export const loadCompanies=(...args)=>repository.loadCompanies(...args);
export const loadLookups=(...args)=>repository.loadLookups(...args);
export const loadDirectoryPage=(...args)=>repository.loadDirectoryPage(...args);
export const peekDirectoryPage=(...args)=>repository.peekDirectoryPage(...args);
export const loadDirectorySummary=(...args)=>repository.loadDirectorySummary(...args);
export const loadAllDirectory=(...args)=>repository.loadAllDirectory(...args);
export const loadPersonalCompanies=(...args)=>repository.loadPersonalCompanies(...args);
export const invalidateCache=()=>repository?.invalidateCache();
export const saveCompanies=(...args)=>repository.saveCompanies(...args);
export const deleteCompany=(...args)=>repository.deleteCompany(...args);
export const deleteApplication=(...args)=>repository.deleteApplication(...args);

export function subscribeToCompanies(userId,onChange,onStatus){
  let timer,connected=false;
  const refresh=()=>{invalidateCache();clearTimeout(timer);timer=setTimeout(onChange,900);};
  let channel=supabase.channel(`records:${userId}`).on('postgres_changes',{event:'*',schema:'public',table:'companies'},refresh);
  for(const table of ['applications','contacts','references','profiles']){
    // Private deletes are reconciled on reconnect or manual refresh; do not expose
    // unfiltered private DELETE streams.
    for(const event of ['INSERT','UPDATE'])channel=channel.on('postgres_changes',{event,schema:'public',table,filter:`${table==='profiles'?'id':'user_id'}=eq.${userId}`},refresh);
  }
  channel.subscribe(status=>{onStatus(status==='SUBSCRIBED'?'Live updates connected':'Reconnecting live updates');if(status==='SUBSCRIBED'){if(connected)refresh();connected=true;}});
  return()=>{clearTimeout(timer);supabase.removeChannel(channel);};
}
