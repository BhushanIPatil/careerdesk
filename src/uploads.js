export const UPLOAD_BATCH_ROWS=200;
export const UPLOAD_BATCH_BYTES=256*1024;
const encoder=new TextEncoder();
export function uploadBatches(rows){
 const batches=[];let batch=[],bytes=2;
 for(const row of rows){const size=encoder.encode(JSON.stringify(row)).byteLength+1;
  if(size>512*1024)throw Error(`The record for ${row.name||'a company'} exceeds 512 KB. Reduce its notes, extra fields, or contacts.`);
  if(batch.length&&(batch.length>=UPLOAD_BATCH_ROWS||bytes+size>UPLOAD_BATCH_BYTES)){batches.push(batch);batch=[];bytes=2;}
  batch.push(row);bytes+=size;
 }
 if(batch.length)batches.push(batch);return batches;
}
export async function uploadRecords(client,userId,rows,check,{onProgress=()=>{},signal,mode='merge'}={}){
 if(rows.length>100000)throw Error('Import at most 100,000 company records at a time.');
 const batches=uploadBatches(rows);if(new Set(rows.map(r=>r.id)).size!==rows.length)throw Error('Upload contains duplicate company IDs.');
 let uploaded=0;
 const report=extra=>onProgress({phase:'uploading',uploaded,total:rows.length,...extra});
 const active=()=>{if(signal?.aborted)throw Error(`Import cancelled. ${uploaded.toLocaleString()} confirmed records remain saved.`);};
 async function send(batch,attempt=0){
  active();let result;
  try{result=await client.rpc('save_company_batch',{p_rows:batch,p_user_id:userId,p_mode:mode});}
  catch{throw Error('The connection was interrupted. This batch may already be saved. Refresh before retrying.');}
  if(result.error){
   if(result.error.code==='57014'&&batch.length>1){report({retrying:true});const mid=Math.ceil(batch.length/2);await send(batch.slice(0,mid));await send(batch.slice(mid));return;}
   if(['40001','40P01'].includes(result.error.code)&&attempt<2){report({retrying:true});await new Promise(r=>setTimeout(r,300*(attempt+1)));return send(batch,attempt+1);}
   if(!result.error.code||/fetch|network|failed to send/i.test(result.error.message||''))throw Error('The connection was interrupted. This batch may already be saved. Refresh before retrying.');
   check(result.error);
  }
  uploaded+=batch.length;report();
 }
 report();try{for(const batch of batches)await send(batch);onProgress({phase:'complete',uploaded,total:rows.length});return uploaded;}
 catch(error){if(uploaded&&!/remain saved/.test(error.message))error.message+=` ${uploaded.toLocaleString()} confirmed records remain saved.`;throw error;}
}
