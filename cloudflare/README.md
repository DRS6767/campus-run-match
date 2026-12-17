# 轻云房间后端（Cloudflare Workers + D1）

校园跑组团匹配软件的跨网络房间 API。只提供「创建房间 / 用 6 位房间码查房 / 房主删除房间」，不存账号、设备 ID、位置、学号、姓名、手机号。

## 接口

| 方法 | 路径 | 说明 |
|---|---|---|
| `POST` | `/v1/rooms` | 创建房间，返回房间信息与只给房主一次的 `owner_token` |
| `GET` | `/v1/rooms/:code` | 按 6 位房间码查房；`404` 不存在，`410` 已过期 |
| `DELETE` | `/v1/rooms/:code` | 房主退出：需 `Authorization: Bearer <owner_token>` |
| `GET` | `/health` | 健康检查 |

创建请求只包含：`campus_id`、`spot_id`、`spot_name`、`start_at`、`max_members`、可选 `distance_km` / `pace_text` / `note`。房间有效期固定 24 小时，由服务端写入 `expires_at`；创建 / 删除 / 查询会自动清掉过期房间。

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

## 接到 Flutter 客户端

```bash
flutter run --dart-define=CLOUD_ROOM_API_BASE=https://你的-worker-地址
# 打 APK 同理：
flutter build apk --release --split-per-abi --dart-define=CLOUD_ROOM_API_BASE=https://你的-worker-地址
```

不传 `CLOUD_ROOM_API_BASE` 时，应用保持纯本地房间（不联网），原有行为不变。配置后：创建房间写入云端；输入房间码会先查本机、再查轻云房间；房主退出会请求云端删除；被查到的跨网络房间为只读详情。

## 本地测试

```bash
node --test cloudflare/worker.test.mjs
```

测试用内存 D1 替身，不需要真的登录 Cloudflare 或联网。

## 上线前建议

- 在 Cloudflare 控制台给 Worker 配 Rate limiting 规则（例如每 IP 每分钟 30 次），缓解匿名滥用。
- 免费层额度足够自用；国内访问 Cloudflare 可能较慢，客户端超时为 6 秒，失败会提示重试并可继续用本地房间。
- 清除本地数据只会清掉本机缓存与房主令牌；云端房间最迟 24 小时后自动清理。