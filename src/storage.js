import { supabase } from './supabase';
import { createRepository } from './repository';

let repository;
let workspaceUser;
export function configureWorkspace(userId) {
  if (workspaceUser !== userId) {
    workspaceUser = userId;
    repository = userId ? createRepository(supabase, userId) : null;
  }
}
export const loadCompanies = (...args) => repository.loadCompanies(...args);
export const saveCompanies = (...args) => repository.saveCompanies(...args);
export const deleteCompany = (...args) => repository.deleteCompany(...args);
export const getRevision = () => repository?.getRevision() ?? null;

export function subscribeToCompanies(userId, onChange, onStatus) {
  let timer;
  const refresh = () => { clearTimeout(timer); timer = setTimeout(onChange, 400); };
  const channel = supabase.channel(`workspace:${userId}`)
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'workspaces', filter: `user_id=eq.${userId}` }, refresh)
    .subscribe(status => {
      onStatus(status === 'SUBSCRIBED' ? 'Live updates connected' : 'Reconnecting live updates');
      if (status === 'SUBSCRIBED') refresh();
    });
  const focus = () => { if (document.visibilityState === 'visible') refresh(); };
  window.addEventListener('online', refresh);
  document.addEventListener('visibilitychange', focus);
  const interval = setInterval(focus, 60000);
  return () => {
    clearTimeout(timer); clearInterval(interval);
    window.removeEventListener('online', refresh);
    document.removeEventListener('visibilitychange', focus);
    supabase.removeChannel(channel);
  };
}
