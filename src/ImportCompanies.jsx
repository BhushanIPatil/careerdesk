import React,{useMemo,useRef,useState} from 'react';
import {ArrowLeft,FileSpreadsheet,LoaderCircle,Upload} from 'lucide-react';
import {readWorkbook} from './files';
import {IMPORT_FIELDS,mapImportRows,readImportSheet,suggestBinding} from './import-mapping';

export default function ImportCompanies({initialImport,onImport,onCancel}){
  const [source,setSource]=useState(initialImport||null);
  const [sheet,setSheet]=useState(()=>initialImport?.wb.SheetNames.find(name=>name.toLowerCase()==='companies')||initialImport?.wb.SheetNames[0]||'');
  const [headerRow,setHeaderRow]=useState(null),[bindings,setBindings]=useState(null);
  const [reading,setReading]=useState(false),[importing,setImporting]=useState(false),[error,setError]=useState('');
  const input=useRef(),readId=useRef(0);
  const data=useMemo(()=>{if(!source)return null;try{return readImportSheet(source.wb,sheet,headerRow);}catch(e){return {error:e.message};}},[source,sheet,headerRow]);
  const suggested=useMemo(()=>data&&!data.error?data.headers.map(suggestBinding):[],[data]);
  const mapping=bindings||suggested;
  const preview=useMemo(()=>{if(!data||data.error)return null;try{return mapImportRows(data,mapping);}catch(e){return {error:e.message};}},[data,mapping]);
  async function chooseFile(file){
    if(!file)return;const request=++readId.current;setReading(true);setError('');setSource(null);setBindings(null);setHeaderRow(null);
    try{const wb=await readWorkbook(file);if(request!==readId.current)return;setSheet(wb.SheetNames.find(name=>name.toLowerCase()==='companies')||wb.SheetNames[0]);setSource({wb,fileName:file.name});}
    catch(e){if(request===readId.current)setError(e.message);}finally{if(request===readId.current)setReading(false);}
  }
  async function submit(){
    if(!preview?.companies?.length)return;setImporting(true);setError('');
    try{await onImport(preview,source.wb);}catch(e){setError(e.message);}finally{setImporting(false);}
  }
  const disabled=reading||importing;
  return <section className="panel import-page">
    <button type="button" className="text-button" disabled={disabled} onClick={onCancel}><ArrowLeft size={16}/>Back to companies</button>
    <section className="import-upload"><FileSpreadsheet size={30}/><div><h2>1. Upload your spreadsheet</h2><p>Choose an Excel or CSV file, then match its columns to company fields.</p></div><button type="button" className="button secondary" disabled={disabled} onClick={()=>input.current.click()}><Upload size={16}/>{source?'Choose another file':'Choose file'}</button><input ref={input} type="file" accept=".xlsx,.xls,.csv" hidden onChange={event=>{chooseFile(event.target.files[0]);event.target.value='';}}/></section>
    {reading&&<p className="import-reading" role="status"><LoaderCircle size={17} className="spin"/>Reading spreadsheet…</p>}
    {error&&<p className="error-box" role="alert">{error}</p>}
    {source&&<>
      <p className="import-filename">{source.fileName}</p>
      <div className="form-grid import-sheet-controls"><label className="field"><span>Worksheet</span><select disabled={disabled} value={sheet} onChange={event=>{setSheet(event.target.value);setHeaderRow(null);setBindings(null);}}>{source.wb.SheetNames.map(name=><option key={name}>{name}</option>)}</select></label><label className="field"><span>Header row</span><input type="number" min={1} max={data?.totalRows} disabled={disabled} value={headerRow??data?.headerRow??1} onChange={event=>{setHeaderRow(Number(event.target.value)||1);setBindings(null);}}/></label></div>
      {data?.error?<p className="error-box" role="alert">{data.error}</p>:<>
        <div className="import-section-heading"><h2>2. Match your columns</h2><p>Company is required. Keep other columns as additional information, map them to fields, or skip them. Personal contact and reference fields stay private.</p></div>
        <div className="table-scroll import-mapping-table"><table><thead><tr><th>EXCEL COLUMN</th><th>SAMPLE VALUE</th><th>CAREERDESK FIELD</th></tr></thead><tbody>{data.headers.map((header,index)=><tr key={index}><td><strong>{header}</strong></td><td className="import-sample">{String(data.rows.find(row=>String(row[index]??'').trim())?.[index]??'—')}</td><td><select aria-label={`Map column ${index+1}: ${header}`} disabled={disabled} value={mapping[index]} onChange={event=>setBindings(mapping.map((value,column)=>column===index?event.target.value:value))}><option value="__extra">Keep as additional information</option><option value="__skip">Skip column</option>{Object.entries(IMPORT_FIELDS).map(([key,label])=><option key={key} value={key} disabled={mapping.some((value,column)=>column!==index&&value===key)}>{label}{key==='name'?' (required)':''}</option>)}</select></td></tr>)}</tbody></table></div>
        {preview?.error?<p className="error-box" role="alert">{preview.error}</p>:<>
          <div className="import-section-heading"><h2>3. Preview and import</h2><p>{preview?.companies.length.toLocaleString()} companies ready · {preview?.skipped.toLocaleString()} rows without a company name skipped. Showing the first 10 records.</p></div>
          <div className="table-scroll"><table><thead><tr><th>COMPANY</th><th>WEBSITE</th><th>CATEGORY</th><th>COUNTRY</th><th>PUBLIC EMAIL</th><th>MY CONTACTS</th></tr></thead><tbody>{preview?.companies.slice(0,10).map(company=><tr key={company.id}><td><strong>{company.name}</strong></td><td>{company.website||'—'}</td><td>{company.category||'—'}</td><td>{company.country||'—'}</td><td>{company.email||'—'}</td><td>{company.contacts.map(person=>[person.name,person.email,person.phone].filter(Boolean).join(' · ')).join('; ')||'—'}</td></tr>)}</tbody></table></div>
          <p className="info-note">Existing companies keep your saved edits; empty fields are enriched. Exported Contacts and Applications worksheets are also included when present.</p>
        </>}
      </>}
      <div className="import-page-actions"><button type="button" className="button secondary" disabled={disabled} onClick={onCancel}>Cancel</button><button type="button" className="button primary" disabled={disabled||!!data?.error||!!preview?.error||!preview?.companies?.length} onClick={submit}>{importing?<LoaderCircle size={16} className="spin"/>:<Upload size={16}/>}Import companies</button></div>
    </>}
  </section>;
}
