import assert from 'node:assert/strict';
import test from 'node:test';
import { createSyncServer, mergeSyncStates } from './server.mjs';

async function start() {
  const app = createSyncServer({ dbPath: ':memory:' });
  await new Promise((resolve) => app.server.listen(0, '127.0.0.1', resolve));
  const { port } = app.server.address();
  const base = `http://127.0.0.1:${port}`;
  async function api(method, path, { token, body } = {}) {
    const res = await fetch(base + path, {
      method,
      headers: {
        ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const json = await res.json();
    return { status: res.status, json };
  }
  return { app, api };
}

test('register, login, me and logout', async () => {
  const { app, api } = await start();
  try {
    let r = await api('POST', '/api/auth/register', { body: { email: 'Test@Example.com', password: 'secret1', deviceName: 'PC' } });
    assert.equal(r.status, 201);
    assert.equal(r.json.user.email, 'test@example.com');
    assert.ok(r.json.token);
    const token = r.json.token;

    r = await api('POST', '/api/auth/register', { body: { email: 'test@example.com', password: 'secret1' } });
    assert.equal(r.status, 409);

    r = await api('POST', '/api/auth/login', { body: { email: 'test@example.com', password: 'wrong' } });
    assert.equal(r.status, 401);

    r = await api('GET', '/api/auth/me', { token });
    assert.equal(r.status, 200);
    assert.equal(r.json.user.email, 'test@example.com');

    r = await api('POST', '/api/auth/logout', { token });
    assert.equal(r.status, 200);
    r = await api('GET', '/api/auth/me', { token });
    assert.equal(r.status, 401);
  } finally {
    app.close();
  }
});

test('device pairing via code and secret', async () => {
  const { app, api } = await start();
  try {
    const phone = await api('POST', '/api/auth/register', { body: { email: 'phone@example.com', password: 'secret1' } });
    const phoneToken = phone.json.token;

    const start = await api('POST', '/api/pair/start', { body: { deviceName: 'Masaüstü', platform: 'linux' } });
    assert.equal(start.status, 201);
    assert.match(start.json.code, /^\d{6}$/);
    assert.ok(start.json.secret);

    let poll = await api('POST', '/api/pair/poll', { body: { secret: start.json.secret } });
    assert.equal(poll.json.status, 'pending');

    const approve = await api('POST', '/api/pair/approve', { token: phoneToken, body: { code: start.json.code } });
    assert.equal(approve.status, 200);

    poll = await api('POST', '/api/pair/poll', { body: { secret: start.json.secret } });
    assert.equal(poll.status, 200);
    assert.equal(poll.json.status, 'approved');
    assert.ok(poll.json.token);
    assert.equal(poll.json.user.email, 'phone@example.com');

    const me = await api('GET', '/api/auth/me', { token: poll.json.token });
    assert.equal(me.status, 200);

    const devices = await api('GET', '/api/account/devices', { token: phoneToken });
    assert.equal(devices.json.devices.length, 2);

    poll = await api('POST', '/api/pair/poll', { body: { secret: start.json.secret } });
    assert.equal(poll.status, 409);
  } finally {
    app.close();
  }
});

test('sync merges records by newest updatedAt and keeps tombstones', async () => {
  const { app, api } = await start();
  try {
    const reg = await api('POST', '/api/auth/register', { body: { email: 'sync@example.com', password: 'secret1' } });
    const token = reg.json.token;

    const state1 = {
      liked: [
        { videoId: 'a', track: { videoId: 'a', title: 'A' }, updatedAt: 10, deleted: false },
        { videoId: 'b', track: { videoId: 'b', title: 'B' }, updatedAt: 5, deleted: false },
      ],
      playlists: [{ id: 'p1', playlist: { id: 'p1', name: 'Liste', tracks: [] }, updatedAt: 7, deleted: false }],
      recent: [{ videoId: 'a', track: { videoId: 'a', title: 'A' }, updatedAt: 10, deleted: false }],
      recentClearedAt: 0,
    };
    let r = await api('POST', '/api/sync', { token, body: { state: state1 } });
    assert.equal(r.status, 200);
    assert.equal(r.json.rev, 1);
    assert.equal(r.json.state.liked.length, 2);

    // Delete "a", add "c"; older "b" update must not replace newer local data.
    const state2 = {
      liked: [
        { videoId: 'a', updatedAt: 20, deleted: true },
        { videoId: 'b', track: { videoId: 'b', title: 'Old B' }, updatedAt: 1, deleted: false },
        { videoId: 'c', track: { videoId: 'c', title: 'C' }, updatedAt: 15, deleted: false },
      ],
      playlists: [{ id: 'p1', updatedAt: 25, deleted: true }],
      recent: [],
      recentClearedAt: 18,
    };
    r = await api('POST', '/api/sync', { token, body: { state: state2 } });
    assert.equal(r.json.rev, 2);
    const liked = Object.fromEntries(r.json.state.liked.map((x) => [x.videoId, x]));
    assert.equal(liked.a.deleted, true);
    assert.equal(liked.a.updatedAt, 20);
    assert.equal(liked.b.track.title, 'B');
    assert.equal(liked.b.updatedAt, 5);
    assert.equal(liked.c.deleted, false);
    assert.equal(r.json.state.playlists[0].deleted, true);
    assert.equal(r.json.state.recent.length, 0);

    const fetched = await api('GET', '/api/sync', { token });
    assert.equal(fetched.json.rev, 2);
    assert.equal(fetched.json.state.liked.length, 3);
  } finally {
    app.close();
  }
});

test('mergeSyncStates handles empty and malformed input', () => {
  const merged = mergeSyncStates(null, { liked: [null, { videoId: 'x', updatedAt: 3 }] });
  assert.equal(merged.liked.length, 1);
  assert.equal(merged.liked[0].videoId, 'x');
  assert.deepEqual(merged.playlists, []);
});
