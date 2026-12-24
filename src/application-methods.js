export const APPLICATION_METHODS={email:'Email',linkedin:'LinkedIn message',linkedin_apply:'LinkedIn',whatsapp:'WhatsApp message',call:'Phone call',career_site:'Career website',other:'Other'};
export function validateApplicationMethods(methods){
  if(!Array.isArray(methods)||methods.length>100)throw Error('Application methods must be a list of at most 100 entries.');
  const ids=new Set();
  for(const method of methods){
    if(!method||typeof method!=='object'||!Object.hasOwn(APPLICATION_METHODS,method.type)||typeof method.id!=='string'||!method.id||method.id.length>100||ids.has(method.id))throw Error('Invalid or duplicate application method.');
    ids.add(method.id);
    if(Object.values(method).some(value=>typeof value!=='string')||['reference','date','notes'].some(key=>typeof method[key]!=='string')||method.reference.length>1000||method.notes.length>4000||method.date.length>10||method.date&&!/^\d{4}-\d{2}-\d{2}$/.test(method.date))throw Error('Invalid application method details.');
  }
  return methods;
}
export const parseApplicationMethods=value=>validateApplicationMethods(typeof value==='string'?JSON.parse(value||'[]'):value||[]);
