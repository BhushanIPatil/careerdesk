import React, { useEffect, useRef, useState } from 'react';
import { UserRound, LoaderCircle, Check } from 'lucide-react';
import { supabase } from './supabase';
import {saveProfile,validateAvatar} from './profiles';

export default function Users({ user, profile, onProfileChange, refreshVersion }) {
  const [members,setMembers]=useState([]),[loading,setLoading]=useState(true),[error,setError]=useState('');
  const fileInput=useRef();
  const [name,setName]=useState(profile?.display_name||''),[phone,setPhone]=useState(profile?.phone||''),[file,setFile]=useState(null),[preview,setPreview]=useState(''),[removeAvatar,setRemoveAvatar]=useState(false),[saving,setSaving]=useState(false),[message,setMessage]=useState('');
  useEffect(()=>{setName(profile?.display_name||'');setPhone(profile?.phone||'');},[profile?.display_name,profile?.phone]);
  useEffect(()=>{if(!file){setPreview('');return;}const url=URL.createObjectURL(file);setPreview(url);return()=>URL.revokeObjectURL(url);},[file]);
  useEffect(()=>{
    let active=true;
    async function load(){
      try{const rows=[];let after=null;while(true){const{data,error}=await supabase.rpc('directory_members',{p_after:after});if(error)throw error;rows.push(...data);if(data.length<500)break;after=data.at(-1).id;}if(active){setMembers(rows);setError('');}}
      catch(e){if(active)setError(e.message);}finally{if(active)setLoading(false);}
    }
    load();return()=>{active=false;};
  },[refreshVersion]);
  async function submitProfile(event){
    event.preventDefault();setSaving(true);setMessage('');setError('');
    try{const next=await saveProfile(user.id,profile,{name,phone,file,removeAvatar});onProfileChange(next);setMembers(prev=>prev.map(m=>m.id===user.id?{...m,display_name:next.display_name}:m));setFile(null);setRemoveAvatar(false);setMessage('Your profile has been updated.');}
    catch(e){setError(e.message);}finally{setSaving(false);}
  }
  const filtered=members;
  return <div className="users-module">
    <section className="panel user-profile-card"><div><span className="eyebrow">YOUR ACCOUNT</span><h2>My profile</h2><p>Your name identifies your company contributions. Your account details and profile picture stay private.</p></div>
      <form className="profile-form" onSubmit={submitProfile}>
        <div className="avatar-editor"><span className="profile-picture">{(preview||profile?.avatarUrl)&&!removeAvatar?<img src={preview||profile.avatarUrl} alt="Your profile picture"/>:<UserRound size={36}/>}</span><div><button type="button" className="button secondary" onClick={()=>fileInput.current?.click()}>Choose picture</button><input ref={fileInput} aria-label="Profile picture" type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={e=>{const selected=e.target.files[0];e.target.value='';if(!selected)return;try{validateAvatar(selected);setFile(selected);setRemoveAvatar(false);setError('');}catch(error){setError(error.message);}}}/><small>JPEG, PNG, or WebP · up to 5 MB</small>{(profile?.avatar_path||file)&&<button type="button" className="text-button" onClick={()=>{setFile(null);setRemoveAvatar(true);}}>Remove picture</button>}</div></div>
        <div className="form-grid"><label className="field"><span>Display name</span><input required maxLength={100} autoComplete="name" value={name} onChange={e=>setName(e.target.value)}/></label><label className="field"><span>Email address</span><input type="email" readOnly value={profile?.email||user.email}/><small>Synced from your Supabase login account.</small></label><label className="field"><span>Phone number</span><input type="tel" autoComplete="tel" maxLength={40} value={phone} onChange={e=>setPhone(e.target.value)}/></label></div>
        <label className="field"><span>User role</span><input readOnly value={profile?.role?.name||'Not assigned'}/><small>Assigned directly in Supabase.</small></label>
        <button className="button primary" disabled={saving||!name.trim()}>{saving?<LoaderCircle size={16} className="spin"/>:<Check size={16}/>}Save profile</button>
      </form>
      {message&&<p role="status" className="auth-message">{message}</p>}
    </section>
    {error&&<p role="alert" className="error-box">{error}</p>}
    <section className="panel"><div className="table-toolbar"><h2>Your contributions</h2><span className="muted">Your account</span></div>
      {loading?<div className="empty"><LoaderCircle className="spin"/>Loading your contributions…</div>:<div className="member-grid">{filtered.map(member=><article className="member-card" key={member.id}><span className="company-avatar"><UserRound size={21}/></span><div><strong>{member.display_name}{member.id===user.id&&<span className="member-you">You</span>}</strong><small>{Number(member.company_count).toLocaleString()} companies contributed</small></div></article>)}</div>}
      {!loading&&!filtered.length&&<div className="empty">No members match this name.</div>}
    </section>
  </div>;
}
