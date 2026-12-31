import * as XLSX from 'xlsx';
import {platform} from './platform';
import {FIELDS,matrixToCompanies} from './data';
import {parseApplicationMethods} from './application-methods';
export async function readWorkbook(file){if(file.size>40*1024*1024)throw Error('Please choose a file smaller than 40 MB.');return XLSX.read(await file.arrayBuffer(),{type:'array',cellDates:false});}
export function readCompanies(wb,sheet){const matrix=XLSX.utils.sheet_to_json(wb.Sheets[sheet],{header:1,defval:'',raw:false});if(matrix.length>100001)throw Error('Please import at most 100,000 rows at a time.');return matrixToCompanies(matrix);}
export function attachContacts(wb,companies){
 const byId=new Map(companies.map(c=>[c.id,c])),byName=new Map(companies.map(c=>[c.name,c]));
 const contactSheet=wb.SheetNames.find(n=>n.toLowerCase()==='contacts');
 if(contactSheet){for(const r of XLSX.utils.sheet_to_json(wb.Sheets[contactSheet],{defval:'',raw:false})){const c=byId.get(r['Company ID'])||byName.get(r.Company);if(c&&r.Name)c.contacts.push({id:String(r['Contact ID']||crypto.randomUUID()),kind:['reference','linkedin'].includes(String(r.Type||'contact').trim().toLowerCase())?String(r.Type).trim().toLowerCase():'contact',name:String(r.Name),role:String(r.Role||''),email:String(r.Email||''),phone:String(r.Phone||''),linkedin:String(r.LinkedIn||''),notes:String(r.Notes||'')});}}
 const apps=wb.SheetNames.find(n=>n.toLowerCase()==='applications');
 if(apps){for(const r of XLSX.utils.sheet_to_json(wb.Sheets[apps],{defval:'',raw:false})){const c=byId.get(r['Company ID'])||byName.get(r.Company);if(!c)continue;c.importApplications??=[];c.importApplications.push({id:String(r['Application ID']||crypto.randomUUID()),role:String(r.Role||''),status:String(r.Status||'Not applied'),application_status_id:String(r['Application Status ID']||''),priority:String(r.Priority||'Normal'),appliedDate:String(r['Applied date']||''),followupDate:String(r['Follow-up date']||''),followup:String(r['Follow-up action']||''),notes:String(r.Notes||''),extra:{},...(r.Methods?{methods:parseApplicationMethods(r.Methods)}:{})});}}

}
// aoa_to_sheet writes strings as text cells, never as formulas. Preserve exact values.
const clean=v=>v;
export function exportExcel(rows){
 const wb=XLSX.utils.book_new(),extras=[...new Set(rows.flatMap(c=>Object.keys(c.extra||{})))].filter(k=>!Object.values(FIELDS).includes(k));
 const matrix=[['Company ID','Application ID',...Object.values(FIELDS),...extras],...rows.map(c=>[c.id,c.applicationId||'',...Object.keys(FIELDS).map(k=>clean(c[k]??'')),...extras.map(k=>clean(c.extra?.[k]??''))])];
 const ws=XLSX.utils.aoa_to_sheet(matrix);ws['!cols']=matrix[0].map(()=>({wch:30}));ws['!autofilter']={ref:ws['!ref']};XLSX.utils.book_append_sheet(wb,ws,'Companies');
 const contacts=[['Company ID','Company','Contact ID','Type','Name','Role','Email','Phone','LinkedIn','Notes'],...rows.flatMap(c=>(c.contacts||[]).map(p=>[c.id,c.name,p.id,p.kind||'contact',p.name,p.role,p.email,p.phone,p.linkedin,p.notes].map(v=>clean(v||''))))];
 XLSX.utils.book_append_sheet(wb,XLSX.utils.aoa_to_sheet(contacts),'Contacts');
 const applications=[['Company ID','Company','Application ID','Role','Status','Application Status ID','Priority','Applied date','Follow-up date','Follow-up action','Notes','Methods'],...rows.flatMap(c=>(c.applications||[]).map(a=>[c.id,c.name,a.id,a.role,a.status,a.application_status_id||'',a.priority,a.appliedDate,a.followupDate,a.followup,a.notes,JSON.stringify(a.methods||[])].map(v=>v||'')))];
 XLSX.utils.book_append_sheet(wb,XLSX.utils.aoa_to_sheet(applications),'Applications');
 const filename='career-desk-'+new Date().toISOString().slice(0,10)+'.xlsx';
 if(platform.shareFile)return platform.shareFile(filename,new Blob([XLSX.write(wb,{bookType:'xlsx',type:'array'})],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'}));
 XLSX.writeFile(wb,filename);
}
export async function exportPDF(rows){const {jsPDF}=await import('jspdf');const {autoTable}=await import('jspdf-autotable');const doc=new jsPDF({orientation:'landscape'});doc.setFontSize(20);doc.text('Career Desk | Company report',14,18);doc.setFontSize(10);doc.text(`${rows.length.toLocaleString()} companies · Exported ${new Date().toLocaleDateString()} · Contacts included below each company`,14,26);autoTable(doc,{startY:33,head:[['Company / role','Location','Application','Follow-up','Contacts / links / notes']],body:rows.map(c=>[`${c.name}\n${c.role||''}`,[c.city,c.state,c.country].filter(Boolean).join(', '),c.status+(c.appliedDate?'\n'+c.appliedDate:''),c.followupDate||'',[(c.contacts||[]).map(p=>[p.name,p.role,p.email,p.phone,p.linkedin,p.notes].filter(Boolean).join(' | ')).join('\n'),c.careers||c.website,c.notes].filter(Boolean).join('\n')]),styles:{fontSize:8,overflow:'linebreak',cellPadding:3},headStyles:{fillColor:[24,61,52]},columnStyles:{0:{cellWidth:47},1:{cellWidth:38},2:{cellWidth:30},3:{cellWidth:25},4:{cellWidth:'auto'}},didDrawPage:()=>{doc.setFontSize(8);doc.text(`Career Desk · ${doc.getNumberOfPages()}`,14,doc.internal.pageSize.height-8);}});if(platform.shareFile)await platform.shareFile('career-desk-report.pdf',doc.output('blob'));else doc.save('career-desk-report.pdf');}
export function downloadJSON(companies){const blob=new Blob([JSON.stringify({format:'career-desk',version:2,exportedAt:new Date().toISOString(),companies},null,2)],{type:'application/json'});if(platform.shareFile)return platform.shareFile('career-desk-backup.json',blob);const a=document.createElement('a');a.href=URL.createObjectURL(blob);a.download='career-desk-backup.json';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000);}
