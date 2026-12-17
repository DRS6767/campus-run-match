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

function publicRoom(row) {
  return {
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
  };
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

  await env.DB.prepare('DELETE FROM rooms WHERE expires_at <= ?')
    .bind(nowIso)
    .run();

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

async function getRoom(code, env, now) {
  if (!/^\d{6}$/.test(code)) return errorJson('invalid_room_code', 400);
  const row = await env.DB.prepare('SELECT * FROM rooms WHERE code = ?')
    .bind(code)
    .first();
  if (!row) return errorJson('room_not_found', 404);
  if (new Date(row.expires_at).getTime() <= new Date(now).getTime()) {
    return errorJson('room_expired', 410);
  }
  return json({ room: publicRoom(row) });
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

  return json({
    room: publicRoom({
      ...existing,
      ...room,
      code: existing.code,
      id: existing.id,
      created_at: existing.created_at,
      expires_at: existing.expires_at,
    }),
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
  if (changes > 0) return new Response(null, { status: 204, headers: CORS_HEADERS });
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