import React, { useEffect, useRef, useState } from 'react';
import { UserRound, KeyRound, LogOut, ChevronDown } from 'lucide-react';
import { supabase } from './supabase';

export default function AccountMenu({ user, profile, disabled, onSignOut, onProfile }) {
  const [open,setOpen]=useState(false),[sending,setSending]=useState(false),[message,setMessage]=useState(''),[error,setError]=useState('');
  const container=useRef(),trigger=useRef();
  const name=profile?.display_name||user.user_metadata?.full_name?.trim()||'CareerDesk member';
  useEffect(()=>{
    if(!open)return;
    container.current.querySelector('[role="menuitem"]')?.focus();
    const outside=e=>{if(!container.current?.contains(e.target))setOpen(false);};
    const key=e=>{
      if(e.key==='Escape'){setOpen(false);trigger.current?.focus();}
      if(['ArrowDown','ArrowUp','Home','End'].includes(e.key)&&container.current?.contains(e.target)){
        e.preventDefault();const items=[...container.current.querySelectorAll('[role="menuitem"]:not(:disabled)')];
        const current=items.indexOf(document.activeElement),index=e.key==='Home'?0:e.key==='End'?items.length-1:(current+(e.key==='ArrowDown'?1:-1)+items.length)%items.length;
        items[index]?.focus();
      }
    };
    document.addEventListener('pointerdown',outside);document.addEventListener('keydown',key);
    return()=>{document.removeEventListener('pointerdown',outside);document.removeEventListener('keydown',key);};
  },[open]);
  async function resetPassword(){
    setSending(true);setMessage('');setError('');
    try{const{error}=await supabase.auth.resetPasswordForEmail(profile?.email||user.email,{redirectTo:`${location.origin}/reset-password`});if(error)throw error;setMessage('Password reset email sent. Check your inbox for the link.');}
    catch(e){setError(e.message);}finally{setSending(false);}
  }
  return <div className="account-menu" ref={container}>
    <button ref={trigger} className="account-trigger" aria-label="User account" title="Open your account" aria-haspopup="menu" aria-expanded={open} aria-controls="user-account-menu" disabled={disabled} onClick={()=>setOpen(v=>!v)}><span className="account-icon">{profile?.avatarUrl?<img src={profile.avatarUrl} alt="Your profile picture"/>:<UserRound size={20}/>}</span><ChevronDown size={14}/></button>
    {open&&<div className="account-dropdown" role="menu" id="user-account-menu" aria-label="User account menu">
      <div className="account-summary" role="none"><strong>{name}</strong><span>{profile?.email||user.email}</span>{profile?.phone&&<span>{profile.phone}</span>}<small>Signed in to CareerDesk</small></div>
      <button role="menuitem" onClick={()=>{setOpen(false);onProfile();}}><UserRound size={17}/>My profile</button>
      <button role="menuitem" disabled={sending} onClick={resetPassword}><KeyRound size={17}/>{sending?'Sending reset email…':'Reset password'}</button>
      <button role="menuitem" disabled={sending||disabled} onClick={onSignOut}><LogOut size={17}/>Logout</button>
      {message&&<p className="account-message" role="status">{message}</p>}{error&&<p className="account-message error-box" role="alert">{error}</p>}
    </div>}
  </div>;
}
