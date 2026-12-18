import * as XLSX from 'xlsx';
import {FIELDS,guessImportField,normalizeStatus} from './data';

export const IMPORT_FIELDS={...FIELDS,id:'Company ID',applicationId:'Application ID',category_id:'Category ID',application_status_id:'Application status ID',contact_name:'My contact: name',contact_role:'My contact: role',contact_email:'My contact: email',contact_phone:'My contact: phone',contact_linkedin:'My contact: LinkedIn',contact_notes:'My contact: notes',reference_name:'My reference: name',reference_role:'My reference: relationship',reference_email:'My reference: email',reference_phone:'My reference: phone',reference_linkedin:'My reference: LinkedIn',reference_notes:'My reference: notes'};
export function suggestBinding(header){
  const key=String(header).toLowerCase().replace(/[^a-z0-9]/g,'');
  for(const prefix of ['contact','reference']){
    for(const field of ['name','role','email','phone','linkedin','notes'])if(key===prefix+field)return prefix+'_'+field;
  }
  return guessImportField(header)||'__extra';
}
export function readImportSheet(workbook,sheet,headerRow=null){
  if(!workbook.Sheets[sheet])throw Error('Choose a worksheet.');
  const matrix=XLSX.utils.sheet_to_json(workbook.Sheets[sheet],{header:1,defval:'',raw:false});
  if(!matrix.length)throw Error('This worksheet is empty.');
  const detected=matrix.findIndex(row=>row.some(value=>guessImportField(value)==='name'));
  const first=matrix.findIndex(row=>row.some(value=>String(value).trim()));
  const index=headerRow===null?(detected>=0?detected:Math.max(0,first)):headerRow-1;
  if(!Number.isInteger(index)||index<0||index>=matrix.length)throw Error('Choose a valid header row.');
  const rows=matrix.slice(index+1);
  if(rows.length>100000)throw Error('Please import at most 100,000 rows at a time.');
  const width=rows.reduce((max,row)=>Math.max(max,row.length),matrix[index].length);
  const headers=Array.from({length:width},(_,column)=>String(matrix[index][column]??'').trim()||`Column ${column+1}`);
  return {headers,rows,headerRow:index+1,totalRows:matrix.length};
}
export function mapImportRows(sheet,bindings){
  if(!bindings.includes('name'))throw Error('Map one Excel column to Company (required).');
  const seen=new Set();
  for(const binding of bindings){
    if(binding==='__extra'||binding==='__skip')continue;
    if(!Object.hasOwn(IMPORT_FIELDS,binding))throw Error('Choose a valid field for each column.');
    if(seen.has(binding))throw Error(`More than one column is mapped to ${IMPORT_FIELDS[binding]}. Choose a different field or skip the duplicate.`);
    seen.add(binding);
  }
  let skipped=0;
  const companies=[];
  const extraNames=new Set();
  const extras=sheet.headers.map((header,index)=>{
    if(bindings[index]!=='__extra')return '';
    let name=header;let suffix=2;while(extraNames.has(name))name=`${header} (${suffix++})`;extraNames.add(name);return name;
  });
  for(const row of sheet.rows){
    if(!row.some(value=>String(value??'').trim()))continue;
    const company={id:crypto.randomUUID(),name:'',contacts:[],extra:Object.create(null),status:'Not applied',priority:'Normal',createdAt:new Date().toISOString(),updatedAt:new Date().toISOString()};
    const people={contact:{},reference:{}};
    bindings.forEach((binding,index)=>{
      const value=String(row[index]??'').trim();if(!value||binding==='__skip')return;
      if(binding==='__extra'){company.extra[extras[index]]=value;return;}
      if(binding.startsWith('contact_')){people.contact[binding.slice(8)]=value;return;}
      if(binding.startsWith('reference_')){people.reference[binding.slice(10)]=value;return;}
      company[binding]=value;
    });
    if(!company.name){skipped++;continue;}
    company.status=normalizeStatus(company.status);
    for(const [kind,person] of Object.entries(people)){
      const name=person.name||person.email||person.phone;
      if(name)company.contacts.push({id:crypto.randomUUID(),kind,name,role:'',email:'',phone:'',linkedin:'',notes:'',...person});
    }
    companies.push(company);
  }
  return {companies,headers:sheet.headers,skipped};
}
