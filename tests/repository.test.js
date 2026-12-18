import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRepository } from '../src/repository.js';

function fakeClient(count, revisions = [0]) {
  const state = { rpc: [], reads: 0, revisions: [...revisions] };
  const rows = Array.from({ length: count }, (_, i) => ({ id: String(i).padStart(6, '0'), record: { id: String(i), name: `Company ${i}` } }));
  return {
    state,
    async rpc(name, args) { state.rpc.push({ name, args }); return name === 'workspace_revision' ? { data: state.revisions.length > 1 ? state.revisions.shift() : state.revisions[0] } : { data: 9 }; },
    from() {
      let cursor = ''; const q = {
        select: () => q, eq: () => q, order: () => q, limit: () => q,
        gt: (_, value) => { cursor = value; return q; },
        then(resolve) { state.reads++; resolve({ data: rows.filter(r => r.id > cursor).slice(0, 500) }); },
      }; return q;
    },
  };
}
test('cloud reads fetch all 17,874 rows beyond the Supabase row limit', async () => {
  const client = fakeClient(17874), repo = createRepository(client, 'alice');
  assert.equal((await repo.loadCompanies()).length, 17874);
  assert.equal(client.state.reads, 36);
  assert.equal((await repo.loadCompanies()).length, 17874);
  assert.equal(client.state.reads, 36, 'unchanged workspaces only check the revision');
  await repo.saveCompanies([{ id: 'new' }]);
  assert.deepEqual(client.state.rpc.at(-1).args, { p_rows: [{ id: 'new' }], p_replace: false, p_expected_revision: 0, p_user_id: 'alice' });
});
test('reads retry a snapshot changed during pagination', async () => {
  const client = fakeClient(1001, [0, 1, 1, 1]), repo = createRepository(client, 'alice');
  assert.equal((await repo.loadCompanies()).length, 1001);
  assert.equal(client.state.reads, 6); assert.equal(repo.getRevision(), 1);
});
test('stale draft revisions are sent unchanged and database conflicts are actionable', async () => {
  const client = fakeClient(1, [4]), repo = createRepository(client, 'alice');
  await repo.loadCompanies();
  client.rpc = async (_, args) => { assert.equal(args.p_expected_revision, 2); return { error: { message: 'WORKSPACE_CONFLICT' } }; };
  await assert.rejects(repo.saveCompanies([], false, 2), /another device/);
  assert.equal(repo.getRevision(), 4);
});
test('failed writes do not poison the queue and missing setup is explained', async () => {
  const client = fakeClient(0), repo = createRepository(client, 'alice');
  await assert.rejects(repo.saveCompanies([]), /Refresh/);
  await repo.loadCompanies();
  const rpc = client.rpc;
  client.rpc = async () => ({ error: { code: 'PGRST202' } });
  await assert.rejects(repo.saveCompanies([]), /SQL migration/);
  client.rpc = rpc;
  await repo.saveCompanies([]); assert.equal(repo.getRevision(), 9);
});
