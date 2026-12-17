import test from 'node:test';
import assert from 'node:assert/strict';

import { handleRequest } from './worker.mjs';

class FakeStatement {
  constructor(db, sql) {
    this.db = db;
    this.sql = sql.replace(/\s+/g, ' ').trim();
    this.args = [];
  }

  bind(...args) {
    this.args = args;
    return this;
  }

  async first() {
    if (this.sql.startsWith('SELECT id FROM rooms WHERE code = ?')) {
      const row = this.db.rows.find((r) => r.code === this.args[0]);
      return row ? { id: row.id } : null;
    }
    if (this.sql.startsWith('SELECT * FROM rooms WHERE code = ?')) {
      const row = this.db.rows.find((r) => r.code === this.args[0]);
      return row ? { ...row } : null;
    }
    throw new Error(`unexpected first: ${this.sql}`);
  }

  async run() {
    if (this.sql.startsWith('DELETE FROM rooms WHERE expires_at <= ?')) {
      const before = this.db.rows.length;
      this.db.rows = this.db.rows.filter((r) => r.expires_at > this.args[0]);
      return { meta: { changes: before - this.db.rows.length } };
    }
    if (this.sql.startsWith('DELETE FROM rooms WHERE code = ? AND owner_token_hash = ?')) {
      const before = this.db.rows.length;
      this.db.rows = this.db.rows.filter(
        (r) => !(r.code === this.args[0] && r.owner_token_hash === this.args[1]),
      );
      return { meta: { changes: before - this.db.rows.length } };
    }
    if (this.sql.startsWith('INSERT INTO rooms')) {
      const [
        id,
        code,
        campus_id,
        spot_id,
        spot_name,
        start_at,
        distance_km,
        pace_text,
        max_members,
        note,
        owner_token_hash,
        created_at,
        expires_at,
      ] = this.args;
      if (this.db.rows.some((r) => r.code === code)) {
        throw new Error('UNIQUE constraint failed: rooms.code');
      }
      this.db.rows.push({
        id,
        code,
        campus_id,
        spot_id,
        spot_name,
        start_at,
        distance_km,
        pace_text,
        max_members,
        note,
        owner_token_hash,
        created_at,
        expires_at,
      });
      return { meta: { changes: 1 } };
    }
    throw new Error(`unexpected run: ${this.sql}`);
  }
}

class FakeD1 {
  constructor() {
    this.rows = [];
  }

  prepare(sql) {
    return new FakeStatement(this, sql);
  }
}

const BASE_NOW = new Date('2026-12-17T10:00:00.000Z');

function roomPayload(overrides = {}) {
  return {
    campus_id: 'gzdx-dxc',
    spot_id: 'gzdx-track',
    spot_name: '田径场',
    start_at: '2026-12-17T12:00:00.000Z',
    max_members: 4,
    distance_km: 5,
    pace_text: "5'30\"",
    note: '轻松跑',
    ...overrides,
  };
}

async function createRoom(db, payload = roomPayload(), now = BASE_NOW) {
  return handleRequest(
    new Request('https://rooms.test/v1/rooms', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    }),
    { DB: db },
    now,
  );
}

test('创建房间：返回 6 位房间码、24 小时有效期与一次性房主令牌，不保存设备信息', async () => {
  const db = new FakeD1();
  const res = await createRoom(db);
  assert.equal(res.status, 201);
  const body = await res.json();
  assert.match(body.room.code, /^\d{6}$/);
  assert.equal(body.room.campus_id, 'gzdx-dxc');
  assert.equal(body.room.max_members, 4);
  assert.equal(body.room.distance_km, 5);
  assert.equal(body.room.note, '轻松跑');
  assert.equal(body.room.expires_at, '2026-12-18T10:00:00.000Z');
  assert.equal(body.room.created_at, '2026-12-17T10:00:00.000Z');
  assert.equal(typeof body.owner_token, 'string');
  assert.ok(body.owner_token.length > 10);
  assert.equal('owner_token' in body.room, false);
  assert.equal('owner_token_hash' in body.room, false);
  assert.equal('host_device_id' in body.room, false);

  assert.equal(db.rows.length, 1);
  assert.notEqual(db.rows[0].owner_token_hash, body.owner_token);
  assert.equal(db.rows[0].owner_token_hash.length, 64);
});

