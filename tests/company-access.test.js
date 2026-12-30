import {test} from 'node:test';
import assert from 'node:assert/strict';
import {canEditCompany,prepareCompanyRecord,personalBackup,chooseApplication,switchApplication,matchBackupRecords} from '../src/company-access.js';
import {validateAvatar} from '../src/profiles-validation.js';
test('private records use the real company ID and no mirror record',()=>{const c={id:'company',ownerId:'alice',name:'Acme',contacts:[],status:'Applied',notes:'Mine',applicationId:'app',applicationVersion:'2',applications:[]};const r=prepareCompanyRecord(c);assert.equal(r.id,'company');assert.equal(r.sharedOwnerId,undefined);assert.equal(r.applications[0].id,'app');assert.equal(r.applications[0].notes,'Mine');assert.equal(canEditCompany(c,'bob'),false);assert.equal(canEditCompany({...c,ownerId:''},'bob'),false);});
test('a company without personal data does not create an application',()=>{const r=prepareCompanyRecord({id:'a',name:'Acme',status:'Not applied',contacts:[],extra:{},applications:[]});assert.deepEqual(r.applications,[]);});
test('switching applications preserves unsaved edits and a save includes all own applications',()=>{const c={id:'a',name:'Acme',contacts:[],applicationId:'one',applicationVersion:'1',role:'Changed role',status:'Applied',notes:'Unsaved',extra:{},applications:[{id:'one',role:'Original',status:'Applied',version:'1'},{id:'two',role:'Second',status:'Interview',version:'2'}]};const next=switchApplication(c,c.applications[1]);assert.equal(next.applicationId,'two');assert.equal(next.applications[0].notes,'Unsaved');const r=prepareCompanyRecord(next);assert.equal(r.applications.length,2);assert.equal(r.applications[0].role,'Changed role');assert.equal(chooseApplication(c,c.applications[1]).status,'Interview');});
test('backups include only companies owned by the current user',()=>{const own={id:'a',ownerId:'alice'},other={id:'b',ownerId:'bob',contacts:[]},tracked={...other,id:'c',contacts:[{id:'person'}]};assert.deepEqual(personalBackup([own,other,tracked],'alice'),[own]);});
test('avatar validation accepts supported images and rejects oversized files and SVG',()=>{assert.doesNotThrow(()=>validateAvatar({type:'image/png',size:100}));assert.throws(()=>validateAvatar({type:'image/svg+xml',size:100}),/JPEG/);assert.throws(()=>validateAvatar({type:'image/png',size:6000000}),/5 MB/);});
test('old backups match migrated company IDs and restore into the existing primary application',()=>{const existing=[{id:'alice:old',ownerId:'alice',name:'Acme',website:'https://acme.example',applicationId:'app',notes:'Current'}];const result=matchBackupRecords(existing,[{id:'old',name:'Acme',website:'https://acme.example',notes:'Backup note',status:'Interview',contacts:[]}],'alice');assert.equal(result[0].id,'alice:old');assert.equal(result[0].applications[0].id,'app');assert.equal(result[0].applications[0].notes,'Backup note');});

test('a legacy backup of another contributor creates an owned record without their version tokens',()=>{
 const foreign={id:'foreign',ownerId:'bob',name:'Acme',companyVersion:'8',contactsVersion:'old',applicationsVersion:'old',contacts:[],applications:[]};
 const [record]=matchBackupRecords([foreign],[foreign],'alice');
 assert.notEqual(record.id,foreign.id);assert.equal(record.ownerId,'alice');
 assert.equal(record.companyVersion,'');assert.equal(record.contactsVersion,'');assert.equal(record.applicationsVersion,'');
});
