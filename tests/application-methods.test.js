import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {validateApplicationMethods} from '../src/application-methods.js';
import {newApplication,chooseApplication} from '../src/company-access.js';

test('new applications default to Software Engineer without changing existing roles',()=>{
  const company={id:'company',name:'Acme'};
  assert.equal(newApplication(company).role,'Software Engineer');
  assert.equal(chooseApplication(company,{id:'existing',role:''}).role,'');
  assert.equal(chooseApplication(company,{id:'existing',role:'Backend Engineer'}).role,'Backend Engineer');
});

test('LinkedIn and LinkedIn message methods both pass frontend and database validation',async()=>{
  const db=new PGlite();
  try{
    await db.exec("create role anon;create role authenticated;create schema careerdesk_internal;create function careerdesk_internal.safe_date(text) returns date language sql immutable as $$select nullif($1,'')::date$$;");
    await db.exec(await readFile(new URL('../supabase/migrations/202612180012_linkedin_apply_method.sql',import.meta.url),'utf8'));
    const methods=['linkedin','linkedin_apply'].map(type=>({id:type,type,reference:'https://linkedin.com/jobs/view/123',date:'',notes:''}));
    assert.deepEqual(validateApplicationMethods(methods),methods);
    const result=await db.query('select careerdesk_internal.application_methods($1::jsonb) as methods',[JSON.stringify(methods)]);
    assert.deepEqual(result.rows[0].methods,methods);
    await assert.rejects(db.query('select careerdesk_internal.application_methods($1::jsonb)',[JSON.stringify([{...methods[0],type:'invalid'}])]),/Invalid application method/);
  }finally{await db.close();}
});
