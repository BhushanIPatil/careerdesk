import React from 'react';
import {ExternalLink} from 'lucide-react';
import {FIELDS,safeUrl} from './data';
import {COMPANY_CATEGORIES} from './company-options';


export default function CompanyDetails({company,editable,onChange}){
  const change=(key,value)=>onChange({...company,[key]:value});
  function field(key,{area=false,type='text'}={}){return <label className="field" key={key}><span>{FIELDS[key]}</span>{area?<textarea disabled={!editable} rows={2} value={company[key]||''} onChange={event=>change(key,event.target.value)}/>:<input disabled={!editable} type={type} value={company[key]||''} onChange={event=>change(key,event.target.value)}/>}</label>;}
  const websites=[['Website',safeUrl(company.website)],['LinkedIn',safeUrl(company.linkedin)]].filter(([,url])=>url);
  return <div className="company-detail-sections">
    <section className="company-detail-section"><h2>Company information</h2><div className="form-grid company-information-grid">
      {field('name')}
      <label className="field"><span>Category</span><select disabled={!editable} value={company.category_id||''} onChange={event=>{const category=COMPANY_CATEGORIES.find(item=>item.id===event.target.value);onChange({...company,category_id:category?.id||'',category:category?.name||''});}}><option value="">No category</option>{COMPANY_CATEGORIES.map(category=><option key={category.id} value={category.id}>{category.name}</option>)}</select></label>
      {field('address',{area:true})}
    </div></section>
    <section className="company-detail-section"><h2>Website and LinkedIn</h2>{!!websites.length&&<div className="quick-links">{websites.map(([label,url],index)=><a key={index} href={url} target="_blank" rel="noopener noreferrer">{label}<ExternalLink size={13}/></a>)}</div>}<div className="form-grid">{field('website')}{field('linkedin')}</div></section>
  </div>;
}