test('创建房间校验字段并拒绝非法输入 / 超大请求', async () => {
  const db = new FakeD1();
  for (const payload of [
    {},
    roomPayload({ campus_id: ' ' }),
    roomPayload({ max_members: 1 }),
    roomPayload({ max_members: 21 }),
    roomPayload({ max_members: 4.5 }),
    roomPayload({ start_at: 'not-a-date' }),
    roomPayload({ distance_km: 0 }),
    roomPayload({ distance_km: '5' }),
    roomPayload({ pace_text: 'x'.repeat(21) }),
    roomPayload({ note: 'x'.repeat(121) }),
  ]) {
    const res = await createRoom(db, payload);
    assert.equal(res.status, 400);
  }

  const badJson = await handleRequest(
    new Request('https://rooms.test/v1/rooms', { method: 'POST', body: '{bad' }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(badJson.status, 400);

  const tooLarge = await handleRequest(
    new Request('https://rooms.test/v1/rooms', {
      method: 'POST',
      body: JSON.stringify(roomPayload({ note: 'x'.repeat(5000) })),
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(tooLarge.status, 413);
  assert.equal(db.rows.length, 0);
});

test('查房：存在返回房间；过期返回 410；不存在 404；非法码 400', async () => {
  const db = new FakeD1();
  const created = await (await createRoom(db)).json();
  const code = created.room.code;

  const found = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${code}`),
    { DB: db },
    new Date('2026-12-17T11:00:00.000Z'),
  );
  assert.equal(found.status, 200);
  const foundBody = await found.json();
  assert.equal(foundBody.room.code, code);
  assert.equal('owner_token_hash' in foundBody.room, false);
  assert.equal('owner_token' in foundBody, false);

  const expired = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${code}`),
    { DB: db },
    new Date('2026-12-18T10:00:00.000Z'),
  );
  assert.equal(expired.status, 410);
  assert.deepEqual(await expired.json(), { error: 'room_expired' });

  const missing = await handleRequest(
    new Request('https://rooms.test/v1/rooms/000000'),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(missing.status, 404);

  const invalid = await handleRequest(
    new Request('https://rooms.test/v1/rooms/abc'),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(invalid.status, 400);
});

test('房主删除：无令牌 401、错令牌 403、正确令牌 204 后查不到', async () => {
  const db = new FakeD1();
  const created = await (await createRoom(db)).json();
  const { code } = created.room;
  const url = `https://rooms.test/v1/rooms/${code}`;

  const noToken = await handleRequest(new Request(url, { method: 'DELETE' }), { DB: db }, BASE_NOW);
  assert.equal(noToken.status, 401);

  const wrong = await handleRequest(
    new Request(url, { method: 'DELETE', headers: { authorization: 'Bearer wrong-token' } }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(wrong.status, 403);
  assert.equal(db.rows.length, 1);

  const ok = await handleRequest(
    new Request(url, {
      method: 'DELETE',
      headers: { authorization: `Bearer ${created.owner_token}` },
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(ok.status, 204);
  assert.equal(db.rows.length, 0);

  const gone = await handleRequest(
    new Request(url, {
      method: 'DELETE',
      headers: { authorization: `Bearer ${created.owner_token}` },
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(gone.status, 404);
});

test('创建房间时顺手清理过期房间，未知路由 404，OPTIONS 204，健康检查 200', async () => {
  const db = new FakeD1();
  db.rows.push({
    id: 'old',
    code: '111111',
    campus_id: 'c',
    spot_id: 's',
    spot_name: 'n',
    start_at: '2026-12-16T00:00:00.000Z',
    distance_km: null,
    pace_text: null,
    max_members: 4,
    note: null,
    owner_token_hash: 'h',
    created_at: '2026-12-16T00:00:00.000Z',
    expires_at: '2026-12-17T00:00:00.000Z',
  });

  const res = await createRoom(db);
  assert.equal(res.status, 201);
  assert.equal(db.rows.some((r) => r.id === 'old'), false);
  assert.equal(db.rows.length, 1);

  const health = await handleRequest(new Request('https://rooms.test/health'), { DB: db }, BASE_NOW);
  assert.equal(health.status, 200);
  assert.deepEqual(await health.json(), { ok: true });

  const notFound = await handleRequest(new Request('https://rooms.test/nope'), { DB: db }, BASE_NOW);
  assert.equal(notFound.status, 404);

  const options = await handleRequest(
    new Request('https://rooms.test/v1/rooms', { method: 'OPTIONS' }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(options.status, 204);
  assert.equal(options.headers.get('access-control-allow-origin'), '*');
});