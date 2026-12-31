import {showToast,notifyError} from './notifications';
import React, { useEffect, useRef, useState } from 'react';
import { UserRound, LoaderCircle, Check } from 'lucide-react';
import {saveProfile,validateAvatar} from './profiles';
import {platform} from './platform';
import './profile.css';

export default function Users({ user, profile, assignedRoles, onProfileChange }) {
  const fileInput=useRef();
  const [name,setName]=useState(profile?.display_name||''),[phone,setPhone]=useState(profile?.phone||''),[file,setFile]=useState(null),[preview,setPreview]=useState(''),[removeAvatar,setRemoveAvatar]=useState(false),[saving,setSaving]=useState(false);
  useEffect(()=>{setName(profile?.display_name||'');setPhone(profile?.phone||'');},[profile?.display_name,profile?.phone]);
  useEffect(()=>{if(!file){setPreview('');return;}const url=URL.createObjectURL(file);setPreview(url);return()=>URL.revokeObjectURL(url);},[file]);
  async function choosePicture(){
    if(!platform.pickAvatar){fileInput.current?.click();return;}
    try{const selected=await platform.pickAvatar();if(selected){validateAvatar(selected);setFile(selected);setRemoveAvatar(false);}}catch(error){notifyError(error);}
  }
  async function submitProfile(event){
    event.preventDefault();if(!profile)return;setSaving(true);
    try{const next=await saveProfile(user.id,profile,{name,phone,file,removeAvatar});onProfileChange(next);setFile(null);setRemoveAvatar(false);showToast('Your profile has been updated.');}
    catch(e){notifyError(e); }finally{setSaving(false);}
  }
  return <section className="panel user-profile-card compact-profile" aria-label="Profile details">
      <form className="profile-form" onSubmit={submitProfile}>
       <fieldset className="profile-editor" disabled={saving||!profile}>
        <div className="avatar-editor">
         <span className="profile-picture">{(preview||profile?.avatarUrl)&&!removeAvatar?<img src={preview||profile.avatarUrl} alt="Your profile picture"/>:<UserRound size={68}/>}</span>
         <div className="profile-photo-actions"><button type="button" className="button secondary" onClick={choosePicture}>Choose picture</button>{(profile?.avatar_path||file)&&!removeAvatar&&<button type="button" className="text-button" onClick={()=>{setFile(null);setRemoveAvatar(true);}}>Remove picture</button>}</div>
         <input ref={fileInput} aria-label="Profile picture" type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={e=>{const selected=e.target.files[0];e.target.value='';if(!selected)return;try{validateAvatar(selected);setFile(selected);setRemoveAvatar(false);}catch(error){showToast(error.message,'warning');}}}/>
         <small>JPEG, PNG, or WebP · up to 5 MB</small>
        </div>
        <div className="profile-info">
         <div className="form-grid">
          <label className="field"><span>Display name</span><input required maxLength={100} autoComplete="name" value={name} onChange={e=>setName(e.target.value)}/></label>
          {user.email&&<label className="field"><span>Email address</span><input type="email" readOnly value={profile?.email||user.email}/></label>}
          {user.phone&&<label className="field"><span>Login mobile number</span><input type="tel" readOnly value={`+${user.phone.replace(/^\+/, '')}`}/></label>}
          <label className="field"><span>{user.phone?'Contact phone number':'Phone number'}</span><input type="tel" autoComplete="tel" maxLength={40} value={phone} onChange={e=>setPhone(e.target.value)}/></label>
          <label className="field"><span>User roles</span><input readOnly value={assignedRoles?(assignedRoles.map(role=>role.name).join(', ')||'Not assigned'):(profile?.role?.name||'Not assigned')}/></label>
         </div>
         <button className="button primary" disabled={saving||!name.trim()}>{saving?<LoaderCircle size={16} className="spin"/>:<Check size={16}/>}Save profile</button>
        </div>
       </fieldset>
      </form>
    </section>;
}
