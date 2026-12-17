# 轻云房间后端（Cloudflare Workers + D1）

校园跑组团匹配软件的跨网络房间 API。提供「创建房间 / 用 6 位房间码查房 / 房主编辑房间 / 房主删除房间 / 自动匹配池 / 匹配成员退出」，不存账号、设备 ID、位置、学号、姓名、手机号。

## 接口

| 方法 | 路径 | 说明 |
|---|---|---|
| `POST` | `/v1/rooms` | 创建房间，返回房间信息与只给房主一次的 `owner_token` |
| `GET` | `/v1/rooms/:code` | 按 6 位房间码查房；`404` 不存在，`410` 已过期 |
| `PUT` | `/v1/rooms/:code` | 房主编辑公开信息：需 `Authorization: Bearer <owner_token>`，返回 `{room}` |
| `DELETE` | `/v1/rooms/:code` | 房主退出：需 `Authorization: Bearer <owner_token>` |
| `POST` | `/v1/match` | 自动匹配池：同校区且范围兼容就加入最早的未满池房间（200 `{matched:true, role:"member", room, member_token}`），否则新建池房间（201 `{matched:false, role:"owner", room, owner_token}`） |
| `DELETE` | `/v1/rooms/:code/members` | 匹配成员退出：需 `Authorization: Bearer <member_token>`，只释放名额不删房间（204；404 视为已退出） |
| `GET` | `/health` | 健康检查 |

创建与编辑请求只包含：`campus_id`、`spot_id`、`spot_name`、`start_at`、`max_members`、可选 `distance_km` / `pace_text` / `note`。房间有效期固定 24 小时，由服务端写入 `expires_at`；创建 / 删除 / 查询会自动清掉过期房间。编辑只更新集合点、出发时间、距离、配速、人数与备注，不换房间码 / 房主令牌，也不延长原来的 24 小时有效期；`401` 缺令牌、`403` 令牌不对、`404` 不存在、`410` 已过期、`400` 字段非法。

**自动匹配池（M32）**：`POST /v1/match` 请求字段 `campus_id`、`spot_id`、`spot_name`、`time_window_minutes`（15–240）、`max_members`（2–20）、可选 `distance_min_km` / `distance_max_km`（>0 且 ≤200）、`pace_min_s` / `pace_max_s`（120–1800 秒/公里，数值越小越快）、`note`。服务端找同校区、未过期、未满员、`[now, now+time_window]` 与池 `[match_from, match_to]` 有交集、距离与配速范围重叠（null 视为不限）且创建最早的池房间并原子占用名额；没有合适的池则由请求者创建一间（`start_at = match_from = 匹配时刻`，`match_to = 匹配时刻 + time_window`）。池信息存 `match_pools(room_code PRIMARY KEY, match_from, match_to, distance_min_km, distance_max_km, pace_min_s, pace_max_s, joined_count, created_at, expires_at)`；参与者只存 `match_members(token_hash PRIMARY KEY, room_code, joined_at, expires_at)`，其中 `token_hash = SHA-256(member_token)`，**不存原始令牌 / 设备 ID / 账号**。查房会返回 `joined_count`、`match_until`、`match_distance_min_km/max_km`、`match_pace_min_s/max_s`；房主删除房间会一并清理池与成员记录；房主编辑池房间时按原窗口长度平移 `match_from/match_to`。

**匿名限流**（内置在 Worker 里，触发时返回 `429` + `Retry-After` 与 `{ "error": "rate_limited", "retry_after_seconds": N }`）：

- 创建房间：默认每 IP 每小时 20 次
- 按房间码查房：默认每 IP 每分钟 30 次（防 6 位码爆破）
- 房主编辑：默认每 IP 每分钟 30 次
- 房主删除：默认每 IP 每分钟 30 次
- 自动匹配：默认每 IP 每分钟 30 次（非法请求也计数，Worker 先限流再校验字段）
- 匹配成员退出：默认每 IP 每分钟 30 次
- 计数表 `rate_limits` 的 key 是「动作 + 固定时间窗 + IP」的 SHA-256 哈希，**不保存原始 IP / 设备 ID / 账号**；窗口结束即由 Worker 自动清理。
- 需要调整时，在 `wrangler.toml` 的 `[vars]` 或 Cloudflare 控制台设置 `RATE_LIMIT_CREATE_MAX`、`RATE_LIMIT_LOOKUP_MAX`、`RATE_LIMIT_UPDATE_MAX`、`RATE_LIMIT_DELETE_MAX`、`RATE_LIMIT_MATCH_MAX`、`RATE_LIMIT_LEAVE_MAX`（正整数）。

## 部署（需要你自己的 Cloudflare 账号）

```bash
cd cloudflare
npx wrangler login
npx wrangler d1 create campus-run-rooms
# 把输出的 database_id 填进 wrangler.toml 的 [[d1_databases]]
npx wrangler d1 execute campus-run-rooms --file schema.sql --remote
npx wrangler deploy
```

部署完成后会得到形如 `https://campus-run-cloud-rooms.<subdomain>.workers.dev` 的地址。

从旧版本（M29）升级时，`schema.sql` 新增了 `rate_limits` 表：重新执行一次 `npx wrangler d1 execute campus-run-rooms --file schema.sql --remote`（全部是 `IF NOT EXISTS`，可重复执行）再 `npx wrangler deploy`。M31 的房主编辑接口不新增数据表，线上 Worker 只需重新 `npx wrangler deploy`。**M32 新增 `match_pools` 与 `match_members` 表**：升级线上环境需要重新执行一次 `npx wrangler d1 execute campus-run-rooms --file schema.sql --remote` 再 `npx wrangler deploy`。

## 接到 Flutter 客户端

```bash
flutter run --dart-define=CLOUD_ROOM_API_BASE=https://你的-worker-地址
# 打 APK 同理：
flutter build apk --release --split-per-abi --dart-define=CLOUD_ROOM_API_BASE=https://你的-worker-地址
```

不传 `CLOUD_ROOM_API_BASE` 时，应用保持纯本地房间（不联网），原有行为不变；此时点校区主页「快速匹配」只弹说明对话框。配置后：创建房间写入云端；输入房间码会先查本机、再查轻云房间；房主可在房间详情页编辑公开信息（请求云端更新并刷新本机缓存）；房主退出会请求云端删除；被查到的跨网络房间为只读详情；「快速匹配」选集合点 / 时间窗 / 距离 / 配速 / 人数上限后直接进入池房间详情（无需房间码），匹配成员只读、退出只释放名额。

## 本地测试

```bash
node --test cloudflare/worker.test.mjs
```

测试用内存 D1 替身，不需要真的登录 Cloudflare 或联网。

## 上线前建议

- 内置匿名限流默认值适合自用；如果公开宣传导致流量变大，可在 Cloudflare 控制台再加一层 WAF / Rate limiting 规则。
- 免费层额度足够自用；国内访问 Cloudflare 可能较慢，客户端超时为 6 秒，触发 429 时客户端提示「操作太频繁，请稍后再试」，失败不影响本地房间。
- 清除本地数据只会清掉本机缓存与房主令牌；云端房间最迟 24 小时后自动清理。