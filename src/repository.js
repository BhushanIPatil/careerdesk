// Mutations are transactional RPCs protected by RLS and a workspace revision.
// One revision event per import avoids a websocket event for every company.
export function createRepository(client, userId) {
  let revision = null;
  let cachedRows = null;
  let tail = Promise.resolve();
  const serial = fn => {
    const next = tail.then(fn);
    tail = next.catch(() => {});
    return next;
  };
  function check(error) {
    if (!error) return;
    if (error.message?.includes('WORKSPACE_CONFLICT')) throw Error('Your workspace changed on another device. Refresh the workspace, then reopen the company or import and try again. Your unsaved changes have been kept.');
    if (error.code === 'PGRST202' || error.code === '42P01') throw Error('Database setup is missing. Run the SQL migration in Supabase before using Career Desk.');
    throw Error(error.message || 'Could not reach Supabase. Check your connection and try again.');
  }
  const readRevision = async () => {
    const { data, error } = await client.rpc('workspace_revision', { p_user_id: userId });
    check(error); return data;
  };
  return {
    getRevision: () => revision,
    loadCompanies: () => serial(async () => {
      for (let attempt = 0; attempt < 3; attempt++) {
        const before = await readRevision();
        if (cachedRows && revision === before) return cachedRows;
        const companies = []; let cursor;
        while (true) {
          let query = client.from('companies').select('id,record').eq('user_id', userId).order('id').limit(500);
          if (cursor) query = query.gt('id', cursor);
          const { data, error } = await query;
          check(error);
          companies.push(...data.map(row => row.record));
          if (data.length < 500) break;
          cursor = data.at(-1).id;
        }
        if (before === await readRevision()) { revision = before; cachedRows = companies; return companies; }
      }
      throw Error('Your workspace is changing. Please refresh again in a moment.');
    }),
    saveCompanies: (rows, replace = false, expected = revision) => serial(async () => {
      if (expected === null) throw Error('Refresh your workspace before saving.');
      const { data, error } = await client.rpc('save_companies', {
        p_rows: rows, p_replace: replace, p_expected_revision: expected, p_user_id: userId,
      });
      check(error); revision = data; cachedRows = null;
    }),
    deleteCompany: (id, expected = revision) => serial(async () => {
      if (expected === null) throw Error('Refresh your workspace before deleting.');
      const { data, error } = await client.rpc('delete_company', { p_id: id, p_expected_revision: expected, p_user_id: userId });
      check(error); revision = data; cachedRows = null;
    }),
  };
}
