import {test} from 'node:test';
import assert from 'node:assert/strict';
import {connectionFields,saveConnection} from '../src/connection-fields.js';
import {prepareCompanyRecord,chooseApplication,switchApplication} from '../src/company-access.js';
import {validateBackup} from '../src/data.js';

test('minimal contacts and references retain their types and string values through backup and save',()=>{
  const contacts=[
    saveConnection({id:'one',kind:'contact',name:' Recruiter '},'WhatsApp','+91 0123456789'),
    saveConnection({id:'two',kind:'contact',name:'Engineer'},'LinkedIn','https://linkedin.com/in/engineer'),
    saveConnection({id:'three',kind:'reference',name:'Referrer'},'LinkedIn','https://linkedin.com/in/referrer'),
    saveConnection({id:'four',kind:'reference',name:'Colleague'},'Phone','0012345'),
  ];
  const company={id:'company',name:'Acme',status:'Not applied',contacts,applications:[],extra:{}};
  const [restored]=validateBackup(JSON.parse(JSON.stringify({format:'career-desk',version:2,companies:[company]})));
  const saved=prepareCompanyRecord(restored);
  assert.deepEqual(saved.contacts.map(connectionFields),[
    {type:'WhatsApp',value:'+91 0123456789'},
    {type:'LinkedIn',value:'https://linkedin.com/in/engineer'},
    {type:'LinkedIn',value:'https://linkedin.com/in/referrer'},
    {type:'Phone',value:'0012345'},
  ]);
  assert.deepEqual(saved.contacts.map(person=>person.kind),['contact','linkedin','reference','reference']);
  assert.equal(saved.contacts[0].name,'Recruiter');
});

test('legacy connections remain readable and editing retains hidden details',()=>{
  const legacy={id:'legacy',kind:'linkedin',name:'Engineer',role:'Developer',phone:'+123',linkedin:'https://linkedin.com/in/legacy',notes:'Keep this',email:'hello@example.com'};
  assert.deepEqual(connectionFields(legacy),{type:'LinkedIn',value:legacy.linkedin});
  const edited=saveConnection({...legacy,company:undefined},'WhatsApp','+456');
  assert.equal(edited.notes,legacy.notes);
  assert.equal(edited.email,legacy.email);
  assert.equal(edited.linkedin,legacy.linkedin);
  assert.ok(Object.values(edited).every(value=>typeof value==='string'));
  assert.deepEqual(connectionFields(edited),{type:'WhatsApp',value:'+456'});
});

test('job descriptions and preparation notes stay separate for multiple applications',()=>{
  const first={id:'first',status:'Applied',role:'Developer',notes:'Review React',extra:{jobDescription:'Build frontend apps',existing:'Preserve'}};
  const second={id:'second',status:'Interview',notes:'Review SQL',extra:{jobDescription:'Build APIs'}};
  let company=chooseApplication({id:'company',name:'Acme',contacts:[],applications:[first,second]},first);
  company={...company,notes:'Review React hooks',extra:{...company.extra,jobDescription:'Build React apps'}};
  const switched=switchApplication(company,second);
  assert.equal(switched.notes,'Review SQL');
  assert.equal(switched.extra.jobDescription,'Build APIs');
  const record=prepareCompanyRecord(switched);
  assert.equal(record.applications[0].notes,'Review React hooks');
  assert.deepEqual(record.applications[0].extra,{jobDescription:'Build React apps',existing:'Preserve'});
});
