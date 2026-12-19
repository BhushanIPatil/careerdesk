export const careerEmailList=value=>[...new Set(String(value||'').split(/[\s,;|]+/).map(email=>email.trim()).filter(Boolean).map(email=>email.toLowerCase()))];
export function normalizeCareerEmails(value){
  const emails=careerEmailList(value);
  if(emails.some(email=>email.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)))throw Error('Enter valid career email addresses.');
  if(emails.length>100)throw Error('Add at most 100 career email addresses per company.');
  return emails.join('\n');
}
