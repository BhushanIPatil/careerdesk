// Stable codes retain compatibility with existing backups and spreadsheets.
export const APPLICATION_STATUSES=Object.freeze([
  'Not applied','Shortlisted','Applied','In progress','Interview','Offer','Rejected','Withdrawn',
].map((name,index)=>Object.freeze({id:String(index+1),name})));
export const COMPANY_CATEGORIES=Object.freeze([
  'Information Technology','Pharmacy','Mechanical',
].map((name,index)=>Object.freeze({id:String(index+1),name})));
