export const CONNECTION_TYPES=['Phone','WhatsApp','LinkedIn'];

// Preserve the existing database and backup format. The role/relationship is
// the channel; phone stores a number or URL as text for simplified entries.
export function connectionFields(person){
  if(CONNECTION_TYPES.includes(person.role))return {type:person.role,value:person.phone??person.linkedin??''};
  const type=person.kind==='linkedin'||(!person.phone&&person.linkedin)?'LinkedIn':'Phone';
  return {type,value:(type==='LinkedIn'?person.linkedin||person.phone:person.phone||person.linkedin)||person.email||''};
}

export function saveConnection(person,type,value){
  const fields=Object.fromEntries(Object.entries(person).filter(([,value])=>typeof value==='string'));
  return {...fields,name:person.name.trim(),kind:person.kind==='reference'?'reference':type==='LinkedIn'?'linkedin':'contact',role:type,phone:String(value).trim()};
}
