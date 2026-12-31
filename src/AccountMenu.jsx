import React, { useEffect, useId, useRef, useState } from 'react';
import {createPortal} from 'react-dom';
import { UserRound, KeyRound, LogOut, ChevronDown } from 'lucide-react';
import ChangePasswordDialog from './components/ChangePasswordDialog';
import './account-menu.css';

export default function AccountMenu({ user, profile, disabled, onSignOut, onProfile, variant='header' }) {
  const [open,setOpen]=useState(false),[passwordOpen,setPasswordOpen]=useState(false);
  const container=useRef(),trigger=useRef();
  const menuId=useId(),sidebar=variant==='sidebar';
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
  return <><div className={sidebar?'account-menu account-menu--sidebar':'account-menu'} ref={container}>
    <button ref={trigger} className={sidebar?'profile sidebar-account-trigger':'account-trigger'} aria-label={sidebar?'Sidebar user account':'User account'} title="Open your account" aria-haspopup="menu" aria-expanded={open} aria-controls={menuId} disabled={disabled} onClick={()=>setOpen(v=>!v)}><span className={sidebar?'avatar small sidebar-avatar':'account-icon'}>{profile?.avatarUrl?<img src={profile.avatarUrl} alt="Your profile picture"/>:<UserRound size={20}/>}</span>{sidebar&&<span className="sidebar-account-details"><strong>{name}</strong><small>Member account</small></span>}<ChevronDown size={14}/></button>
    {open&&<div className="account-dropdown" role="menu" id={menuId} aria-label="User account menu">
      <div className="account-summary" role="none"><strong>{name}</strong>{(profile?.email||user.email)&&<span>{profile?.email||user.email}</span>}{user.phone&&<span>{`+${user.phone.replace(/^\+/, '')}`}</span>}{profile?.phone&&(!user.phone||profile.phone.replace(/^\+/, '')!==user.phone.replace(/^\+/, ''))&&<span>{profile.phone}</span>}</div>
      <button role="menuitem" onClick={()=>{setOpen(false);onProfile();}}><UserRound size={17}/>My profile</button>
      <button role="menuitem" disabled={disabled} onClick={()=>{setOpen(false);setPasswordOpen(true);}}><KeyRound size={17}/>Change password</button>
      <button role="menuitem" disabled={disabled} onClick={onSignOut}><LogOut size={17}/>Logout</button>
    </div>}
  </div>{passwordOpen&&createPortal(<ChangePasswordDialog user={user} returnFocusRef={trigger} onClose={()=>setPasswordOpen(false)}/>,document.body)}</>;
}
