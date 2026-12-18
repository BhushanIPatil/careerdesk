import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

test('large-upload migration preserves live data and safely publishes staged datasets', async t => {
  const db = new PGlite(), alice = '11111111-1111-4111-8111-111111111111', bob = '22222222-2222-4222-8222-222222222222';
  const row = i => ({ id: String(i), name: `Company ${i}`, status: 'Applied', contacts: [], notes: 'Test note '.repeat(20) });
  const migration = async file => db.exec(await readFile(new URL(`../supabase/migrations/${file}`, import.meta.url), 'utf8'));
  const as = async user => { await db.exec('reset role'); await db.query("select set_config('request.jwt.claim.sub',$1,false)", [user]); await db.exec('set role authenticated'); };
  const begin = async (id, total, rev, user = alice) => db.query('select public.begin_company_upload($1,$2,$3,$4)', [id, total, rev, user]);
  const append = async (id, rows, batch = crypto.randomUUID(), user = alice) => db.query('select public.append_company_upload($1,$2,$3::jsonb,$4) as n', [id, batch, JSON.stringify(rows), user]);
  const finish = async (id, user = alice) => (await db.query('select public.finish_company_upload($1,$2) as n', [id, user])).rows[0].n;
  const visible = async () => (await db.query('select id,record from public.companies order by id')).rows;
  const revision = async () => (await db.query('select public.workspace_revision($1) as n', [alice])).rows[0].n;
  try {
    await db.exec(`create role anon; create role authenticated; create schema auth;
      create table auth.users(id uuid primary key);
      create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
      grant usage on schema auth to authenticated,anon;
      insert into auth.users values ('${alice}'),('${bob}');`);
    await migration('202612180001_career_desk.sql');
    await as(alice);
    await db.query('select public.save_companies($1::jsonb,false,0,$2)', [JSON.stringify([row('legacy')]), alice]);
    await db.exec('reset role'); await migration('202612180002_large_uploads.sql'); await as(alice);
    assert.equal((await visible())[0].id, 'legacy'); assert.equal(await revision(), 1);

    const upload = crypto.randomUUID();
    await t.test('bounded requests upload the full directory invisibly, with idempotent retries', async () => {
      await begin(upload, 17874, 1); await begin(upload, 17874, 1);
      await assert.rejects(append(upload, Array.from({ length: 201 }, (_, i) => row(i))), /too large/);
      const first = Array.from({ length: 200 }, (_, i) => row(i)), batch = crypto.randomUUID();
      await append(upload, first, batch); await append(upload, first, batch);
      await assert.rejects(append(upload, [row('different')], batch), /batch was changed/);
      assert.equal((await visible())[0].id, 'legacy');
      await assert.rejects(finish(upload), /incomplete/);
      for (let i = 200; i < 17874; i += 200) await append(upload, Array.from({ length: Math.min(200, 17874 - i) }, (_, n) => row(i + n)));
      assert.equal(await revision(), 1);
      assert.equal(await finish(upload), 2); assert.equal(await finish(upload), 2);
      assert.equal((await visible()).length, 17874); assert.equal(await revision(), 2);
      await assert.rejects(append(upload, [row('late')]), /expired upload/);
    });
    await t.test('RLS hides retired copies and other users uploads; RPCs reject forged ownership', async () => {
      assert.equal((await db.query("select * from public.companies where id='legacy'")).rows.length, 0);
      await as(bob); assert.equal((await visible()).length, 0);
      await assert.rejects(append(upload, [row('intruder')], crypto.randomUUID(), bob), /Upload not found/);
      await assert.rejects(finish(upload, alice), /Authentication required/);
      await assert.rejects(db.query('select * from public.company_uploads'), /permission denied/);
      await as(alice);
    });
    await t.test('invalid later batches and stale finalization leave the active workspace intact', async () => {
      const bad = crypto.randomUUID(); await begin(bad, 2, 2);
      await append(bad, [row('good')]);
      await assert.rejects(append(bad, [{ ...row('bad'), name: '' }]), /valid_company/);
      await assert.rejects(append(bad, [row('good')]), /duplicate key/);
      await assert.rejects(finish(bad), /incomplete/);
      const stale = crypto.randomUUID(); await begin(stale, 1, 2); await append(stale, [row('stale')]);
      await db.query('select public.save_companies($1::jsonb,false,2,$2)', [JSON.stringify([{ ...row('0'), notes: 'New device edit' }]), alice]);
      await assert.rejects(finish(stale), /WORKSPACE_CONFLICT/);
      assert.equal((await db.query("select record from public.companies where id='0'")).rows[0].record.notes, 'New device edit');
      assert.equal((await visible()).length, 17874);
      await db.query('select public.cancel_company_upload($1,$2)', [bad, alice]);
      await db.query('select public.cancel_company_upload($1,$2)', [stale, alice]);
    });
    await t.test('cleanup removes only retired/cancelled data in at most 500-row requests', async () => {
      let n, calls = 0;
      do { n = (await db.query('select public.cleanup_company_uploads($1) as n', [alice])).rows[0].n; assert.ok(n <= 500); calls++; } while (n && calls < 100);
      assert.equal((await visible()).length, 17874);
      await db.exec('reset role');
      assert.equal((await db.query('select count(*)::int as n from public.companies')).rows[0].n, 17874);
      await as(alice);
    });
    await t.test('expired uploads cannot publish and their abandoned rows can be cleaned', async () => {
      const expired = crypto.randomUUID(); await begin(expired, 1, 3); await append(expired, [row('expired')]);
      await db.exec('reset role');
      await db.query("update public.company_uploads set expires_at=now()-interval '1 day' where id=$1", [expired]);
      await as(alice); await assert.rejects(finish(expired), /expired upload/);
      await db.query('select public.cleanup_company_uploads($1)', [alice]);
      await db.query('select public.cleanup_company_uploads($1)', [alice]);
      assert.equal((await visible()).length, 17874);
      await db.exec('reset role');
      assert.equal((await db.query('select * from public.companies where dataset_id=$1', [expired])).rows.length, 0);
      await as(alice);
    });
    await t.test('empty restore publishes atomically and legacy bulk requests get actionable errors', async () => {
      const empty = crypto.randomUUID(); await begin(empty, 0, 3); assert.equal(await finish(empty), 4);
      assert.equal((await visible()).length, 0);
      const removed = (await db.query('select public.cleanup_company_uploads($1) as n', [alice])).rows[0].n;
      assert.equal(removed, 500, 'large retired datasets are removed in bounded requests');
      await assert.rejects(db.query('select public.save_companies($1::jsonb,true,4,$2)', ['[]', alice]), /updated CareerDesk/);
      await db.query('select public.save_companies($1::jsonb,false,4,$2)', [JSON.stringify([row('new')]), alice]);
      assert.equal((await visible())[0].id, 'new');
      await db.query('select public.delete_company($1,5,$2)', ['new', alice]); assert.equal((await visible()).length, 0);
      await db.exec('reset role; set role anon'); await assert.rejects(finish(upload), /permission denied/);
    });
  } finally { await db.close(); }
});
