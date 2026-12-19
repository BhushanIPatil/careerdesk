import React,{useEffect,useState} from 'react';
import {Plus,X} from 'lucide-react';

export default function CareerEmailsField({value='',onChange,disabled=false}){
  const [rows,setRows]=useState(()=>value?value.split(/\r?\n/):['']);
  useEffect(()=>{setRows(value?value.split(/\r?\n/):['']);},[value]);
  function update(next){setRows(next);onChange(next.join('\n'));}
  return <fieldset className="career-email-field span-2" disabled={disabled}>
    <legend>Career email addresses</legend>
    <p>Recruitment or HR email addresses for this company.</p>
    {rows.map((email,index)=><div className="career-email-row" key={index}><input type="email" aria-label={`Career email ${index+1}`} value={email} placeholder="careers@example.com" onChange={event=>update(rows.map((item,row)=>row===index?event.target.value:item))}/>{!disabled&&<button type="button" className="icon" aria-label={`Remove career email ${index+1}`} onClick={()=>update(rows.length===1?['']:rows.filter((_,row)=>row!==index))}><X size={16}/></button>}</div>)}
    {!disabled&&<button type="button" className="text-button" onClick={()=>setRows([...rows,''])}><Plus size={15}/>Add email address</button>}
  </fieldset>;
}
