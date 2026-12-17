-- Cloudflare D1 schema · 校园跑轻云房间
-- 只存房间公开信息与房主令牌哈希，不存设备 ID / 账号 / 位置。
CREATE TABLE IF NOT EXISTS rooms (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  campus_id TEXT NOT NULL,
  spot_id TEXT NOT NULL,
  spot_name TEXT NOT NULL,
  start_at TEXT NOT NULL,
  distance_km REAL,
  pace_text TEXT,
  max_members INTEGER NOT NULL CHECK (max_members BETWEEN 2 AND 20),
  note TEXT,
  owner_token_hash TEXT NOT NULL,
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_rooms_expires_at ON rooms (expires_at);

-- 匿名限流计数：key 是「动作 + 时间窗 + IP」的 SHA-256 哈希，不存原始 IP / 设备信息；
-- 时间窗结束后由 Worker 自动清理。
CREATE TABLE IF NOT EXISTS rate_limits (
  key TEXT PRIMARY KEY,
  count INTEGER NOT NULL,
  expires_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_rate_limits_expires_at ON rate_limits (expires_at);

-- 自动匹配池：每个池房间一条范围记录（同校区 + 时间窗 / 距离 / 配速范围重叠 + 未满员即可自动进入）。
-- 只存范围与当前人数，不存设备 ID / 账号；joined_count 至少为 1（房主），随成员退出递减。
CREATE TABLE IF NOT EXISTS match_pools (
  room_code TEXT PRIMARY KEY,
  match_from TEXT NOT NULL,
  match_to TEXT NOT NULL,
  distance_min_km REAL,
  distance_max_km REAL,
  pace_min_s INTEGER,
  pace_max_s INTEGER,
  joined_count INTEGER NOT NULL DEFAULT 1 CHECK (joined_count >= 1),
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_match_pools_created_at ON match_pools (created_at);
CREATE INDEX IF NOT EXISTS idx_match_pools_expires_at ON match_pools (expires_at);

-- 匹配成员令牌哈希：只存 SHA-256(随机 member_token)，用于退出时释放名额；
-- 不关联设备 / 账号 / 位置，房间过期后自动清理。
CREATE TABLE IF NOT EXISTS match_members (
  token_hash TEXT PRIMARY KEY,
  room_code TEXT NOT NULL,
  joined_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_match_members_room_code ON match_members (room_code);
CREATE INDEX IF NOT EXISTS idx_match_members_expires_at ON match_members (expires_at);