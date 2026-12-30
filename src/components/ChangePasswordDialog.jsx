import React,{useEffect,useRef,useState} from 'react';
import {LoaderCircle,X} from 'lucide-react';
import {supabase} from '../supabase';
import PasswordField from './PasswordField';

export default function ChangePasswordDialog({user,onClose,returnFocusRef}){
 const [currentPassword,setCurrentPassword]=useState(''),[newPassword,setNewPassword]=useState(''),[confirmation,setConfirmation]=useState('');
 const [saving,setSaving]=useState(false),[error,setError]=useState(''),[success,setSuccess]=useState(false);
 const dialog=useRef(),pending=useRef(false);
 useEffect(()=>{
  const element=dialog.current,previous=returnFocusRef?.current||document.activeElement;
  element.querySelector('input')?.focus();
  const keydown=event=>{
   if(event.key==='Escape'&&!pending.current){event.preventDefault();onClose();}
   if(event.key==='Tab'){
    const controls=[...element.querySelectorAll('input:not(:disabled),button:not(:disabled)')];
    const first=controls[0],last=controls.at(-1);
    if(!controls.length){event.preventDefault();return;}
    if(event.shiftKey&&document.activeElement===first){event.preventDefault();last.focus();}
    else if(!event.shiftKey&&document.activeElement===last){event.preventDefault();first.focus();}
   }
  };
  element.addEventListener('keydown',keydown);
  return()=>{element.removeEventListener('keydown',keydown);if(previous?.isConnected)previous.focus();};
 },[]);
 async function submit(event){
  event.preventDefault();if(pending.current)return;setError('');
  if(newPassword!==confirmation){setError('New password and confirmation must match.');return;}
  if(newPassword===currentPassword){setError('Choose a new password different from your current password.');return;}
  pending.current=true;setSaving(true);
  try{
   // Verify the current credentials and refresh this same user's session.
   // A fresh session also satisfies secure password-change recency checks.
   const verification=await supabase.auth.signInWithPassword({email:user.email,password:currentPassword});
   if(verification.error)throw Error(verification.error.code==='invalid_credentials'?'Current password is incorrect.':verification.error.message);
   if(verification.data.user?.id!==user.id)throw Error('Your account changed. Sign in again before changing your password.');
   const {error}=await supabase.auth.updateUser({password:newPassword,current_password:currentPassword});
   if(error)throw error;
   setCurrentPassword('');setNewPassword('');setConfirmation('');setSuccess(true);
  }catch(e){setError(e.message||'Could not change your password. Please try again.');}
  finally{pending.current=false;setSaving(false);}
 }
 return <div className="overlay"><section ref={dialog} className="modal" role="dialog" aria-modal="true" aria-labelledby="change-password-title">
  <header><h2 id="change-password-title">Change password</h2><button type="button" className="icon" aria-label="Close password form" disabled={saving} onClick={onClose}><X size={19}/></button></header>
  {success?<><div className="modal-body"><p className="auth-message" role="status">Your password has been changed successfully.</p></div><footer className="modal-footer"><button type="button" className="button primary" autoFocus onClick={onClose}>Done</button></footer></>:<form onSubmit={submit}>
   <div className="modal-body"><fieldset className="form-grid" disabled={saving} style={{border:0,padding:0,margin:0,minWidth:0}}>
    <PasswordField label="Current password" autoComplete="current-password" required value={currentPassword} onChange={event=>setCurrentPassword(event.target.value)}/>
    <PasswordField label="New password" autoComplete="new-password" required minLength={8} maxLength={128} value={newPassword} onChange={event=>setNewPassword(event.target.value)}/>
    <PasswordField label="Confirm new password" autoComplete="new-password" required minLength={8} maxLength={128} value={confirmation} onChange={event=>setConfirmation(event.target.value)}/>
   </fieldset>{error&&<p className="error-box" role="alert">{error}</p>}</div>
   <footer className="modal-footer"><button type="button" className="button secondary" disabled={saving} onClick={onClose}>Cancel</button><button className="button primary" disabled={saving}>{saving&&<LoaderCircle size={16} className="spin"/>}{saving?'Changing password…':'Change password'}</button></footer>
  </form>}
 </section></div>;
}
