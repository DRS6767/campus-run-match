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