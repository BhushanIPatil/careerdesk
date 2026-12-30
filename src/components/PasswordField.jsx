import React,{useId,useState} from 'react';
import {Eye,EyeOff} from 'lucide-react';
import './password-field.css';

export default function PasswordField({label='Password',id,disabled=false,...props}){
 const generatedId=useId();
 const inputId=id||generatedId;
 const [visible,setVisible]=useState(false);
 return <div className="field password-field">
  <label htmlFor={inputId}>{label}</label>
  <div className="password-control">
   <input {...props} id={inputId} disabled={disabled} type={visible?'text':'password'}/>
   <button type="button" className="password-visibility" disabled={disabled} aria-label={visible?'Hide password':'Show password'} aria-pressed={visible} aria-controls={inputId} onClick={()=>setVisible(value=>!value)}>{visible?<EyeOff size={18}/>:<Eye size={18}/>}</button>
  </div>
 </div>;
}
