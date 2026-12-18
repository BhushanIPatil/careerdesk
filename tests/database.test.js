import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

test('Supabase SQL: private accounts, atomic imports/restores, conflicts and permissions', async t => {
  const db = new PGlite();
  const alice = '11111111-1111-4111-8111-111111111111';
  const bob = '22222222-2222-4222-8222-222222222222';
  const company = (id, name = 'Acme') => ({ id, name, status: 'Not applied', contacts: [], extra: {} });
  try {
    await db.exec(`
      create role anon; create role authenticated;
      create schema auth;
      create table auth.users(id uuid primary key);
      create function auth.uid() returns uuid language sql stable as
        $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
      grant usage on schema auth to authenticated, anon;
      insert into auth.users values ('${alice}'), ('${bob}');
    `);
    await db.exec(await readFile(new URL('../supabase/migrations/202612180001_career_desk.sql', import.meta.url), 'utf8'));
    const as = async id => { await db.exec('reset role'); await db.query("select set_config('request.jwt.claim.sub', $1, false)", [id]); await db.exec('set role authenticated'); };
    const revision = async id => (await db.query('select public.workspace_revision($1) as n', [id])).rows[0].n;
    const save = async (id, rows, rev, replace = false) => (await db.query('select public.save_companies($1::jsonb,$2,$3,$4) as n', [JSON.stringify(rows), replace, rev, id])).rows[0].n;

    await t.test('full-size directory imports in one transaction', async () => {
      await as(alice); assert.equal(await revision(alice), 0);
      const rows = Array.from({ length: 17874 }, (_, i) => company(String(i).padStart(6, '0')));
      assert.equal(await save(alice, rows, 0), 1);
      assert.equal((await db.query('select count(*)::int as n from public.companies')).rows[0].n, 17874);
      assert.equal(await revision(alice), 1);
    });
    await t.test('accounts cannot read or overwrite each other, including shared record IDs', async () => {
      await as(bob); assert.equal(await revision(bob), 0);
      assert.equal((await db.query('select * from public.companies')).rows.length, 0);
      await assert.rejects(save(alice, [company('000000', 'Forged')], 1), /Authentication required/);
      await assert.rejects(revision(alice), /Authentication required/);
      await save(bob, [company('000000', 'Bob company')], 0);
      assert.equal((await db.query('select record from public.companies')).rows[0].record.name, 'Bob company');
      assert.equal((await db.query('select * from public.workspaces')).rows.length, 1);
      await as(alice);
      assert.equal((await db.query("select record from public.companies where id='000000'")).rows[0].record.name, 'Acme');
    });
    await t.test('stale writes/deletes cannot overwrite newer data', async () => {
      await assert.rejects(save(alice, [company('000000', 'Stale')], 0), /WORKSPACE_CONFLICT/);
      await assert.rejects(db.query('select public.delete_company($1,$2,$3)', ['000000', 0, alice]), /WORKSPACE_CONFLICT/);
      assert.equal(await revision(alice), 1);
    });
    await t.test('failed restore rolls back deletion and every partial insert', async () => {
      await assert.rejects(save(alice, [company('valid'), { ...company('bad'), name: '' }], 1, true), /valid_company/);
      assert.equal((await db.query('select count(*)::int as n from public.companies')).rows[0].n, 17874);
      assert.equal(await revision(alice), 1);
      await assert.rejects(save(alice, [company('duplicate'), company('duplicate')], 1), /cannot affect row a second time/);
      assert.equal(await revision(alice), 1);
    });
    await t.test('restore replaces only the current account; delete is scoped to owner', async () => {
      assert.equal(await save(alice, [company('only', 'Restored')], 1, true), 2);
      assert.equal((await db.query('select count(*)::int as n from public.companies')).rows[0].n, 1);
      await db.query('select public.delete_company($1,$2,$3)', ['only', 2, alice]);
      assert.equal((await db.query('select * from public.companies')).rows.length, 0);
      await as(bob);
      assert.equal((await db.query('select record from public.companies')).rows[0].record.name, 'Bob company');
    });
    await t.test('direct writes and anonymous access are denied', async () => {
      await assert.rejects(db.query("delete from public.companies"), /permission denied/);
      await assert.rejects(db.query("update public.workspaces set revision=100"), /permission denied/);
      await db.exec('reset role; set role anon');
      await assert.rejects(db.query('select * from public.companies'), /permission denied/);
      await assert.rejects(revision(bob), /permission denied/);
      await assert.rejects(save(bob, [], 1), /permission denied/);
    });
  } finally { await db.close(); }
});
