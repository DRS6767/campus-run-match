// 校园跑轻云房间 API · Cloudflare Worker + D1
// 只存房间公开信息与房主令牌哈希；不存任何设备 ID、账号、位置或姓名。

const ROOM_TTL_MS = 24 * 60 * 60 * 1000;
const MAX_BODY_BYTES = 4096;
const CODE_ATTEMPTS = 20;

const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'access-control-allow-headers': 'Content-Type, Authorization',
};

function json(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

function errorJson(code, status) {
  return json({ error: code }, status);
}

// 匿名限流：按动作 + 固定时间窗 + IP 哈希计数，不落原始 IP，窗口结束即清理。
// 生产默认值可用 wrangler.toml [vars] 或 env 覆盖（RATE_LIMIT_CREATE_MAX 等）。
const RATE_LIMIT_DEFAULTS = {
  create: { max: 20, windowMs: 60 * 60 * 1000 },
  lookup: { max: 30, windowMs: 60 * 1000 },
  update: { max: 30, windowMs: 60 * 1000 },
  remove: { max: 30, windowMs: 60 * 1000 },
  match: { max: 30, windowMs: 60 * 1000 },
  leave: { max: 30, windowMs: 60 * 1000 },
};

function positiveInt(value, fallback) {
  const parsed = Number(value);
  return Number.isInteger(parsed) && parsed > 0 ? parsed : fallback;
}

export function rateLimitsFor(env) {
  return {
    create: {
      max: positiveInt(env?.RATE_LIMIT_CREATE_MAX, RATE_LIMIT_DEFAULTS.create.max),
      windowMs: RATE_LIMIT_DEFAULTS.create.windowMs,
    },
    lookup: {
      max: positiveInt(env?.RATE_LIMIT_LOOKUP_MAX, RATE_LIMIT_DEFAULTS.lookup.max),
      windowMs: RATE_LIMIT_DEFAULTS.lookup.windowMs,
    },
    update: {
      max: positiveInt(env?.RATE_LIMIT_UPDATE_MAX, RATE_LIMIT_DEFAULTS.update.max),
      windowMs: RATE_LIMIT_DEFAULTS.update.windowMs,
    },
    remove: {
      max: positiveInt(env?.RATE_LIMIT_DELETE_MAX, RATE_LIMIT_DEFAULTS.remove.max),
      windowMs: RATE_LIMIT_DEFAULTS.remove.windowMs,
    },
    match: {
      max: positiveInt(env?.RATE_LIMIT_MATCH_MAX, RATE_LIMIT_DEFAULTS.match.max),
      windowMs: RATE_LIMIT_DEFAULTS.match.windowMs,
    },
    leave: {
      max: positiveInt(env?.RATE_LIMIT_LEAVE_MAX, RATE_LIMIT_DEFAULTS.leave.max),
      windowMs: RATE_LIMIT_DEFAULTS.leave.windowMs,
    },
  };
}

async function checkRateLimit(request, env, action, now) {
  const config = rateLimitsFor(env)[action];
  const nowMs = new Date(now).getTime();
  const windowStartMs = Math.floor(nowMs / config.windowMs) * config.windowMs;
  const windowEndMs = windowStartMs + config.windowMs;
  const rawIp = (request.headers.get('cf-connecting-ip') ?? '').trim();
  const key = await sha256Hex(
    `rate:v1:${action}:${windowStartMs}:${rawIp || 'unknown'}`,
  );
  const nowIso = new Date(nowMs).toISOString();
  const expiresIso = new Date(windowEndMs).toISOString();

  await env.DB.prepare('DELETE FROM rate_limits WHERE expires_at <= ?')
    .bind(nowIso)
    .run();
  await env.DB.prepare(
    `INSERT INTO rate_limits (key, count, expires_at) VALUES (?, 1, ?)
     ON CONFLICT(key) DO UPDATE SET count = rate_limits.count + 1`,
  )
    .bind(key, expiresIso)
    .run();
  const row = await env.DB.prepare('SELECT count FROM rate_limits WHERE key = ?')
    .bind(key)
    .first();
  const count = row?.count ?? 1;
  if (count > config.max) {
    return {
      allowed: false,
      retryAfter: Math.max(1, Math.ceil((windowEndMs - nowMs) / 1000)),
    };
  }
  return { allowed: true, retryAfter: 0 };
}

function rateLimitedResponse(retryAfter) {
  return json(
    { error: 'rate_limited', retry_after_seconds: retryAfter },
    429,
    { 'retry-after': String(retryAfter) },
  );
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function trimmedString(value, { min = 1, max }) {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  if (trimmed.length < min || trimmed.length > max) return null;
  return trimmed;
}

function optionalString(value, max) {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'string') return undefined;
  const trimmed = value.trim();
  if (trimmed.length === 0) return null;
  if (trimmed.length > max) return undefined;
  return trimmed;
}

function parseIsoDate(value) {
  if (typeof value !== 'string') return null;
  const time = new Date(value);
  if (Number.isNaN(time.getTime())) return null;
  return time.toISOString();
}

/** 校验创建房间请求；返回 { room } 或 { error }。不接收任何设备 / 个人身份字段。 */
export function validateCreateRoom(body) {
  if (!isPlainObject(body)) return { error: 'invalid_json' };
  const campusId = trimmedString(body.campus_id, { max: 64 });
  if (!campusId) return { error: 'invalid_campus_id' };
  const spotId = trimmedString(body.spot_id, { max: 64 });
  if (!spotId) return { error: 'invalid_spot_id' };
  const spotName = trimmedString(body.spot_name, { max: 80 });
  if (!spotName) return { error: 'invalid_spot_name' };

  const startAt = parseIsoDate(body.start_at);
  if (!startAt) return { error: 'invalid_start_at' };

  const maxMembers = body.max_members;
  if (!Number.isInteger(maxMembers) || maxMembers < 2 || maxMembers > 20) {
    return { error: 'invalid_max_members' };
  }

  let distanceKm = null;
  if (body.distance_km !== undefined && body.distance_km !== null) {
    if (
      typeof body.distance_km !== 'number' ||
      !Number.isFinite(body.distance_km) ||
      body.distance_km <= 0 ||
      body.distance_km > 200
    ) {
      return { error: 'invalid_distance_km' };
    }
    distanceKm = body.distance_km;
  }

  const paceText = optionalString(body.pace_text, 20);
  if (paceText === undefined) return { error: 'invalid_pace_text' };
  const note = optionalString(body.note, 120);
  if (note === undefined) return { error: 'invalid_note' };

  return {
    room: {
      campus_id: campusId,
      spot_id: spotId,
      spot_name: spotName,
      start_at: startAt,
      distance_km: distanceKm,
      pace_text: paceText,
      max_members: maxMembers,
      note,
    },
  };
}

/** 校验自动匹配池请求；范围字段可省略（表示不限），不代表设备 / 个人身份。 */
export function validateMatchRequest(body) {
  if (!isPlainObject(body)) return { error: 'invalid_json' };
  const campusId = trimmedString(body.campus_id, { max: 64 });
  if (!campusId) return { error: 'invalid_campus_id' };
  const spotId = trimmedString(body.spot_id, { max: 64 });
  if (!spotId) return { error: 'invalid_spot_id' };
  const spotName = trimmedString(body.spot_name, { max: 80 });
  if (!spotName) return { error: 'invalid_spot_name' };

  const timeWindow = body.time_window_minutes;
  if (!Number.isInteger(timeWindow) || timeWindow < 15 || timeWindow > 240) {
    return { error: 'invalid_time_window' };
  }
  const maxMembers = body.max_members;
  if (!Number.isInteger(maxMembers) || maxMembers < 2 || maxMembers > 20) {
    return { error: 'invalid_max_members' };
  }

  function optionalDistance(value) {
    if (value === undefined || value === null) return { ok: true, value: null };
    if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0 || value > 200) {
      return { ok: false };
    }
    return { ok: true, value };
  }
  function optionalPace(value) {
    if (value === undefined || value === null) return { ok: true, value: null };
    if (!Number.isInteger(value) || value < 120 || value > 1800) {
      return { ok: false };
    }
    return { ok: true, value };
  }

  const dMin = optionalDistance(body.distance_min_km);
  const dMax = optionalDistance(body.distance_max_km);
  if (!dMin.ok || !dMax.ok) return { error: 'invalid_distance_range' };
  if (dMin.value !== null && dMax.value !== null && dMin.value > dMax.value) {
    return { error: 'invalid_distance_range' };
  }
  const pMin = optionalPace(body.pace_min_s);
  const pMax = optionalPace(body.pace_max_s);
  if (!pMin.ok || !pMax.ok) return { error: 'invalid_pace_range' };
  if (pMin.value !== null && pMax.value !== null && pMin.value > pMax.value) {
    return { error: 'invalid_pace_range' };
  }
  const note = optionalString(body.note, 120);
  if (note === undefined) return { error: 'invalid_note' };

  return {
    criteria: {
      campus_id: campusId,
      spot_id: spotId,
      spot_name: spotName,
      time_window_minutes: timeWindow,
      distance_min_km: dMin.value,
      distance_max_km: dMax.value,
      pace_min_s: pMin.value,
      pace_max_s: pMax.value,
      max_members: maxMembers,
      note,
    },
  };
}

