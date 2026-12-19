import React from 'react';
import {ExternalLink} from 'lucide-react';
import {FIELDS,links,safeUrl} from './data';
import CareerEmailsField from './CareerEmailsField';

export default function CompanyDetails({company,categories,editable,isAdmin,onChange}){
  const change=(key,value)=>onChange({...company,[key]:value});
  function field(key,{area=false,type='text'}={}){return <label className={area?'field span-2':'field'} key={key}><span>{FIELDS[key]}</span>{area?<textarea disabled={!editable} rows={3} value={company[key]||''} onChange={event=>change(key,event.target.value)}/>:<input disabled={!editable} type={type} value={company[key]||''} onChange={event=>change(key,event.target.value)}/>}</label>;}
  const websites=[['Website',safeUrl(company.website)],...links(company.careers).map((url,index)=>[`Careers${links(company.careers).length>1?' '+(index+1):''}`,url]),['LinkedIn',safeUrl(company.linkedin)]].filter(([,url])=>url);
  return <div className="company-detail-sections">
    <section className="company-detail-section"><h2>Company information</h2><div className="form-grid">
      {field('name')}<label className="field"><span>Company category</span><select disabled={!editable} value={company.category_id||''} onChange={event=>onChange({...company,category_id:event.target.value,category:categories.find(category=>category.id===event.target.value)?.name||''})}><option value="">Uncategorized</option>{categories.map(category=><option key={category.id} value={category.id}>{category.name}</option>)}</select></label>
      {['industry','city','state','country'].map(key=>field(key))}{field('address',{area:true})}
      <div className="company-verification span-2"><label><input type="checkbox" checked={company.isVerified==='true'} disabled={!isAdmin} onChange={event=>onChange({...company,isVerified:event.target.checked?'true':'false',verificationRequested:'true'})}/><span>{company.isVerified==='true'?'Verified company':'Unverified company'}</span></label><small>{isAdmin?'Mark verified after checking the company details.':'Verification is managed by administrators.'}</small></div>
    </div></section>
    <section className="company-detail-section"><h2>Website and career links</h2>{!!websites.length&&<div className="quick-links">{websites.map(([label,url],index)=><a key={index} href={url} target="_blank" rel="noopener noreferrer">{label}<ExternalLink size={13}/></a>)}</div>}<div className="form-grid">{field('website')}{field('linkedin')}{field('careers',{area:true})}</div></section>
    <section className="company-detail-section"><h2>Company contact</h2><div className="form-grid">{field('email',{type:'email'})}<CareerEmailsField value={company.careerEmails||''} disabled={!editable} onChange={value=>change('careerEmails',value)}/></div></section>
  </div>;
}
