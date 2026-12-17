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

  async all() {
    if (
      this.sql.startsWith(
        'SELECT * FROM match_pools WHERE expires_at > ? AND match_to > ? ORDER BY created_at ASC',
      )
    ) {
      const [nowIso, matchTo] = this.args;
      const results = [...this.db.matchPools.values()]
        .filter((p) => p.expires_at > nowIso && p.match_to > matchTo)
        .sort((a, b) => a.created_at.localeCompare(b.created_at))
        .map((p) => ({ ...p }));
      return { results };
    }
    throw new Error(`unexpected all: ${this.sql}`);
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
    if (this.sql.startsWith('SELECT count FROM rate_limits WHERE key = ?')) {
      const row = this.db.rateLimits.get(this.args[0]);
      return row ? { count: row.count } : null;
    }
    if (this.sql.startsWith('SELECT * FROM match_pools WHERE room_code = ?')) {
      const row = this.db.matchPools.get(this.args[0]);
      return row ? { ...row } : null;
    }
    if (this.sql.startsWith('SELECT * FROM match_members WHERE token_hash = ?')) {
      const row = this.db.matchMembers.get(this.args[0]);
      return row ? { ...row } : null;
    }
    throw new Error(`unexpected first: ${this.sql}`);
  }

  async run() {
    if (this.sql.startsWith('DELETE FROM match_members WHERE expires_at <= ?')) {
      let changes = 0;
      for (const [key, row] of this.db.matchMembers) {
        if (row.expires_at <= this.args[0]) {
          this.db.matchMembers.delete(key);
          changes += 1;
        }
      }
      return { meta: { changes } };
    }
    if (this.sql.startsWith('DELETE FROM match_pools WHERE expires_at <= ?')) {
      let changes = 0;
      for (const [key, row] of this.db.matchPools) {
        if (row.expires_at <= this.args[0]) {
          this.db.matchPools.delete(key);
          changes += 1;
        }
      }
      return { meta: { changes } };
    }
    if (this.sql.startsWith('DELETE FROM match_members WHERE room_code = ?')) {
      let changes = 0;
      for (const [key, row] of this.db.matchMembers) {
        if (row.room_code === this.args[0]) {
          this.db.matchMembers.delete(key);
          changes += 1;
        }
      }
      return { meta: { changes } };
    }
    if (this.sql.startsWith('DELETE FROM match_pools WHERE room_code = ?')) {
      const existed = this.db.matchPools.delete(this.args[0]);
      return { meta: { changes: existed ? 1 : 0 } };
    }
    if (this.sql.startsWith('DELETE FROM match_members WHERE token_hash = ?')) {
      const existed = this.db.matchMembers.delete(this.args[0]);
      return { meta: { changes: existed ? 1 : 0 } };
    }
    if (this.sql === 'DELETE FROM rooms WHERE code = ?') {
      const before = this.db.rows.length;
      this.db.rows = this.db.rows.filter((r) => r.code !== this.args[0]);
      return { meta: { changes: before - this.db.rows.length } };
    }
    if (this.sql.startsWith('INSERT INTO match_pools')) {
      const [
        room_code,
        match_from,
        match_to,
        distance_min_km,
        distance_max_km,
        pace_min_s,
        pace_max_s,
        joined_count,
        created_at,
        expires_at,
      ] = this.args;
      if (this.db.matchPools.has(room_code)) {
        throw new Error('UNIQUE constraint failed: match_pools.room_code');
      }
      this.db.matchPools.set(room_code, {
        room_code,
        match_from,
        match_to,
        distance_min_km,
        distance_max_km,
        pace_min_s,
        pace_max_s,
        joined_count,
        created_at,
        expires_at,
      });
      return { meta: { changes: 1 } };
    }
    if (
      this.sql.startsWith(
        'UPDATE match_pools SET joined_count = joined_count + 1 WHERE room_code = ? AND joined_count < (SELECT max_members FROM rooms WHERE code = ?)',
      )
    ) {
      const [roomCode, maxCode] = this.args;
      const pool = this.db.matchPools.get(roomCode);
      const room = this.db.rows.find((r) => r.code === maxCode);
      if (!pool || !room || pool.joined_count >= room.max_members) {
        return { meta: { changes: 0 } };
      }
      pool.joined_count += 1;
      return { meta: { changes: 1 } };
    }
    if (
      this.sql.startsWith(
        'UPDATE match_pools SET joined_count = joined_count - 1 WHERE room_code = ? AND joined_count > 1',
      )
    ) {
      const pool = this.db.matchPools.get(this.args[0]);
      if (!pool || pool.joined_count <= 1) return { meta: { changes: 0 } };
      pool.joined_count -= 1;
      return { meta: { changes: 1 } };
    }
    if (this.sql.startsWith('UPDATE match_pools SET joined_count = ? WHERE room_code = ?')) {
      const [joined_count, room_code] = this.args;
      const pool = this.db.matchPools.get(room_code);
      if (!pool) return { meta: { changes: 0 } };
      pool.joined_count = joined_count;
      return { meta: { changes: 1 } };
    }
    if (
      this.sql.startsWith(
        'UPDATE match_pools SET match_from = ?, match_to = ? WHERE room_code = ?',
      )
    ) {
      const [match_from, match_to, room_code] = this.args;
      const pool = this.db.matchPools.get(room_code);
      if (!pool) return { meta: { changes: 0 } };
      pool.match_from = match_from;
      pool.match_to = match_to;
      return { meta: { changes: 1 } };
    }
    if (this.sql.startsWith('INSERT INTO match_members')) {
      const [token_hash, room_code, joined_at, expires_at] = this.args;
      if (this.db.matchMembers.has(token_hash)) {
        throw new Error('UNIQUE constraint failed: match_members.token_hash');
      }
      this.db.matchMembers.set(token_hash, {
        token_hash,
        room_code,
        joined_at,
        expires_at,
      });
      return { meta: { changes: 1 } };
    }
    if (this.sql.startsWith('DELETE FROM rate_limits WHERE expires_at <= ?')) {
      let changes = 0;
      for (const [key, row] of this.db.rateLimits) {
        if (row.expires_at <= this.args[0]) {
          this.db.rateLimits.delete(key);
          changes += 1;
        }
      }
      return { meta: { changes } };
    }
    if (this.sql.startsWith('INSERT INTO rate_limits')) {
      const [key, expiresAt] = this.args;
      const existing = this.db.rateLimits.get(key);
      if (existing) {
        existing.count += 1;
      } else {
        this.db.rateLimits.set(key, { key, count: 1, expires_at: expiresAt });
      }
      return { meta: { changes: 1 } };
    }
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
    if (this.sql.startsWith('UPDATE rooms SET')) {
      const [
        campus_id,
        spot_id,
        spot_name,
        start_at,
        distance_km,
        pace_text,
        max_members,
        note,
        code,
        owner_token_hash,
      ] = this.args;
      const row = this.db.rows.find(
        (r) => r.code === code && r.owner_token_hash === owner_token_hash,
      );
      if (!row) return { meta: { changes: 0 } };
      Object.assign(row, {
        campus_id,
        spot_id,
        spot_name,
        start_at,
        distance_km,
        pace_text,
        max_members,
        note,
      });
      return { meta: { changes: 1 } };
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
    this.rateLimits = new Map();
    this.matchPools = new Map();
    this.matchMembers = new Map();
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

function matchPayload(overrides = {}) {
  return {
    campus_id: 'gzdx-dxc',
    spot_id: 'gzdx-track',
    spot_name: '田径场',
    time_window_minutes: 60,
    max_members: 4,
    distance_min_km: 3,
    distance_max_km: 5,
    pace_min_s: 300,
    pace_max_s: 390,
    ...overrides,
  };
}

async function postMatch(db, payload = matchPayload(), now = BASE_NOW, env = {}) {
  return handleRequest(
    new Request('https://rooms.test/v1/match', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    }),
    { DB: db, ...env },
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

test('匿名限流：同 IP 创建超过配额返回 429，换 IP 或新时间窗恢复，且不存原始 IP', async () => {
  const db = new FakeD1();
  const env = { DB: db, RATE_LIMIT_CREATE_MAX: 2 };
  const post = (ip, now = BASE_NOW) =>
    handleRequest(
      new Request('https://rooms.test/v1/rooms', {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'cf-connecting-ip': ip,
        },
        body: JSON.stringify(roomPayload()),
      }),
      env,
      now,
    );

  assert.equal((await post('1.2.3.4')).status, 201);
  assert.equal((await post('1.2.3.4')).status, 201);
  const limited = await post('1.2.3.4');
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get('retry-after'), '3600');
  assert.deepEqual(await limited.json(), {
    error: 'rate_limited',
    retry_after_seconds: 3600,
  });

  assert.equal((await post('5.6.7.8')).status, 201);

  const keys = [...db.rateLimits.keys()];
  assert.equal(keys.length, 2);
  assert.ok(keys.every((key) => /^[0-9a-f]{64}$/.test(key)));
  assert.ok(keys.every((key) => !key.includes('1.2.3.4')));

  const nextHour = new Date('2026-12-17T11:00:00.000Z');
  assert.equal((await post('1.2.3.4', nextHour)).status, 201);
  const active = [...db.rateLimits.values()];
  assert.equal(active.length, 1);
  assert.equal(active[0].count, 1);
  assert.equal(active[0].expires_at, '2026-12-17T12:00:00.000Z');
});

test('房主编辑：校验令牌与过期，正确令牌只更新公开字段且不延长有效期、不换令牌', async () => {
  const db = new FakeD1();
  const created = await (await createRoom(db)).json();
  const { code } = created.room;
  const url = `https://rooms.test/v1/rooms/${code}`;
  const put = (payload, token = created.owner_token, now = BASE_NOW) =>
    handleRequest(
      new Request(url, {
        method: 'PUT',
        headers: {
          'content-type': 'application/json',
          ...(token ? { authorization: `Bearer ${token}` } : {}),
        },
        body: JSON.stringify(payload),
      }),
      { DB: db },
      now,
    );

  const changed = roomPayload({
    spot_id: 'gzdx-gym',
    spot_name: '体育馆',
    start_at: '2026-12-17T13:30:00.000Z',
    distance_km: 8.5,
    pace_text: "6'00\"",
    max_members: 6,
    note: '  慢跑  ',
  });

  assert.equal((await put(changed, null)).status, 401);
  assert.equal((await put(changed, 'wrong-token')).status, 403);
  assert.equal((await put(roomPayload({ max_members: 1 }))).status, 400);

  const missingUrl = 'https://rooms.test/v1/rooms/000000';
  const missing = await handleRequest(
    new Request(missingUrl, {
      method: 'PUT',
      headers: { authorization: `Bearer ${created.owner_token}` },
      body: JSON.stringify(changed),
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(missing.status, 404);

  const badCode = await handleRequest(
    new Request('https://rooms.test/v1/rooms/abc', {
      method: 'PUT',
      headers: { authorization: `Bearer ${created.owner_token}` },
      body: JSON.stringify(changed),
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(badCode.status, 400);

  const hashBefore = db.rows[0].owner_token_hash;
  const ok = await put(changed);
  assert.equal(ok.status, 200);
  const body = await ok.json();
  assert.equal(body.room.code, code);
  assert.equal(body.room.id, created.room.id);
  assert.equal(body.room.campus_id, 'gzdx-dxc');
  assert.equal(body.room.spot_id, 'gzdx-gym');
  assert.equal(body.room.spot_name, '体育馆');
  assert.equal(body.room.start_at, '2026-12-17T13:30:00.000Z');
  assert.equal(body.room.distance_km, 8.5);
  assert.equal(body.room.pace_text, "6'00\"");
  assert.equal(body.room.max_members, 6);
  assert.equal(body.room.note, '慢跑');
  assert.equal(body.room.created_at, '2026-12-17T10:00:00.000Z');
  assert.equal(body.room.expires_at, '2026-12-18T10:00:00.000Z');
  assert.equal('owner_token_hash' in body.room, false);
  assert.equal(db.rows.length, 1);
  assert.equal(db.rows[0].owner_token_hash, hashBefore);

  const fetched = await handleRequest(
    new Request(url),
    { DB: db },
    new Date('2026-12-17T11:00:00.000Z'),
  );
  assert.equal(fetched.status, 200);
  assert.equal((await fetched.json()).room.spot_name, '体育馆');

  const expired = await put(changed, created.owner_token, new Date('2026-12-18T10:00:00.000Z'));
  assert.equal(expired.status, 410);
});

test('编辑房间单独限流：超过配额 429 带 Retry-After，查房 / 创建 / 删除不受影响', async () => {
  const db = new FakeD1();
  const env = { DB: db, RATE_LIMIT_UPDATE_MAX: 1 };
  const headers = { 'cf-connecting-ip': '7.7.7.7' };
  const createdRes = await createRoom(db);
  const created = await createdRes.json();
  const url = `https://rooms.test/v1/rooms/${created.room.code}`;
  const put = (ip = '7.7.7.7') =>
    handleRequest(
      new Request(url, {
        method: 'PUT',
        headers: {
          ...headers,
          'cf-connecting-ip': ip,
          'content-type': 'application/json',
          authorization: `Bearer ${created.owner_token}`,
        },
        body: JSON.stringify(roomPayload({ note: '改一下' })),
      }),
      env,
      BASE_NOW,
    );

  assert.equal((await put()).status, 200);
  const limited = await put();
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get('retry-after'), '60');
  assert.deepEqual(await limited.json(), {
    error: 'rate_limited',
    retry_after_seconds: 60,
  });

  const otherIp = await put('6.6.6.6');
  assert.equal(otherIp.status, 200);

  const lookup = await handleRequest(
    new Request(url, { headers }),
    env,
    BASE_NOW,
  );
  assert.equal(lookup.status, 200);

  const createAgain = await createRoom(db);
  assert.equal(createAgain.status, 201);

  const remove = await handleRequest(
    new Request(url, {
      method: 'DELETE',
      headers: { ...headers, authorization: `Bearer ${created.owner_token}` },
    }),
    env,
    BASE_NOW,
  );
  assert.equal(remove.status, 204);
});

test('自动匹配池：第一个创建池房间，第二个人同范围匹配直接进同一间，人数递增', async () => {
  const db = new FakeD1();
  const firstRes = await postMatch(db);
  assert.equal(firstRes.status, 201);
  const first = await firstRes.json();
  assert.equal(first.matched, false);
  assert.equal(first.role, 'owner');
  assert.match(first.room.code, /^\d{6}$/);
  assert.equal(first.room.start_at, '2026-12-17T10:00:00.000Z');
  assert.equal(first.room.match_until, '2026-12-17T11:00:00.000Z');
  assert.equal(first.room.joined_count, 1);
  assert.equal(first.room.match_distance_min_km, 3);
  assert.equal(first.room.match_distance_max_km, 5);
  assert.equal(first.room.match_pace_min_s, 300);
  assert.equal(first.room.match_pace_max_s, 390);
  assert.equal(first.room.expires_at, '2026-12-18T10:00:00.000Z');
  assert.equal(typeof first.owner_token, 'string');
  assert.equal('owner_token' in first.room, false);
  assert.equal('owner_token_hash' in first.room, false);
  assert.equal('host_device_id' in first.room, false);
  assert.equal(db.matchPools.size, 1);

  const joinedRes = await postMatch(
    db,
    matchPayload({ time_window_minutes: 30 }),
    new Date('2026-12-17T10:10:00.000Z'),
  );
  assert.equal(joinedRes.status, 200);
  const joined = await joinedRes.json();
  assert.equal(joined.matched, true);
  assert.equal(joined.role, 'member');
  assert.equal(joined.room.code, first.room.code);
  assert.equal(joined.room.joined_count, 2);
  assert.equal(joined.room.match_until, '2026-12-17T11:00:00.000Z');
  assert.equal(typeof joined.member_token, 'string');
  assert.notEqual(joined.member_token, first.owner_token);
  assert.equal('owner_token' in joined, false);
  assert.equal(db.matchMembers.size, 1);
  const memberRow = [...db.matchMembers.values()][0];
  assert.equal(memberRow.room_code, first.room.code);
  assert.notEqual(memberRow.token_hash, joined.member_token);
  assert.equal(memberRow.token_hash.length, 64);

  const fetched = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${first.room.code}`),
    { DB: db },
    new Date('2026-12-17T10:11:00.000Z'),
  );
  assert.equal(fetched.status, 200);
  const fetchedBody = await fetched.json();
  assert.equal(fetchedBody.room.joined_count, 2);
  assert.equal(fetchedBody.room.match_until, '2026-12-17T11:00:00.000Z');
  assert.equal('member_token' in fetchedBody.room, false);
});

test('匹配范围：校区 / 距离 / 配速 / 时间窗不重合或满员时不进房，自动去重；不限范围可进', async () => {
  // 距离不重合 → 各自建池；重叠则进最早那间。
  {
    const db = new FakeD1();
    const first = await (await postMatch(db)).json();
    const far = await (
      await postMatch(db, matchPayload({ distance_min_km: 6, distance_max_km: 8 }))
    ).json();
    assert.equal(far.matched, false);
    assert.notEqual(far.room.code, first.room.code);
    const overlap = await (
      await postMatch(
        db,
        matchPayload({ distance_min_km: 4, distance_max_km: 6, time_window_minutes: 60 }),
        new Date('2026-12-17T10:05:00.000Z'),
      )
    ).json();
    assert.equal(overlap.matched, true);
    assert.equal(overlap.room.code, first.room.code);
    assert.equal(overlap.room.joined_count, 2);
  }

  // 配速不重合 → 新建；不限距离 / 配速的人能进任意池。
  {
    const db = new FakeD1();
    const first = await (await postMatch(db)).json();
    const slow = await (
      await postMatch(db, matchPayload({ pace_min_s: 400, pace_max_s: 480 }))
    ).json();
    assert.equal(slow.matched, false);
    assert.notEqual(slow.room.code, first.room.code);
    const any = await (
      await postMatch(
        db,
        matchPayload({
          distance_min_km: null,
          distance_max_km: null,
          pace_min_s: null,
          pace_max_s: null,
        }),
        new Date('2026-12-17T10:01:00.000Z'),
      )
    ).json();
    assert.equal(any.matched, true);
    assert.equal(any.room.code, first.room.code);
  }

  // 不同校区不匹配。
  {
    const db = new FakeD1();
    const first = await (await postMatch(db)).json();
    const otherCampus = await (
      await postMatch(db, matchPayload({ campus_id: 'gzdx-lc' }))
    ).json();
    assert.equal(otherCampus.matched, false);
    assert.notEqual(otherCampus.room.code, first.room.code);
  }

  // 时间窗：10:00 建 30 分钟池，10:29 可进，10:31 已过池范围 → 新建。
  {
    const db = new FakeD1();
    const first = await (
      await postMatch(db, matchPayload({ time_window_minutes: 30 }))
    ).json();
    const nearEnd = await (
      await postMatch(
        db,
        matchPayload({ time_window_minutes: 30 }),
        new Date('2026-12-17T10:29:00.000Z'),
      )
    ).json();
    assert.equal(nearEnd.matched, true);
    assert.equal(nearEnd.room.code, first.room.code);
    const afterEnd = await (
      await postMatch(
        db,
        matchPayload({ time_window_minutes: 30 }),
        new Date('2026-12-17T10:31:00.000Z'),
      )
    ).json();
    assert.equal(afterEnd.matched, false);
    assert.notEqual(afterEnd.room.code, first.room.code);
  }

  // 满员：max 2 的房间进满后，第三个人自动新建。
  {
    const db = new FakeD1();
    const first = await (
      await postMatch(db, matchPayload({ max_members: 2 }))
    ).json();
    const second = await (
      await postMatch(
        db,
        matchPayload({ max_members: 2 }),
        new Date('2026-12-17T10:01:00.000Z'),
      )
    ).json();
    assert.equal(second.matched, true);
    assert.equal(second.room.joined_count, 2);
    const third = await (
      await postMatch(
        db,
        matchPayload({ max_members: 2 }),
        new Date('2026-12-17T10:02:00.000Z'),
      )
    ).json();
    assert.equal(third.matched, false);
    assert.notEqual(third.room.code, first.room.code);
  }
});

test('匹配成员退出：只释放名额不删房间；房主删除房间会清理池与成员令牌哈希', async () => {
  const db = new FakeD1();
  const first = await (await postMatch(db, matchPayload({ max_members: 2 }))).json();
  const { code } = first.room;
  const joined = await (
    await postMatch(
      db,
      matchPayload({ max_members: 2 }),
      new Date('2026-12-17T10:05:00.000Z'),
    )
  ).json();
  const url = `https://rooms.test/v1/rooms/${code}/members`;

  const noToken = await handleRequest(
    new Request(url, { method: 'DELETE' }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(noToken.status, 401);
  const wrong = await handleRequest(
    new Request(url, {
      method: 'DELETE',
      headers: { authorization: 'Bearer wrong-token' },
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(wrong.status, 404);

  const ok = await handleRequest(
    new Request(url, {
      method: 'DELETE',
      headers: { authorization: `Bearer ${joined.member_token}` },
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(ok.status, 204);
  assert.equal(db.matchPools.get(code).joined_count, 1);
  assert.equal(db.matchMembers.size, 0);

  const again = await handleRequest(
    new Request(url, {
      method: 'DELETE',
      headers: { authorization: `Bearer ${joined.member_token}` },
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(again.status, 404);

  const fetched = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${code}`),
    { DB: db },
    BASE_NOW,
  );
  assert.equal((await fetched.json()).room.joined_count, 1);

  const rejoined = await (
    await postMatch(
      db,
      matchPayload({ max_members: 2 }),
      new Date('2026-12-17T10:06:00.000Z'),
    )
  ).json();
  assert.equal(rejoined.matched, true);
  assert.equal(rejoined.room.code, code);
  assert.equal(rejoined.room.joined_count, 2);

  const ownerDelete = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${code}`, {
      method: 'DELETE',
      headers: { authorization: `Bearer ${first.owner_token}` },
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(ownerDelete.status, 204);
  assert.equal(db.rows.length, 0);
  assert.equal(db.matchPools.size, 0);
  assert.equal(db.matchMembers.size, 0);
});

test('匹配请求校验与独立限流：非法范围 400，超过配额 429 带 Retry-After，不新建池', async () => {
  const db = new FakeD1();
  for (const payload of [
    {},
    matchPayload({ campus_id: ' ' }),
    matchPayload({ time_window_minutes: 10 }),
    matchPayload({ time_window_minutes: 241 }),
    matchPayload({ time_window_minutes: 60.5 }),
    matchPayload({ max_members: 1 }),
    matchPayload({ distance_min_km: 0 }),
    matchPayload({ distance_min_km: 6, distance_max_km: 5 }),
    matchPayload({ pace_min_s: 100 }),
    matchPayload({ pace_min_s: 500, pace_max_s: 400 }),
    matchPayload({ pace_min_s: 300.5 }),
    matchPayload({ note: 'x'.repeat(121) }),
  ]) {
    const res = await postMatch(db, payload);
    assert.equal(res.status, 400, JSON.stringify(payload));
  }
  assert.equal(db.matchPools.size, 0);

  const limitDb = new FakeD1();
  const env = { RATE_LIMIT_MATCH_MAX: 1 };
  assert.equal(
    (await postMatch(limitDb, matchPayload(), BASE_NOW, env)).status,
    201,
  );
  const limited = await postMatch(limitDb, matchPayload(), BASE_NOW, env);
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get('retry-after'), '60');
  assert.deepEqual(await limited.json(), {
    error: 'rate_limited',
    retry_after_seconds: 60,
  });
  assert.equal(limitDb.matchPools.size, 1);
});

test('房主编辑池房间：同步时间范围并保留池范围与人数', async () => {
  const db = new FakeD1();
  const first = await (await postMatch(db)).json();
  const joined = await (
    await postMatch(db, matchPayload(), new Date('2026-12-17T10:05:00.000Z'))
  ).json();
  assert.equal(joined.room.joined_count, 2);
  const third = await (
    await postMatch(db, matchPayload(), new Date('2026-12-17T10:06:00.000Z'))
  ).json();
  assert.equal(third.room.joined_count, 3);
  const { code } = first.room;
  const res = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${code}`, {
      method: 'PUT',
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${first.owner_token}`,
      },
      body: JSON.stringify(
        roomPayload({
          start_at: '2026-12-17T13:00:00.000Z',
          max_members: 6,
          note: '改到下午',
        }),
      ),
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.room.start_at, '2026-12-17T13:00:00.000Z');
  assert.equal(body.room.match_until, '2026-12-17T14:00:00.000Z');
  assert.equal(body.room.joined_count, 3);
  assert.equal(body.room.match_pace_min_s, 300);
  assert.equal(body.room.max_members, 6);
  assert.equal(db.matchPools.get(code).match_from, '2026-12-17T13:00:00.000Z');
  assert.equal(db.matchPools.get(code).match_to, '2026-12-17T14:00:00.000Z');

  const tooSmall = await handleRequest(
    new Request(`https://rooms.test/v1/rooms/${code}`, {
      method: 'PUT',
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${first.owner_token}`,
      },
      body: JSON.stringify(roomPayload({ max_members: 2 })),
    }),
    { DB: db },
    BASE_NOW,
  );
  assert.equal(tooSmall.status, 400);
  assert.deepEqual(await tooSmall.json(), {
    error: 'max_members_below_joined',
  });
  assert.equal(db.rows.find((row) => row.code === code).max_members, 6);
  assert.equal(db.matchPools.get(code).joined_count, 3);
});

test('查房与删除分别限流且互不影响，429 带 Retry-After', async () => {
  const db = new FakeD1();
  const env = {
    DB: db,
    RATE_LIMIT_LOOKUP_MAX: 2,
    RATE_LIMIT_DELETE_MAX: 1,
  };
  const headers = { 'cf-connecting-ip': '9.9.9.9' };
  const createdRes = await handleRequest(
    new Request('https://rooms.test/v1/rooms', {
      method: 'POST',
      headers: { ...headers, 'content-type': 'application/json' },
      body: JSON.stringify(roomPayload()),
    }),
    env,
    BASE_NOW,
  );
  assert.equal(createdRes.status, 201);
  const { code } = (await createdRes.json()).room;
  const url = `https://rooms.test/v1/rooms/${code}`;

  const getOnce = () =>
    handleRequest(new Request(url, { headers }), env, BASE_NOW);
  assert.equal((await getOnce()).status, 200);
  assert.equal((await getOnce()).status, 200);
  const lookupLimited = await getOnce();
  assert.equal(lookupLimited.status, 429);
  assert.equal(lookupLimited.headers.get('retry-after'), '60');
  assert.deepEqual(await lookupLimited.json(), {
    error: 'rate_limited',
    retry_after_seconds: 60,
  });

  const deleteOnce = () =>
    handleRequest(
      new Request(url, { method: 'DELETE', headers }),
      env,
      BASE_NOW,
    );
  assert.equal((await deleteOnce()).status, 401);
  const deleteLimited = await deleteOnce();
  assert.equal(deleteLimited.status, 429);
  assert.equal(deleteLimited.headers.get('retry-after'), '60');

  const otherIp = await handleRequest(
    new Request(url, { headers: { 'cf-connecting-ip': '8.8.8.8' } }),
    env,
    BASE_NOW,
  );
  assert.equal(otherIp.status, 200);
});