function rangesOverlap(aMin, aMax, bMin, bMax) {
  const aLow = aMin ?? -Infinity;
  const aHigh = aMax ?? Infinity;
  const bLow = bMin ?? -Infinity;
  const bHigh = bMax ?? Infinity;
  return aLow <= bHigh && bLow <= aHigh;
}

async function cleanupExpired(env, nowIso) {
  await env.DB.prepare('DELETE FROM match_members WHERE expires_at <= ?')
    .bind(nowIso)
    .run();
  await env.DB.prepare('DELETE FROM match_pools WHERE expires_at <= ?')
    .bind(nowIso)
    .run();
  await env.DB.prepare('DELETE FROM rooms WHERE expires_at <= ?')
    .bind(nowIso)
    .run();
}

export function generateRoomCode() {
  const digits = [];
  const buffer = new Uint8Array(1);
  while (digits.length < 6) {
    crypto.getRandomValues(buffer);
    if (buffer[0] < 250) digits.push(String(buffer[0] % 10));
  }
  return digits.join('');
}

async function sha256Hex(text) {
  const data = new TextEncoder().encode(text);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

function publicRoom(row, pool = null) {
  const room = {
    id: row.id,
    code: row.code,
    campus_id: row.campus_id,
    spot_id: row.spot_id,
    spot_name: row.spot_name,
    start_at: row.start_at,
    distance_km: row.distance_km ?? null,
    pace_text: row.pace_text ?? null,
    max_members: row.max_members,
    note: row.note ?? null,
    created_at: row.created_at,
    expires_at: row.expires_at,
    joined_count: pool?.joined_count ?? row.joined_count ?? 1,
  };
  if (pool) {
    room.match_until = pool.match_to;
    room.match_distance_min_km = pool.distance_min_km ?? null;
    room.match_distance_max_km = pool.distance_max_km ?? null;
    room.match_pace_min_s = pool.pace_min_s ?? null;
    room.match_pace_max_s = pool.pace_max_s ?? null;
  }
  return room;
}

async function readJsonBody(request) {
  const text = await request.text();
  if (text.length > MAX_BODY_BYTES) return { tooLarge: true };
  try {
    return { value: JSON.parse(text) };
  } catch {
    return { invalid: true };
  }
}

async function createRoom(request, env, now) {
  const parsed = await readJsonBody(request);
  if (parsed.tooLarge) return errorJson('payload_too_large', 413);
  if (parsed.invalid) return errorJson('invalid_json', 400);
  const validated = validateCreateRoom(parsed.value);
  if (validated.error) return errorJson(validated.error, 400);

  const nowDate = new Date(now);
  const nowIso = nowDate.toISOString();
  const expiresAt = new Date(nowDate.getTime() + ROOM_TTL_MS).toISOString();
  const ownerToken = crypto.randomUUID();
  const ownerTokenHash = await sha256Hex(ownerToken);
  const id = crypto.randomUUID();

  await cleanupExpired(env, nowIso);

  let code = null;
  for (let attempt = 0; attempt < CODE_ATTEMPTS; attempt += 1) {
    const candidate = generateRoomCode();
    const existing = await env.DB.prepare('SELECT id FROM rooms WHERE code = ?')
      .bind(candidate)
      .first();
    if (existing) continue;
    try {
      await env.DB.prepare(
        `INSERT INTO rooms (
          id, code, campus_id, spot_id, spot_name, start_at,
          distance_km, pace_text, max_members, note,
          owner_token_hash, created_at, expires_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
        .bind(
          id,
          candidate,
          validated.room.campus_id,
          validated.room.spot_id,
          validated.room.spot_name,
          validated.room.start_at,
          validated.room.distance_km,
          validated.room.pace_text,
          validated.room.max_members,
          validated.room.note,
          ownerTokenHash,
          nowIso,
          expiresAt,
        )
        .run();
      code = candidate;
      break;
    } catch (error) {
      // 极少数并发撞码：唯一索引冲突时继续换码。
      if (attempt === CODE_ATTEMPTS - 1) throw error;
    }
  }
  if (!code) return errorJson('code_generation_failed', 503);

  const row = {
    id,
    code,
    ...validated.room,
    created_at: nowIso,
    expires_at: expiresAt,
  };
  return json({ room: publicRoom(row), owner_token: ownerToken }, 201);
}

async function createPoolRoom(env, criteria, nowDate, matchFrom, matchTo) {
  const nowIso = nowDate.toISOString();
  const expiresAt = new Date(nowDate.getTime() + ROOM_TTL_MS).toISOString();
  const ownerToken = crypto.randomUUID();
  const ownerTokenHash = await sha256Hex(ownerToken);
  const id = crypto.randomUUID();
  const row = {
    id,
    code: null,
    campus_id: criteria.campus_id,
    spot_id: criteria.spot_id,
    spot_name: criteria.spot_name,
    start_at: matchFrom,
    distance_km: null,
    pace_text: null,
    max_members: criteria.max_members,
    note: criteria.note,
    created_at: nowIso,
    expires_at: expiresAt,
  };

  let code = null;
  for (let attempt = 0; attempt < CODE_ATTEMPTS; attempt += 1) {
    const candidate = generateRoomCode();
    const existing = await env.DB.prepare('SELECT id FROM rooms WHERE code = ?')
      .bind(candidate)
      .first();
    if (existing) continue;
    try {
      await env.DB.prepare(
        `INSERT INTO rooms (
          id, code, campus_id, spot_id, spot_name, start_at,
          distance_km, pace_text, max_members, note,
          owner_token_hash, created_at, expires_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
        .bind(
          id,
          candidate,
          row.campus_id,
          row.spot_id,
          row.spot_name,
          row.start_at,
          null,
          null,
          row.max_members,
          row.note,
          ownerTokenHash,
          nowIso,
          expiresAt,
        )
        .run();
      code = candidate;
      break;
    } catch (error) {
      if (attempt === CODE_ATTEMPTS - 1) throw error;
    }
  }
  if (!code) return null;
  row.code = code;

  const pool = {
    room_code: code,
    match_from: matchFrom,
    match_to: matchTo,
    distance_min_km: criteria.distance_min_km,
    distance_max_km: criteria.distance_max_km,
    pace_min_s: criteria.pace_min_s,
    pace_max_s: criteria.pace_max_s,
    joined_count: 1,
    created_at: nowIso,
    expires_at: expiresAt,
  };
  try {
    await env.DB.prepare(
      `INSERT INTO match_pools (
        room_code, match_from, match_to,
        distance_min_km, distance_max_km, pace_min_s, pace_max_s,
        joined_count, created_at, expires_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
      .bind(
        pool.room_code,
        pool.match_from,
        pool.match_to,
        pool.distance_min_km,
        pool.distance_max_km,
        pool.pace_min_s,
        pool.pace_max_s,
        pool.joined_count,
        pool.created_at,
        pool.expires_at,
      )
      .run();
  } catch (error) {
    await env.DB.prepare('DELETE FROM rooms WHERE code = ?').bind(code).run();
    throw error;
  }
  return { room: publicRoom(row, pool), ownerToken };
}

// 自动匹配池（游戏式）：第一个没有合适房间的人创建池房间；
// 后来的人只提交自己的范围，由服务端按同校区 + 时间窗 / 距离 / 配速范围重叠 + 未满员自动安排进最早的房间。
async function matchRoom(request, env, now) {
  const parsed = await readJsonBody(request);
  if (parsed.tooLarge) return errorJson('payload_too_large', 413);
  if (parsed.invalid) return errorJson('invalid_json', 400);
  const validated = validateMatchRequest(parsed.value);
  if (validated.error) return errorJson(validated.error, 400);

  const criteria = validated.criteria;
  const nowDate = new Date(now);
  const nowMs = nowDate.getTime();
  const nowIso = nowDate.toISOString();
  const matchFrom = nowIso;
  const matchTo = new Date(
    nowMs + criteria.time_window_minutes * 60 * 1000,
  ).toISOString();
  await cleanupExpired(env, nowIso);

  const poolResult = await env.DB.prepare(
    `SELECT * FROM match_pools
     WHERE expires_at > ? AND match_to > ?
     ORDER BY created_at ASC`,
  )
    .bind(nowIso, nowIso)
    .all();
  const pools = poolResult?.results ?? [];

  for (const pool of pools) {
    if (new Date(pool.match_from).getTime() >= new Date(matchTo).getTime()) {
      continue;
    }
    if (new Date(pool.match_to).getTime() <= nowMs) continue;
    const room = await env.DB.prepare('SELECT * FROM rooms WHERE code = ?')
      .bind(pool.room_code)
      .first();
    if (!room) continue;
    if (room.campus_id !== criteria.campus_id) continue;
    if (new Date(room.expires_at).getTime() <= nowMs) continue;
    if ((pool.joined_count ?? 1) >= room.max_members) continue;
    if (
      !rangesOverlap(
        pool.distance_min_km,
        pool.distance_max_km,
        criteria.distance_min_km,
        criteria.distance_max_km,
      )
    ) {
      continue;
    }
    if (
      !rangesOverlap(
        pool.pace_min_s,
        pool.pace_max_s,
        criteria.pace_min_s,
        criteria.pace_max_s,
      )
    ) {
      continue;
    }

    // 原子占位：只有未满员时才 +1，避免并发超员。
    const updated = await env.DB.prepare(
      `UPDATE match_pools SET joined_count = joined_count + 1
       WHERE room_code = ? AND joined_count < (SELECT max_members FROM rooms WHERE code = ?)`,
    )
      .bind(room.code, room.code)
      .run();
    if ((updated?.meta?.changes ?? 0) !== 1) continue;

    const memberToken = crypto.randomUUID();
    const memberTokenHash = await sha256Hex(memberToken);
    try {
      await env.DB.prepare(
        `INSERT INTO match_members (token_hash, room_code, joined_at, expires_at)
         VALUES (?, ?, ?, ?)`,
      )
        .bind(memberTokenHash, room.code, nowIso, room.expires_at)
        .run();
    } catch {
      await env.DB.prepare(
        `UPDATE match_pools SET joined_count = joined_count - 1
         WHERE room_code = ? AND joined_count > 1`,
      )
        .bind(room.code)
        .run();
      continue;
    }
    const nextPool = {
      ...pool,
      joined_count: (pool.joined_count ?? 1) + 1,
    };
    return json({
      matched: true,
      role: 'member',
      room: publicRoom(room, nextPool),
      member_token: memberToken,
    });
  }

  const created = await createPoolRoom(
    env,
    criteria,
    nowDate,
    matchFrom,
    matchTo,
  );
  if (!created) return errorJson('code_generation_failed', 503);
  return json(
    {
      matched: false,
      role: 'owner',
      room: created.room,
      owner_token: created.ownerToken,
    },
    201,
  );
}

// 匹配成员退出：只释放自己的名额，不删除房间；令牌只存哈希。
async function leaveMember(request, code, env) {
  if (!/^\d{6}$/.test(code)) return errorJson('invalid_room_code', 400);
  const authorization = request.headers.get('authorization') ?? '';
  const match = /^Bearer\s+(.+)$/i.exec(authorization.trim());
  if (!match) return errorJson('missing_member_token', 401);
  const tokenHash = await sha256Hex(match[1].trim());
  const member = await env.DB.prepare(
    'SELECT * FROM match_members WHERE token_hash = ?',
  )
    .bind(tokenHash)
    .first();
  if (!member || member.room_code !== code) {
    return errorJson('member_not_found', 404);
  }
  await env.DB.prepare('DELETE FROM match_members WHERE token_hash = ?')
    .bind(tokenHash)
    .run();
  const pool = await env.DB.prepare(
    'SELECT * FROM match_pools WHERE room_code = ?',
  )
    .bind(code)
    .first();
  if (pool) {
    const nextCount = Math.max(1, (pool.joined_count ?? 1) - 1);
    await env.DB.prepare(
      'UPDATE match_pools SET joined_count = ? WHERE room_code = ?',
    )
      .bind(nextCount, code)
      .run();
  }
  return new Response(null, { status: 204, headers: CORS_HEADERS });
}

async function getRoom(code, env, now) {
  if (!/^\d{6}$/.test(code)) return errorJson('invalid_room_code', 400);
  const row = await env.DB.prepare('SELECT * FROM rooms WHERE code = ?')
    .bind(code)
    .first();
  if (!row) return errorJson('room_not_found', 404);
  if (new Date(row.expires_at).getTime() <= new Date(now).getTime()) {
    return errorJson('room_expired', 410);
  }
  const pool = await env.DB.prepare(
    'SELECT * FROM match_pools WHERE room_code = ?',
  )
    .bind(code)
    .first();
  return json({ room: publicRoom(row, pool) });
}

// 房主编辑公开信息：只改集合点 / 出发时间 / 距离 / 配速 / 人数 / 备注，
// 不改 id、房间码、创建时间、过期时间与房主令牌，也不延长 24 小时有效期。
async function updateRoom(request, code, env, now) {
  if (!/^\d{6}$/.test(code)) return errorJson('invalid_room_code', 400);
  const authorization = request.headers.get('authorization') ?? '';
  const match = /^Bearer\s+(.+)$/i.exec(authorization.trim());
  if (!match) return errorJson('missing_owner_token', 401);
  const tokenHash = await sha256Hex(match[1].trim());

  const existing = await env.DB.prepare('SELECT * FROM rooms WHERE code = ?')
    .bind(code)
    .first();
  if (!existing) return errorJson('room_not_found', 404);
  if (existing.owner_token_hash !== tokenHash) {
    return errorJson('forbidden', 403);
  }
  if (new Date(existing.expires_at).getTime() <= new Date(now).getTime()) {
    return errorJson('room_expired', 410);
  }

  const parsed = await readJsonBody(request);
  if (parsed.tooLarge) return errorJson('payload_too_large', 413);
  if (parsed.invalid) return errorJson('invalid_json', 400);
  const validated = validateCreateRoom(parsed.value);
  if (validated.error) return errorJson(validated.error, 400);

  const room = validated.room;
  const pool = await env.DB.prepare(
    'SELECT * FROM match_pools WHERE room_code = ?',
  )
    .bind(code)
    .first();
  if (pool && room.max_members < (pool.joined_count ?? 1)) {
    return errorJson('max_members_below_joined', 400);
  }
  const result = await env.DB.prepare(
    `UPDATE rooms SET
      campus_id = ?, spot_id = ?, spot_name = ?, start_at = ?,
      distance_km = ?, pace_text = ?, max_members = ?, note = ?
     WHERE code = ? AND owner_token_hash = ?`,
  )
    .bind(
      room.campus_id,
      room.spot_id,
      room.spot_name,
      room.start_at,
      room.distance_km,
      room.pace_text,
      room.max_members,
      room.note,
      code,
      tokenHash,
    )
    .run();
  if ((result?.meta?.changes ?? 0) === 0) return errorJson('room_not_found', 404);

  let nextPool = pool;
  if (pool) {
    const duration =
      new Date(pool.match_to).getTime() - new Date(pool.match_from).getTime();
    const nextFrom = room.start_at;
    const nextTo = new Date(
      new Date(nextFrom).getTime() + Math.max(0, duration),
    ).toISOString();
    await env.DB.prepare(
      'UPDATE match_pools SET match_from = ?, match_to = ? WHERE room_code = ?',
    )
      .bind(nextFrom, nextTo, code)
      .run();
    nextPool = { ...pool, match_from: nextFrom, match_to: nextTo };
  }

  return json({
    room: publicRoom(
      {
        ...existing,
        ...room,
        code: existing.code,
        id: existing.id,
        created_at: existing.created_at,
        expires_at: existing.expires_at,
      },
      nextPool,
    ),
  });
}

async function deleteRoom(request, code, env) {
  if (!/^\d{6}$/.test(code)) return errorJson('invalid_room_code', 400);
  const authorization = request.headers.get('authorization') ?? '';
  const match = /^Bearer\s+(.+)$/i.exec(authorization.trim());
  if (!match) return errorJson('missing_owner_token', 401);
  const tokenHash = await sha256Hex(match[1].trim());
  const result = await env.DB.prepare(
    'DELETE FROM rooms WHERE code = ? AND owner_token_hash = ?',
  )
    .bind(code, tokenHash)
    .run();
  const changes = result?.meta?.changes ?? 0;
  if (changes > 0) {
    await env.DB.prepare('DELETE FROM match_members WHERE room_code = ?')
      .bind(code)
      .run();
    await env.DB.prepare('DELETE FROM match_pools WHERE room_code = ?')
      .bind(code)
      .run();
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  const existing = await env.DB.prepare('SELECT id FROM rooms WHERE code = ?')
    .bind(code)
    .first();
  if (!existing) return errorJson('room_not_found', 404);
  return errorJson('forbidden', 403);
}

export async function handleRequest(request, env, now = new Date()) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '');

  if (request.method === 'GET' && (path === '/health' || path === '/v1/health')) {
    return json({ ok: true });
  }
  if (path === '/v1/rooms' && request.method === 'POST') {
    const limit = await checkRateLimit(request, env, 'create', now);
    if (!limit.allowed) return rateLimitedResponse(limit.retryAfter);
    return createRoom(request, env, now);
  }
  if (path === '/v1/match' && request.method === 'POST') {
    const limit = await checkRateLimit(request, env, 'match', now);
    if (!limit.allowed) return rateLimitedResponse(limit.retryAfter);
    return matchRoom(request, env, now);
  }
  const memberMatch = /^\/v1\/rooms\/([^/]+)\/members$/.exec(path);
  if (memberMatch && request.method === 'DELETE') {
    const limit = await checkRateLimit(request, env, 'leave', now);
    if (!limit.allowed) return rateLimitedResponse(limit.retryAfter);
    return leaveMember(request, decodeURIComponent(memberMatch[1]), env);
  }
  const roomMatch = /^\/v1\/rooms\/([^/]+)$/.exec(path);
  if (roomMatch) {
    const code = decodeURIComponent(roomMatch[1]);
    if (request.method === 'GET') {
      const limit = await checkRateLimit(request, env, 'lookup', now);
      if (!limit.allowed) return rateLimitedResponse(limit.retryAfter);
      return getRoom(code, env, now);
    }
    if (request.method === 'PUT') {
      const limit = await checkRateLimit(request, env, 'update', now);
      if (!limit.allowed) return rateLimitedResponse(limit.retryAfter);
      return updateRoom(request, code, env, now);
    }
    if (request.method === 'DELETE') {
      const limit = await checkRateLimit(request, env, 'remove', now);
      if (!limit.allowed) return rateLimitedResponse(limit.retryAfter);
      return deleteRoom(request, code, env);
    }
    return errorJson('method_not_allowed', 405);
  }
  return errorJson('not_found', 404);
}

export default {
  async fetch(request, env) {
    try {
      return await handleRequest(request, env);
    } catch (error) {
      console.error('cloud room worker error', error);
      return errorJson('internal_error', 500);
    }
  },
};