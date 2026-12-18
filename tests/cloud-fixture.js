import { expect } from '@playwright/test';

export const USER_ID = '11111111-1111-4111-8111-111111111111';
export async function mockCloud(context, state = { rows: new Map(), revision: 0, sockets: new Set() }) {
  state.sockets ||= new Set();
  const user = { id: USER_ID, email: 'owner@example.com', aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {} };
  const jwt = [ { alg: 'HS256', typ: 'JWT' }, { sub: USER_ID, exp: Math.floor(Date.now() / 1000) + 3600, role: 'authenticated' } ].map(x => Buffer.from(JSON.stringify(x)).toString('base64url')).join('.') + '.test';
  const broadcast = () => {
    for (const socket of state.sockets) if (socket.topic) socket.ws.send(JSON.stringify([socket.join, null, socket.topic, 'postgres_changes', {
      ids: [1], data: { schema: 'public', table: 'workspaces', type: 'UPDATE', commit_timestamp: new Date().toISOString(), errors: [], columns: [], record: { user_id: USER_ID, revision: state.revision }, old_record: { user_id: USER_ID } },
    }]));
  };
  await context.routeWebSocket('wss://career-desk-test.supabase.co/**', ws => {
    const socket = { ws }; state.sockets.add(socket);
    ws.onClose(() => state.sockets.delete(socket));
    ws.onMessage(message => {
      if (typeof message !== 'string') return;
      const [join, ref, topic, event, payload] = JSON.parse(message);
      if (event === 'phx_join') { socket.topic = topic; socket.join = join; }
      ws.send(JSON.stringify([join, ref, topic, 'phx_reply', { status: 'ok', response: event === 'phx_join' ? { postgres_changes: (payload.config.postgres_changes || []).map(c => ({ ...c, id: 1 })) } : {} }]));
    });
  });
  await context.route('https://career-desk-test.supabase.co/**', async route => {
    const req = route.request(), url = new URL(req.url()), body = req.postDataJSON();
    const reply = (json, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(json) });
    if (url.pathname.endsWith('/token')) {
      if (body.password === 'wrong-password') return reply({ msg: 'Invalid login credentials' }, 400);
      return reply({ access_token: jwt, token_type: 'bearer', refresh_token: 'test-refresh', expires_in: 3600, user });
    }
    if (url.pathname.endsWith('/signup')) return reply({ user, session: null });
    if (url.pathname.endsWith('/recover') || url.pathname.endsWith('/logout')) return reply({});
    if (url.pathname.endsWith('/user')) return reply(user);
    if (url.pathname.endsWith('/workspace_revision')) return reply(state.revision);
    if (url.pathname.endsWith('/save_companies') || url.pathname.endsWith('/delete_company')) {
      if (body.p_user_id !== USER_ID) return reply({ message: 'Authentication required' }, 403);
      if (body.p_expected_revision !== state.revision) return reply({ message: 'WORKSPACE_CONFLICT' }, 409);
      if (url.pathname.endsWith('/delete_company')) state.rows.delete(body.p_id);
      else { if (body.p_replace) state.rows.clear(); for (const row of body.p_rows) state.rows.set(row.id, row); }
      state.revision++; await reply(state.revision); broadcast(); return;
    }
    if (url.pathname.endsWith('/companies')) {
      const cursor = (url.searchParams.get('id') || 'gt.').slice(3);
      return reply([...state.rows.values()].sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0).filter(c => c.id > cursor).slice(0, Number(url.searchParams.get('limit') || 500)).map(record => ({ id: record.id, record })));
    }
    return reply({ message: `Unhandled mock endpoint: ${url.pathname}` }, 400);
  });
  return state;
}

export async function signIn(page) {
  await page.goto('/');
  await page.getByLabel('Email address').fill('owner@example.com');
  await page.getByLabel('Password', { exact: true }).fill('test-password');
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Add company', exact: true })).toBeEnabled();
}
