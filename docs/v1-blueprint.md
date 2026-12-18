# v1 设计蓝图 · 校园跑组团匹配软件

> 状态：M102 实现说明（2026-12-18）· 纯本地局域网 UDP + 蓝牙 BLE，无云端 / 服务器

一句话定位：**校园跑步约伴 App**——定位给出「学校 + 校区」候选，由用户确认或修正后进入该校区匹配池，再通过房间码 / 局域网（同一 Wi-Fi） / 蓝牙 BLE 附近房间一键加入 / 二维码约跑。开源、自用、无账号、无商业化、不碰任何校园跑成绩。**纯本地离线可用，不依赖云端服务（原 Cloudflare 轻云方案已于 M45 废弃移除）。**

---

## 1. 需求复述 + 风险清单

### 1.1 需求复述

- **核心闭环**：获取定位 → 附近「学校 + 校区」候选 → 用户确认或修正 → 进入对应校区匹配池 → 房间码 / 局域网 UDP / 蓝牙 BLE / 二维码约跑（纯本地，不依赖云）。
- **最小单位是「学校 + 校区」**（如「广州大学 · 大学城校区」），不是学校名。
- **自动识别只负责猜候选**，永远不替用户拍板；大学城、相邻学校挨在一起时，相邻校区全部列出、带距离、让用户选。
- **用户手动选择权重最高**，本地记住，下次优先。
- 必须有纠错入口；定位漂移时可手动覆盖；**不反复弹确认**。
- Wi-Fi、蓝牙、基站只做弱辅助，不做强判定。
- 第一版不做账号、不做重社交。
- 红线 7 条已写进 README。

### 1.2 先说清楚：不现实的点

1. **iOS 锁屏 / 后台「附近找人」不现实。** iOS 后台扫描 BLE 必须预先指定 service UUID，外设后台广播会被系统裁剪；锁屏后不能指望它长期找人。Android 12+ 蓝牙还要 BLUETOOTH_SCAN / ADVERTISE / CONNECT 新权限。→ 只做前台近场。
2. **国内坐标系是个隐藏大坑。** OSM 是 WGS-84；国内 iOS 定位普遍返回 GCJ-02，Android 原生 GPS 多为 WGS-84（各 ROM 可能不同）。不处理会整体偏 300–600 m，比「隔壁学校误判」还严重。→ 全链路统一存 WGS-84，入口按来源转换，并在真机实测两平台。
3. **OSM 公共瓦片不是随便用的。** OSM 基金会 tile 有 usage policy（要设可识别 UA、不能大流量）；国内访问偶尔慢。→ tile URL 做成可配置项，并固定显示署名。
4. **「全国校区骨架」无授权数据源时做不精。** 只能做校名 + 校区名 + 粗略中心 / 半径；v1 只内置 4 条广州大学城**示例**数据（由 OSM Nominatim 候选生成，`source.type = osm`、`status = pending`），不能当真实数据用。先把自己学校做对，之后走 PR 增量。
5. **无账号 + 开源客户端没法防刷。** 只能靠匿名设备 + 限流 + 房间有效期，第一版本地演示即可。
6. **没有云的 v1，「匹配」其实是「同校区 + 房间码约定」。** 跨网络的真实时匹配要等 v1.1 轻云；v1 的「本地演示」只能演示数据流与 UI。

### 1.3 风险清单

| # | 风险 | 具体表现 | 对策 |
|---|------|---------|------|
| R1 | iOS 后台 BLE | 后台扫描须指定 service UUID；后台广播会被裁剪；锁屏不可依赖；Android 12+ 需新蓝牙权限 | v1.0 不做 BLE；v1.1 只做前台发现 / 到场确认；README 明说「锁屏不保证」，不承诺长期找人 |
| R2 | 定位误判 | 大学城相邻校区只隔一条路；GPS 精度 5–200 m；室内 / 城市峡谷更差 | 永不单点判定；按「到校区边缘距离」分档列出**全部**候选；精度差时标低置信；用户确认优先并本地记忆；纠错入口常驻；已确认后不反复弹 |
| R3 | 坐标系偏移 | GCJ-02 / WGS-84 混用，整体偏 300–600 m | 全程 WGS-84；`Fix.source` 决定是否转；真机实测两平台后写死策略并单测 |
| R4 | 数据维护 | 全国校区没人维护会烂；OSM / 公开 POI 质量参差 | 只做骨架 + 少量集合点；pending / verified / rejected + source；PR + CI 校验；OSM 只生成 pending 候选 |
| R5 | 合规（PIPL） | 位置属敏感个人信息，需明示目的、单独同意、最小必要、可删除 | 不收集学号 / 姓名 / 手机号；位置只本地用；用的时候才申请权限（不默认「始终允许」）；不做后台静默上报；设置页一键删除本地数据 |
| R6 | 地图协议 | 商业地图瓦片禁止爬取；OSM 瓦片有 usage policy；OSM 数据 ODbL 需署名 | flutter_map + 可配置 tile 源；设 User-Agent；固定署「© OpenStreetMap contributors」；不碰高德 / 百度 / 腾讯瓦片 |
| R7 | 匿名滥用 | 没账号没人可封；6 位房间码可被猜 | v1 本地演示级；v1.1 云端匿名 + 限流 + 房间有效期；M29 已做 24h 过期与令牌哈希，M30 已做 Worker 内置匿名限流（IP 哈希计数，不落原始 IP） |
| R8 | 范围失控 | 一旦想做聊天 / 排行榜就做不完 | 2.3 不做清单写死；新想法一律只进 v1.1+ |

---

## 2. 第一版范围

### 2.1 必须做（v1.0）

1. **定位页**：显示经纬度与精度（±xx m）。
2. **少量内置校区数据**（4 条广州大学城示例，标 `pending`）→ 排序后的候选。
3. **用户确认 / 修正校区** → 本地持久化 → 下次打开优先。
4. **地图显示本校写死的集合点**（flutter_map + 可配置 tile 源）。
5. **个人跑步轨迹记录**（仅本地、仅自用统计）。
6. **房间码 / 本地演示组队雏形**（房间最小字段：校区 ID、集合点、出发时间、可选距离 / 配速、人数上限、备注）。
7. **README 写清项目性质与红线**；设置页有「清除本地数据」。

**我对必须项的两处增、两处砍（给理由）：**

- **增**：`tool/validate_campus_data.dart` + CI 数据校验。数据文件是纯 JSON、全靠人改，最容易出重复 id / 坐标写反 / 缺 source；一个小的纯 Dart 校验脚本成本极低，能守住社区 PR 的底线。
- **增**：设置页（切换校区 / 重置校区 / 清除本地数据 / 关于）。隐私要求里的「本地数据删除入口」必须有地方放，切换校区的纠错入口也放这里。
- **砍 → v1.1**：BLE 前台发现、局域网发现、轻云跨网络房间。权限矩阵和真机测试成本高；v1 用「房间码 + 本地 repository」把数据流和 UI 演示清楚即可，核心闭环不依赖它们。
- **明确不做**：见 2.3。

### 2.2 建议 / 可选（不默认进 v1.0）

- **v1.1 建议**：BLE 前台近场发现 + 到场确认；轻云房间（跨网络）；从 GitHub raw 拉校区数据（ETag 缓存）。
- **可选练手模块**（要的话单独开题，不默认做）：配速工具、房间二维码、本地数据可视化、轨迹导出 GPX。

### 2.3 明确不做（v1 及可见未来）

全国全量校区、账号体系、好友、聊天、排行榜、跑团、支付、积分；任何校园跑官方接口 / 成绩上传 / 虚拟定位 / 轨迹伪造 / 步频模拟 / 代登录 / 多开 / 接力 / 防检测；商业地图 SDK；高精度测绘；强制收集学号 / 真实姓名 / 手机号。

---

## 3. 技术对比与推荐组合

### 3.1 地图路线

| 方案 | 成本 / Key | 协议与限制 | 坐标 | 结论 |
|---|---|---|---|---|
| **flutter_map + OSM**（推荐） | 无 key | OSM 数据 ODbL（署名）；OSM 公共 tile 有 usage policy（可识别 UA、不能大流量）；国内访问偶尔慢 | WGS-84 | v1 用 |
| 高德 / 腾讯地图 SDK | 实名 key、配额、商用条款 | 闭源、SDK 重，与「不绑定商业」冲突 | GCJ-02 | 不用 |
| Mapbox | key + 计费 | 商业条款 | WGS-84 | 不用 |
| 自托管瓦片（Protomaps / PMTiles） | 自己托管 | 自由 | WGS-84 | v1.1 想离线 / 稳定再说 |

落地：`MapOptions(urlTemplate: AppConfig.tileUrlTemplate)`，默认 OSM 公共端点；`userAgentPackageName` 设成 Android 包名；attribution 常显；不碰任何商业地图瓦片。

### 3.2 组队 / 通信路线

| 方案 | 成本 | 覆盖 | 现实问题 | 计划 |
|---|---|---|---|---|
| 纯本地（单机） | 0 | 只能本机 | 不是真匹配，只演示数据流 | **v1.0** |
| 局域网（UDP 广播 / mDNS + WebSocket） | 0 | 同 Wi-Fi / 热点 | 校园网常开 AP 隔离（广播不通）；iOS 需本地网络权限；Android 需 multicast | v1.1 可选 |
| BLE | 0 | 10–50 m，前台 | 权限多、后台限制大 | v1.1 可选，仅前台 |
| 轻云（Cloudflare Workers + D1） | 免费层 | 跨网络 | 匿名滥用、合规、国内网络 | 已废弃（M45 移除全部 Worker 与客户端云代码） |
| 局域网 UDP + 蓝牙 BLE 一键组队 | 0 | 同 Wi-Fi / 热点 + 10–50 m 前台 | 校园网 AP 隔离 / 前台限制 | **最终方案（M45）** |

轻云候选曾比较 **Supabase**、**Cloudflare Workers + D1 + Durable Objects**、**轻 VPS**，M29–M40 一度按 Workers + D1 实现；**M45 起用户明确要求放弃 Cloudflare，改为纯局域网（Wi-Fi/UDP）+ 蓝牙 BLE 建房组队**，不部署 Worker、不引入任何云依赖。

**最终组合**：只有 `RoomRepository` 接口 + `LocalRoomRepository`（纯本机存储 + 局域网 UDP / 蓝牙 BLE 附近发现与一键加入）；快速匹配先搜索附近兼容本机池房间，有则加入，否则本机创建并自动广播；不再有 `HybridRoomRepository` / `CloudRoomApi` / `CLOUD_ROOM_API_BASE`。

---

## 4. 架构

### 4.1 目录结构（feature-first）

```
campus_run_match/
├─ lib/
│  ├─ main.dart
│  ├─ app.dart                          # CupertinoApp 壳 + 主题 + 路由
│  ├─ core/
│  │  ├─ theme/app_tokens.dart          # 字号 / 色板 / 间距 / 圆角（唯一出处）
│  │  ├─ theme/app_theme.dart
│  │  ├─ widgets/                       # 大标题导航、分组列表、PrimaryButton、EmptyState、Loading
│  │  ├─ geo/geo_utils.dart             # haversine、GCJ-02↔WGS-84、坐标校验
│  │  └─ config/app_config.dart         # tile URL、候选阈值等
│  ├─ features/
│  │  ├─ campus/
│  │  │  ├─ domain/campus.dart          # Campus, MeetingSpot, Coordinate, CampusStatus
│  │  │  ├─ domain/location_fix.dart    # Fix(lat, lon, accuracyM, source, at)
│  │  │  ├─ domain/campus_matcher.dart  # 纯函数：候选 + 打分 + 分档（单测主战场）
│  │  │  ├─ data/campus_repository.dart        # 内置 JSON 读取 + 校验
│  │  │  ├─ data/campus_selection_store.dart   # 本地记住的校区
│  │  │  └─ presentation/ (location_page, campus_confirm_sheet, campus_search_page, campus_home_page)
│  │  ├─ location/                      # geolocator 封装：权限、定位、错误归一化
│  │  ├─ room/
│  │  │  ├─ domain/run_room.dart        # RunRoom（copyWith / 匹配池字段）
│  │  │  ├─ domain/lan_room_protocol.dart / ble_room_protocol.dart  # offer / probe / join / join_ack / leave
│  │  │  ├─ data/room_repository.dart   # 接口 + RoomMatchmaker / RoomNearbyJoinable / RoomMemberCountSync / RoomMembershipAware
│  │  │  ├─ data/local_room_repository.dart  # 本机房间 rooms_v1 + 加入记录 joined_rooms_v1 + 本地快速匹配
│  │  │  ├─ data/local_room_host.dart   # 房主成员租约（45s）与人数同步
│  │  │  ├─ data/nearby_room_joiner.dart # UDP / BLE / 组合加入与退出
│  │  │  ├─ data/lan_room_announcer.dart / lan_room_finder.dart / ble_room_announcer.dart / ble_room_finder.dart / ble_room_transport.dart
│  │  │  ├─ data/default_room_repository.dart  # 默认返回 LocalRoomRepository
│  │  │  └─ presentation/ (create_room_sheet, join_room_page, room_detail_page, nearby_rooms_page, quick_match_sheet)
│  │  ├─ run/
│  │  │  ├─ domain/run_session.dart
│  │  │  ├─ data/run_store.dart         # runs/<id>.json
│  │  │  └─ presentation/ (run_page, run_summary_page, run_list_page)
│  │  └─ settings/presentation/settings_page.dart
├─ assets/data/campuses.json
├─ tool/validate_campus_data.dart
├─ test/
├─ docs/v1-blueprint.md
├─ .github/workflows/android.yml
└─ pubspec.yaml
```

### 4.2 模块职责

| 模块 | 职责 | 不负责 |
|---|---|---|
| `core` | token、通用组件、几何 / 坐标工具、配置 | 业务状态 |
| `campus` | 校区数据读取、候选打分、确认 / 记忆 / 搜索 | 地图绘制、定位权限本身 |
| `location` | geolocator 封装：权限状态、单次定位、错误归一化 | 决定去哪个校区 |
| `room` | 房间模型、房间码生成、创建 / 加入 / 过期、轻云房间 API 与房主缓存 | 聊天、成员社交、身份体系 |
| `run` | 跑步会话、点位采样、本地保存、统计 | 云端上传、成绩 |
| `settings` | 当前校区切换 / 重置、清除本地数据、关于 | — |

### 4.3 校区打分思路

输入 `Fix{lat, lon, accuracyM, source, at}`；候选只取 `status != rejected`。

1. 统一到 WGS-84（`source` 标明是 GCJ-02 才转换）。
2. 到校区**边缘**的距离：`edgeM = max(0, haversine(fix, campus.center) − campus.radiusM)`（比只算中心点公平，用半径做粗修正）。
3. 分档（`reach = max(300, accuracyM)`）：
   - **主候选**：`edgeM ≤ reach`
   - **备选**：`reach < edgeM ≤ 1000`
   - **不进候选**：`edgeM > 1000` → 只给「搜索校区」入口
   - `accuracyM > 200` → 标「低置信」，仍列全部 / 不隐藏相邻校区
4. 排序分：`score = edgeM − memoryBonus`
   - `memoryBonus = 200 m`：仅当该校区是用户上次**手动确认**的，且本次 `edgeM ≤ 1000`
   - 并列按 campus 名称排，保证结果确定
5. matcher 只返回 `List<CampusCandidate>`，**永不自动选中**；写入「已确认」只能来自用户点按。
6. 纯函数 + 单测：相邻校区 case（如 A 120 m、B 260 m、精度 20 m）断言排序与分档。

### 4.4 数据 Schema

`assets/data/campuses.json`（schema_version = 1）：

```json
{
  "schema_version": 1,
  "updated_at": "2026-12-16",
  "campuses": [
    {
      "id": "sample-gzdx-dxc",
      "school": "广州大学",
      "campus": "大学城校区",
      "region": {"province": "广东省", "city": "广州市", "district": "番禺区"},
      "center": {"lat": 23.0, "lon": 113.0},
      "radius_m": 800,
      "status": "pending",
      "source": {"type": "sample", "ref": "", "updated_at": "2026-12-16"},
      "spots": [
        {"id": "sample-gzdx-dxc-track", "name": "田径场", "lat": 23.0, "lon": 113.0, "status": "pending"}
      ]
    }
  ]
}
```

- `id`：全局唯一 kebab-case；`status ∈ pending | verified | rejected`；`source.type ∈ sample | manual | osm | pr`。
- **v1 内置的坐标是待核验的示例数据（OSM Nominatim 候选，`status = pending`，© OpenStreetMap contributors ODbL），不是真实测绘**；唯一要「verified」的校区（你自己的学校）等你真机核验后填。
- 只存：校区中心、粗略半径、集合点名称、粗略坐标。

`RunRoom`（房间最小字段）：

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| id | string | 是 | `room_<uuid>` |
| code | string(6) | 是 | 6 位数字，本地演示用 |
| campusId | string | 是 | 校区 ID |
| spotId / spotName | string | 是 | 集合点 |
| startAt | ISO-8601 | 是 | 出发时间 |
| distanceKm | double? | 否 | 可选距离 |
| paceText | string? | 否 | 可选配速（自由文本，如 `6'00"`） |
| maxMembers | int | 是 | 2–20，默认 4 |
| note | string? | 否 | 备注 |
| hostDeviceId | string | 是 | 本地随机 UUID（不是账号）；不通过局域网 / 蓝牙上传设备 ID |
| createdAt / expiresAt | ISO-8601 | 是 | 默认 24 h 过期 |
| joinedCount | int | 否 | 当前已匹配人数（含创建者），普通房间为 1 |
| matchUntil | ISO-8601? | 否 | 自动匹配池出发时间窗上限；非空表示这是池房间 |
| matchDistanceMinKm / matchDistanceMaxKm | double? | 否 | 匹配池距离范围（null 不限） |
| matchPaceMinS / matchPaceMaxS | int? | 否 | 匹配池配速范围（秒 / 公里，null 不限） |

轻云房间（`cloudflare/schema.sql` D1 表 `rooms`）只存：`id, code(6 位 UNIQUE), campus_id, spot_id, spot_name, start_at, distance_km?, pace_text?, max_members(2–20), note?, owner_token_hash(SHA-256), created_at, expires_at`。**不存** `host_device_id`、设备 ID、账号、位置或成员身份。API：`POST /v1/rooms` 返回 `{room, owner_token}`；`GET /v1/rooms/:code` 返回 `{room}`（404 不存在 / 410 已过期）；`PUT /v1/rooms/:code` 带 `Authorization: Bearer <owner_token>` 编辑公开字段并返回 `{room}`（401 缺令牌 / 403 令牌不对 / 404 不存在 / 410 已过期 / 400 字段非法；不改 id、房间码、创建时间、过期时间与令牌，不延长 24h）；`DELETE /v1/rooms/:code` 带 `Authorization: Bearer <owner_token>`（204 / 404 视为已删，401 / 403 拒绝）；`GET /health`。四个房间接口（创建 / 查房 / 编辑 / 删除）超限统一返回 429 `{error:"rate_limited", retry_after_seconds}` + `Retry-After`；M30 新增 `rate_limits(key PRIMARY KEY, count, expires_at)`，`key = SHA-256("rate:v1:动作:窗口起点:IP")`，**不存原始 IP**，窗口结束自动清理。

M32 自动匹配池：`POST /v1/match` 接收 `campus_id, spot_id, spot_name, time_window_minutes(15–240), max_members(2–20), distance_min_km/max_km?, pace_min_s/max_s?(120–1800 秒/公里), note?`；找同校区、未过期、未满员、时间窗 `[now, now+time_window]` 与池 `[match_from, match_to]` 有交集、距离与配速范围重叠（null 不限）且创建最早的池房间并原子占用名额，返回 200 `{matched:true, role:"member", room, member_token}`；否则创建新池房间（`start_at = match_from = 匹配时刻`，`match_to = 匹配时刻 + time_window`），返回 201 `{matched:false, role:"owner", room, owner_token}`。`DELETE /v1/rooms/:code/members` 带 `Authorization: Bearer <member_token>` 只释放名额不删房间（204；404 视为已退出）。D1 新增 `match_pools(room_code PK, match_from, match_to, distance_min_km, distance_max_km, pace_min_s, pace_max_s, joined_count DEFAULT 1 CHECK>=1, created_at, expires_at)` 与 `match_members(token_hash PK, room_code, joined_at, expires_at)`，成员只存 `SHA-256(member_token)`，**不存原始令牌 / 设备 ID / 账号**；匹配与成员退出各有独立限流桶（默认 30 次 / IP / 分钟，`RATE_LIMIT_MATCH_MAX` / `RATE_LIMIT_LEAVE_MAX` 可覆盖）；查房返回 `joined_count` 与池字段；房主删除房间会清理池与成员记录，房主编辑池房间按原窗口长度平移 `match_from/match_to`。

> 注：下方 M29 / M30 / M32 / M38 / M40 / M42 段落中的 Cloudflare Workers + D1 接口、表结构与自动刷新均为历史方案，**已在 M45 整体废弃并移除**（`cloudflare/` 目录、客户端云 API / 缓存 / 混合仓库、`CLOUD_ROOM_API_BASE` 开关全部删除）。当前快速匹配与人数同步走「本地先搜后建 + 局域网 UDP / 蓝牙 BLE join / join_ack / leave + 房主成员租约」：

M45 纯局域网 + 蓝牙 BLE 建房组队：`RunRoom` 去掉 `isCloud` / `asCloudRoom`，新增 `copyWith`；`lan_room_protocol.dart` 的 offer 扩展 `joined_count / match_until / match_distance_min_km / max_km / match_pace_min_s / max_s`（旧 offer 缺省按 1 人兼容），新增 `join`（6 位码 + `^[A-Za-z0-9_-]{8,64}$` 成员令牌）/ `join_ack`（ok、joined_count、max_members、reason: full / expired / not_found / invalid）/ `leave`；`ble_room_protocol.dart` 新增 join 可写特征 UUID `6d2f6a20-7b3c-4c8e-9f42-0a1b2c3d4e5f` 与 `decodeBleControlMessage`；`ble_room_transport.dart` 改为动态 offer（`startAdvertising({offerPayload, onMessage})`）、`scanOfferPayloads` 返回 `BleScannedDevice(id, payload)`、`exchange({id, payload, timeout})`（连接 → 写 join 特征 → 读回 ack）；新增 `LocalRoomHostSession` 管理成员令牌租约（45 秒有效期、15 秒 sweep、同 token 续期不重复计数、人数 = base + 活跃成员并 clamp 到 maxMembers）；`UdpLanRoomAnnouncer` / `BluetoothBleRoomAnnouncer` 接收 session 并处理 probe / join / leave；新增 `LanRoomJoiner` / `BleRoomJoiner` / `CompositeNearbyRoomJoiner`；`LanRoom` 增加 `hostAddress / hostPort / blePeripheralId`；`room_repository.dart` 删除 cloud 相关接口，新增 `RoomNearbyJoinable.joinNearby(LanRoom)`、`RoomMemberCountSync.updateJoinedCount / heartbeatMembership`、`RoomJoinOutcome`；`LocalRoomRepository` 存 `rooms_v1`（本机房主）+ `joined_rooms_v1`（加入的成员记录：room、campus_name、source、token、host_address、host_port、ble_id），`match()` 先用 finder 搜索兼容池（同校区、未过期、池未关闭、未满、时间窗 / 距离 / 配速范围有交集），按 createdAt 依次 `joinNearby`，都不行则本机创建池房间（`startAt = now`、`matchUntil = now + window`、`expiresAt = now + roomTtl`）；`joinNearby` 幂等复用已有记录；成员 `leave` 先删本地记录再尽力通知房主；`heartbeatMembership` 用存好的 token 续期并更新人数；`clear()` 同时清 `joined_rooms_v1`。界面：`CampusHomePage` 快速匹配去掉云门禁、本地池房主进入详情自动开启局域网 + 蓝牙共享并实时刷新人数，附近房间入口传入 repository 且返回后刷新；`NearbyRoomsPage` 点一下直接加入（失败弹窗说明满员 / 过期 / 已解散 / 未收到确认），成功后进入成员详情，退出后回到列表刷新；`RoomDetailPage` 去掉云刷新 / 限流逻辑，房主进入自动广播（可手动停止）、成员每 15 秒心跳续期、退出文案区分「退出匹配 / 退出房间 / 解散匹配池」；`JoinRoomPage` / `ActiveRoomsSection` / `QuickMatchSheet` / `CreateRoomSheet` 清理云引用；`createDefaultRoomRepository()` 直接返回 `LocalRoomRepository()`；`AppConfig` 删除 cloud 常量。液态玻璃 UI（M45 一并）：新增零依赖 `lib/core/widgets/glass.dart`（`GlassLevel`、`GlassSurface`、`GlassCard`、`GlassBar`、`GlassPill`、`GlassTabBar extends CupertinoTabBar`），`PrimaryButton` / `SecondaryButton` / `EmptyState` 次操作改为玻璃质感，`HomeShell` 底部 tab 栏改为 `GlassTabBar` 半透明毛玻璃；`AppColors` 新增浅 / 深色玻璃填充、描边、高光、强调色玻璃、投影 token（都有默认值不破坏既有构造）；`CampusHomePage` / `RunListPage` / `SettingsPage` 列表底部按 `MediaQuery.padding.bottom` 避让半透明玻璃 tab 栏；遵守 4 档字号、8 倍数间距、16 圆角、唯一 accent、无新依赖无新权限；测试：新增 `test/local_room_match_test.dart` 15 条（协议 join / join_ack / leave 往返与兼容、房主会话续期 / 满员 / 过期 / sweep、UDP 与 BLE 端到端一键加入 / 退出、组合 joiner 回退、本地仓库先搜后建 / 兼容过滤 / 被拒回落 / 心跳 / 退出 / 编辑保护、附近房间点击加入与满员弹窗），删除 cloud 测试，适配 `lan_room_test` / `ble_room_test` / `quick_match_test` / `quick_match_draft_test` / `room_edit_test` / `pool_guard_test` / `run_flow_test`。

M33 跑步洞察（纯本地）：`run_insights.dart` 新增个人纪录（最远距离；跑满 1 km 且时长 > 0 的最快平均配速；用时最短的有效完整公里分段；成绩相同取更早的一次）、公里分段趋势（至少 2 个有效分段才给结论；前一半分段与后一半分段平均用时相差 2% 内算持平，否则后半程更快 / 更慢；奇数分段中间一公里不参与比较）、`WeeklyGoalProgress`（目标、本周已跑、完成比例、百分比向下取整或达成 100%、剩余公里）；`WeeklyGoalStore` 读写 `weekly_goal_km_v1`（只接受 0 < 值 ≤ 1000，读取异常按未设置、保存异常返回 false）。记录页统计区增加本周目标进度条与个人纪录三列，详情页分段列表增加趋势卡；不新增依赖、权限与上传。

M34 跑步距离目标（纯本地）：`run_goal.dart` 新增 `runGoalPresetsKm = [2, 3, 5, 10]`、`formatRunGoalLabel` 与 `RunGoalProgress`（目标、当前距离、完成比例、百分比向下取整或达成 100%、剩余公里、按当前平均配速估算剩余秒数：没有配速或已达成时为 null；状态文案「还差 X km · 按当前配速约 MM:SS」或「目标已达成」）；`runGoalProgress(...)` 安全处理负距离 / 非有限值。`RunGoalStore` 读写 `run_goal_km_v1`（只接受 0 < 值 ≤ 100，读取异常按未设置、保存异常返回 false）。跑步页右上角新增目标按钮，可选 2 / 3 / 5 / 10 km 或「不设目标」，跑步中实时显示进度条、百分比、剩余距离与预计剩余时间，达成后高亮「目标已达成」；不新增依赖、权限与上传。

M35 目标配速提示（纯本地）：`run_goal.dart` 新增 `runPaceGoalPresetsS = [300, 330, 360, 390, 420]`（5'00"–7'00" / km）与 `PaceGuidance`（目标配速、当前平均配速、是否有配速、差值秒数四舍五入：正数比目标慢、负数比目标快；相差 ≤5 秒为「配速稳定」；等待配速 / 配速稳定 / 比目标快 X 秒/km / 比目标慢 X 秒/km 文案）；`runPaceGuidance(...)` 安全处理无距离 / 非有限值。`RunGoalStore` 新增 `loadPace()` / `savePace()` 读写 `run_pace_goal_s_v1`（只接受 120–1200 的整数秒，读取异常按未设置、保存异常返回 false）。跑步页右上角新增配速按钮，可与距离目标同时设置，开跑后实时按当前平均配速提示快慢；页面内容区改为可滚动、底部暂停 / 结束按钮固定，头部右侧用 `FittedBox` 自适应，保证窄屏同时显示距离目标与配速提示不溢出；不新增依赖、权限与上传。

M36 分段配速差（纯本地）：`run_insights.dart` 新增 `SplitComparison`（单个分段相对上一有效分段的秒数差；负数更快、正数更慢；`deltaLabel` 详情页长文案「比上一公里快 / 慢 X 秒 / 与上一公里持平」，`shortDeltaLabel` 跑步页短文案「快 X 秒 / 慢 X 秒 / 与上公里持平」）与 `compareSplits(...)`（按分段序号排序，时长为 0 的异常分段不参与比较且不影响下一有效分段的基准）。跑步页最新分段提示追加短文案（首段不追加，保持 `第 N 公里 · 配速`）；记录详情页公里分段每段配速下方增加比较文案（keys `run-split-delta-N`，首段不显示）；不新增依赖、权限与上传。

M37 快速匹配偏好记忆（纯本地）：`room_match.dart` 抽出 `quickMatchTimeWindows`（30 / 60 / 120 分钟）、`quickMatchDistanceRanges`（不限 / 3–5 / 5–8 / 8 km 以上）与 `quickMatchPaceRanges`（不限 / 5'00"–6'30" / 6'30"–8'00" / 8'00" 以上）预设，界面与存储共用同一份；新增 `quick_match_draft_store.dart` 的 `QuickMatchDraft` 与 `QuickMatchDraftStore`（SharedPreferences 键 `quick_match_draft_v1`），保存集合点、时间窗、距离范围、配速范围与人数上限，读取时非法字段回退默认、范围必须命中预设否则按不限处理。快速匹配 sheet 打开时预填上次偏好（集合点不在当前校区回退第一个），点「开始匹配」时保存本次选择（保存失败不阻塞匹配），「清除本地数据」一并清除该键；不新增依赖、权限与上传。

M38 匹配池进度刷新（轻云 + 本机缓存）：`room_repository.dart` 新增可选接口 `RoomRefreshable`（`Future<RunRoom> refresh(RunRoom room)`）与 `RoomRefreshError` / `RoomRefreshException`（disabled / notFound / expired / rateLimited / network / invalidResponse）。`HybridRoomRepository` 实现刷新：复用 `GET /v1/rooms/:code` 拉取最新池房间，成功后同步更新本机房主缓存 `cloud_rooms_v1` 与成员缓存 `cloud_memberships_v1`（保留原房主 / 成员令牌）；404 清掉本机房主与成员缓存并抛 `notFound`，410 / 429 / 网络 / 响应异常映射对应错误；不新增 Worker 接口、数据表或上传字段。房间详情页对未过期的轻云池房间显示「刷新匹配进度」（房主与匹配成员都可用），成功后更新人数并提示「已刷新：当前 X / Y 人」或「已是最新：X / Y 人」；404 提示房间已不存在并隐藏刷新入口，限流 / 过期 / 网络 / 异常各有提示且保持原信息；普通本机房间不显示入口。

M39 匹配池人数保护与解散提示：编辑匹配池时 `_minMembers` 取 `max(2, joinedCount)`，人数减号到达已匹配人数后禁用，弹层显示「已匹配 X 人，人数上限不能低于 X 人」并在提交前再次校验；Cloudflare Worker `updateRoom` 先查 `match_pools`，若 `max_members < joined_count` 返回 400 `max_members_below_joined` 且不写库。房间详情页人数行对满员池追加「· 已满员」（刷新提示同步复用），池房主底部按钮改为「解散匹配池」，确认弹窗改为「解散匹配池？」并说明已匹配成员会被移出，失败弹窗标题与文案改为「解散失败 / 没有解散匹配池，请检查网络后再试一次。」；关于页版本改为 1.0.0 并补充快速匹配池说明。不新增依赖、存储键与个人信息上传。

M40 匹配池详情自动刷新（前台定时 + 静默更新）：`RoomDetailPage` 注册 `WidgetsBindingObserver`，对未过期且可刷新的轻云池房间在前台每 20 秒调用一次 `RoomRefreshable.refresh`（复用 `GET /v1/rooms/:code`）；自动刷新不显示按钮 loading 与成功文案，成功时直接更新房间 + 同步本机缓存，并在按钮下方显示「等待新成员时每 20 秒自动刷新」；网络 / 响应异常保持静默并在下一轮自动重试；404 标记房间已不存在并隐藏刷新入口，过期 / 未开启 / 限流停止自动刷新并提示（限流文案「自动刷新已暂停，请稍后手动刷新」，手动刷新成功后恢复自动刷新）；切到后台取消计时器，回到前台立即刷新并恢复计时；页面销毁时取消计时器并移除生命周期监听。不新增 Worker 接口、依赖、存储键与个人信息上传。

M41 快速匹配防重复进池：`CampusHomePage._quickMatch` 在打开快速匹配表单前调用 `_activeMatchingPool()`，通过 `RoomRepository.listAll()` 与 `activeRoomsForCampus` 找当前校区未过期且 `match_until` 仍晚于当前时间的池房间；命中时弹出 `CupertinoActionSheet`（标题「你已在一个匹配池中」，说明房间码 / 集合点 / 当前人数与重新匹配会保留原池），提供「回到当前匹配池」（`quick-match-reopen`）、「仍然重新匹配」（`quick-match-rematch`）与「取消」（`quick-match-existing-cancel`）。回到当前池复用 `_openPoolRoom`，经 `RoomMembershipAware.isJoinedMember` 判断身份，成员保持只读并显示「你正在这个匹配池里，当前 X / Y 人。」；匹配窗已结束的旧池、其他校区房间不拦截；读取房间列表失败按无既有池处理，不阻塞原快速匹配流程。不新增依赖、存储键、接口与上传。

M42 匹配池时间窗到期停止自动刷新：`RoomDetailPage` 新增 `_matchWindowOpen`（`_room.matchUntil` 晚于当前时钟），`_autoRefreshActive` 追加该条件；匹配时间窗结束后 `_syncAutoRefresh` 取消计时器，页面显示「匹配时间窗已结束，不再自动刷新」（key `refresh-pool-closed-hint`），手动刷新按钮保留；停留在页面期间时间窗到期，下一次计时器回调发现不再活跃后停表并重建界面切换提示；手动刷新或房主编辑返回新的未来时间窗后 `_syncAutoRefresh` 重新启动计时并恢复「等待新成员时每 20 秒自动刷新」提示。不新增接口、依赖、存储键与上传。

M43 快速匹配恢复默认：`quick_match_sheet.dart` 标题栏新增「恢复默认」按钮（key `quick-match-reset`），点按后 `_edited = true` 并将集合点回到当前校区第一个、时间窗 60 分钟、距离与配速索引归零、人数上限 4 人、清空错误提示；随后调用 `QuickMatchDraftStore.clear()` 清除本机 `quick_match_draft_v1` 偏好（清除异常静默忽略，不阻塞表单恢复）；提交中按钮禁用。不新增接口、依赖、权限与上传。

M44 清除本地数据补齐：设置页确认弹窗说明改为「将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。」；确认后除校区选择 / 跑步记录 / 房间与轻云缓存外，同时调用 `RunGoalStore.clear()` 清除 `run_goal_km_v1` 与 `run_pace_goal_s_v1`、`WeeklyGoalStore.clear()` 清除 `weekly_goal_km_v1`、`AppearanceController.reset()` 清除 `appearance_v1` 并立即恢复「跟随系统」、`CampusSelectionController.clearLocalData()` 经 `CampusDataUpdater.clearCache()` 清除 `campus_data_body_v1` / `campus_data_etag_v1` 并重新加载内置校区数据、`LocalFilesCleaner.clearExports()` 删除 `<app documents>/exports` 下的 GPX 与二维码导出文件；各项清理失败静默忽略不阻塞其它项。不新增依赖、权限、接口、数据表与上传。

`RunSession`（仅本地）：`id, startedAt, endedAt, distanceM, durationS, avgPaceSPerKm, points[{lat, lon, accuracyM, tMs}]`。

### 4.5 本地存储

- `shared_preferences`：小键值——`selected_campus_v1` = {campusId, confirmedAt, manual:true}；`device_id_v1` = 随机 uuid；`settings_v1`；`rooms_v1` = 本机创建的房间 / 匹配池；`joined_rooms_v1` = 加入的附近池 / 房间成员记录（房间快照、校区名、来源、随机成员令牌、房主地址 / 端口 / 蓝牙外设 id，M45）；`weekly_goal_km_v1` = 每周跑量目标（公里，M33，本机数字，不联网；未设置或非法值按未设置处理）；`run_goal_km_v1` = 单次跑步距离目标（公里，M34，本机数字，2 / 3 / 5 / 10 预设，不联网；未设置或非法值按未设置处理）；`run_pace_goal_s_v1` = 目标配速（秒 / 公里，M35，本机整数，5'00"–7'00" 预设，不联网；只接受 120–1200 的整数秒，否则按未设置处理）；`quick_match_draft_v1` = 上次快速匹配偏好（集合点 / 时间窗 / 距离范围 / 配速范围 / 人数上限，M37，仅本机预填、不上传；非法字段回退默认，清除本地数据一并删除）。
- 跑步记录：`<app documents>/runs/<runId>.json`，一条一个文件（无需 sqflite，可整目录删，方便导出），文件内带 `schemaVersion`。
- 键名统一带 `_v1` 后缀，方便以后升级。
- **不存**：账号、IMEI、广告 ID、通讯录、学号 / 姓名 / 手机号。
- **清除本地数据**：设置页 → 删全部 prefs 键（校区选择、房间 / 加入的成员记录 / 草稿 / 到场记录、跑步目标与每周目标、外观偏好、远程校区数据缓存）+ 删 runs 目录与 exports 导出目录（二次确认）；不涉及任何云端清理（M44 补齐，M45 移除云端后仍适用）。

### 4.6 数据更新方式

- v1.0：内置 `assets/data/campuses.json`；PR 修改 → 人工 review + CI `dart run tool/validate_campus_data.dart`（校验 schema、id 唯一、经纬度范围、status 枚举、source 必填、spot 属于 campus）。
- status 流转：`pending` →（有人复核）→ `verified`；错了就 `rejected` 并留记录。
- OSM / Overpass 只生成 `pending` 候选，`source.type = "osm"`，注明 © OpenStreetMap contributors（ODbL）。
- v1.1：启动时从 GitHub raw 拉最新 JSON（ETag 缓存；M14 已做：内置 / 缓存优先秒开，后台静默条件请求，失败静默用本地数据；设置页可查看版本并手动检查）。

### 4.7 BLE / 局域网取舍

- v1.0 不做，只在 `room/data/` 留抽象接口，v1.1 能直接插。
- v1.1 BLE：自定义 Service UUID；只在前台扫描；广播只暴露自定义 Service UUID（不放校区、房间码、用户标识）；完整房间信息放在只读 GATT 特征里，由扫描端按当前校区过滤；M16 已做前台共享与近场发现。M17 的「到场确认」采用本地定位校验（集合点 150 米内）并只在本机记录，不依赖 BLE，也不做服务端核验。
- v1.1 局域网：同 Wi-Fi UDP 广播发现 + 单播回应（M12 已做前台房间发现；AP 隔离时提示改用热点；实时成员同步 / WebSocket 留后续）。
- 限制写进 UI 与 README：「锁屏或后台时，不保证能找到附近的人」。
- **M45 最终方案：纯本地 + 局域网 UDP + 蓝牙 BLE 一键组队（轻云已废弃）**。快速匹配：先搜索附近兼容池，有则加入，无则本机建房并自动广播；附近房间点一下直接加入 / 进房（join / join_ack / leave，成员人数实时同步，房主退出解散、成员退出只释放名额）；纯本地离线可用、无新增权限；不部署 Worker、不配置任何云端地址。`ble_room_transport.dart` 用动态只读 offer 特征 + `6d2f6a20-7b3c-4c8e-9f42-0a1b2c3d4e5f` join 可写特征完成局域网式即连即读 ack。M33 跑步洞察：记录页统计区显示本机每周跑量目标进度与个人纪录（最远距离 / 跑满 1 km 最快均速 / 最快 1 公里），详情页 ≥2 个有效分段显示后半程配速趋势与最快公里，全部只读本机记录、不新增权限。M34 跑步距离目标：跑步页可设 2 / 3 / 5 / 10 km 目标并本机记住，开跑后实时显示进度、剩余距离与预计剩余时间，达成后显示「目标已达成」，不新增权限与联网。M35 目标配速提示：跑步页可设 5'00"–7'00" 每公里目标配速并本机记住，开跑后按当前平均配速提示等待配速 / 配速稳定 / 比目标快或慢多少秒，可与距离目标同时使用，不新增权限与联网。

---

## 5. 关键流程

```
启动 → 已有确认校区？ ─ 否 → 定位页 → 权限 → 定位 → 候选 → 确认 sheet → 写入本地 → 校区主页
                     └ 是 → 校区主页 → 创建 / 加入房间 → 房间详情
                                      └ 开始跑步 → 跑步中 → 结束 → 保存 → 记录 Tab
```

1. **首次打开**：无引导长文。就是定位页：大标题「约跑」+ 定位读数区（经纬度、精度）+ 主按钮「获取定位」。点按才弹系统权限（先一句用途：仅用于给出附近校区候选，仅本机使用）。
2. **定位**：`geolocator.getCurrentPosition`（timeout 8 s，high accuracy）→ 展示「纬度 23.039200°N / 经度 113.384500°E」「±12 m」→ 立即跑 matcher。失败分支：拒绝 → 空状态「去设置」；系统定位关闭 → 「打开定位设置」；超时 → 「重试」。
3. **候选**：按 score 排序，每行 = 学校 · 校区 / 右侧「距边界 120 m」/ 上次确认打 ✓（上次手动确认的校区界面上置顶，matcher 仍按 score 输出）；底部永远有「都不是？搜索校区」。精度 > 100 m 时列表上方一行「定位精度较低 ±180 m」。
4. **确认 / 修正**：点候选 → 底部 sheet（校区名 + 距离 + 主按钮「在此校区约跑」）→ 写本地（manual=true）→ 校区主页。修正：校区主页「切换校区」，或设置页「重置校区」。**已确认后新的定位只更新候选，不自动覆盖已确认校区**（不反复弹窗）。
5. **进入校区池**：校区主页 = 大标题校区名 + 地图（flutter_map，中心圈 + 写死的集合点 marker）+ 集合点列表 + 「创建房间」「输入房间码加入」+「开始跑步」。
6. **开始记录**：跑步 Tab → 「开始」→ 定位权限 → 前台定位流（5 s 一次或位移 ≥ 10 m 才记点）→ 页面只显示三个大数字：距离 / 时长 / 配速 + 「暂停」「结束」→ 结束写 `runs/<id>.json` → 记录列表可见；设置页可清空。

---

## 6. 任务拆分（可验收 / 标依赖 / 假数据可跑）

| # | 任务 | 依赖 | 假数据可跑 | 验收标准 |
|---|---|---|---|---|
| M0 | 仓库 + 本蓝图 + README + .gitignore | — | — | 仓库已建、首 commit（本轮完成） |
| M1 | Flutter 工程骨架 + 设计令牌 + 3 tab 壳 + 空状态组件 | — | 是 | `flutter analyze` / `flutter test` 过；三 tab 可切；只有 4 档字号、色值全部来自 token；空状态符合 7.6 |
| M2 | 校区模型 + 内置示例 JSON + matcher 纯函数 + 单测 | — | 是 | `flutter test` 全绿；3 组 fake fix 的候选排序符合 4.3（含相邻校区 case） |
| M3 | 定位页（真实定位，显示经纬度 / 精度） | M1, M2 | 半（可注入 fake fix） | 真机显示经纬度 + ±精度；拒绝 / 关闭 / 超时三种空状态都有出口 |
| M4 | 候选列表 + 确认 sheet + 搜索 + 本地持久化 + 纠错 | M2, M3 | 是 | 确认后重启仍记住并置顶；「都不是」可搜可改选；已确认后不弹窗 |
| M5 | 地图 + 集合点（flutter_map） | M1, M2 | 是 | 底图加载 + attribution 可见；marker 与集合点列表一致 |
| M6 | 跑步记录（前台定位、保存、列表、删除） | M3 | 否（真机） | 走 / 跑 ~100 m 保存后距离合理；记录页可见；清除数据后消失 |
| M7 | 房间码本地演示（创建 / 输入码 / 房间详情） | M2, M4 | 是 | 创建出 6 位码 + 房间字段齐；本机输入码进详情；过期时间生效 |
| M8 | Android CI 打 APK + README 完善 | M1–M7 | — | push 后 Actions 产出可下载 APK artifact |
| M9 | 记录页数据可视化（本周 / 本月汇总 + 近 7 天柱状图） | M6 | 是 | 统计口径正确（周一为一周起点、本地自然日）；空列表保持空状态；`dart analyze` / 测试全过 |
| M10 | 配速工具（算配速 / 算用时 / 算距离） | M1, M6 | 是 | 记录页右上角可进入；三种模式实时计算且非法输入不编造结果；切换模式保留输入；`dart analyze` / 测试全过 |
| M11 | 跑步记录详情 + 导出 GPX | M6 | 是 | 列表点击记录进详情（日期 / 三项数据 / 轨迹地图 / 轨迹点数）；导出 GPX 1.1 文件并可调系统分享；无轨迹点不可导出；`dart analyze` / 测试全过 |
| M12 | 局域网房间发现（UDP 广播，前台手动共享） | M7 | 是（可注入假传输） | 房间详情可手动开启 / 停止共享并前台回应 probe；校区主页「附近房间」可发现同 Wi-Fi 房间并按出发时间排序；远程详情只读可关闭；协议拒绝非法 / 超长 / 无版本数据包；`dart analyze` / 测试全过 |
| M13 | 房间二维码 + 扫码加入 | M7 | 是（可注入假扫码） | 本地房间详情可显示房间二维码（不带设备 ID，深色模式仍高对比可扫）；校区主页「扫码加入」识别有效二维码进入只读远程详情；非法 / 过期二维码有提示且不跳转；相机权限与用途说明已声明；`dart analyze` / 测试全过 |
| M14 | 校区数据远程更新（GitHub raw + ETag 缓存） | M2 | 是（可注入假数据源） | 启动优先用内置 / 较新缓存，后台带 ETag 条件请求；304 不重复处理，200 校验 schema 后写缓存并刷新校区列表；失败 / 超时 / 非法数据静默回退本地；设置页显示版本并可手动检查；`dart analyze` / 测试全过 |
| M15 | 房间二维码图片分享（PNG + 系统分享） | M13 | 是（可注入假导出器 / 渲染器） | 二维码页可把房间二维码渲染为 1024×1024 白底黑码 PNG，写本机 `exports/room_<code>.png` 后调系统分享；失败有提示可重试；PNG 不含设备 ID、不上传；`dart analyze` / 测试全过 |
| M16 | 蓝牙 BLE 前台发现 | M12 | 是（可注入假传输；真机互通待验证） | 房间详情页「共享给附近设备」同时开启局域网 UDP 与蓝牙前台广播（任意一路成功即可）；附近房间页同时搜索 Wi-Fi 与蓝牙，按当前校区 / 未过期过滤、合并去重并标注来源；只读 GATT 特征携带房间 offer（≤480 字节，超长备注自动截断），不含设备 ID；失败提示不崩溃；`dart analyze` / 测试全过 |
| M17 | 集合点到场确认（本地定位校验 + 本机记录） | M11 | 是（可注入假定位 / 假到场记录） | 本地房间详情页在集合点有坐标时显示「到场确认」；单次定位在集合点 150 米内记为已到场并存本机，超出范围提示距离；权限 / 定位异常有提示；退出房间或清除本地数据一并删除到场记录；`dart analyze` / 测试全过 |
| M18 | 校区主页「当前房间」快捷入口 | M7 | 是（可注入假仓库 / 固定时钟） | 校区主页只列出当前校区未过期的本机房间（按出发时间排序）；点按进入详情，创建 / 输入房间码返回或退出房间后自动刷新；无房间 / 读取失败静默隐藏；不新增依赖、权限与后端；`dart analyze` / 测试全过 |
| M19 | 房间文字邀请分享 | M7 | 是（可注入假分享器） | 本地房间详情页「分享房间信息」生成含房间码 / 校区 / 集合点 / 出发时间 / 距离 · 配速 / 人数 / 备注的文字（不含设备 ID / 内部 ID），调起系统分享；成功 / 失败有提示可重试；远程房间不显示；不新增依赖、权限与后端；`dart analyze` / 测试全过 |
| M20 | 跑步记录公里分段 | M6 | 是（纯函数 + 可注入假定位） | 跑步中按累计距离切出完整 1 公里分段（跨边界按位移比例插值有效用时，暂停不计时）；随记录存本机 JSON 可选 `splits` 字段且兼容旧记录；详情页显示「公里分段」每公里用时即配速；无分段不显示该区；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M21 | 跑步记录文字摘要分享 | M20 | 是（可注入假分享器） | 详情页「分享文字摘要」生成含日期 / 距离 / 时长 / 平均配速 / 公里分段的文字（不含轨迹坐标与内部 ID），调起系统分享；无轨迹也可分享；成功 / 失败有提示可重试；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M22 | 跑步页实时分段提示 | M20 | 是（可注入假定位） | 跑满整公里后跑步页即时显示最近完整公里分段（第 X 公里 · 配速）；暂停时仍显示暂停提示，未满 1 公里不显示；保存后与详情分段一致；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M23 | 复制房间码 | M7 | 是（可注入假复制器） | 本地房间详情页「复制房间码」把 6 位房间码写入系统剪贴板并提示；失败提示可重试、不崩溃；远程只读房间不显示；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M24 | 外观设置（跟随系统 / 浅色 / 深色） | M1 | 是（可注入控制器） | 设置页「外观」可在跟随系统 / 浅色 / 深色间切换并记住本机选择；切换后全站主题立即生效；系统深色时选浅色可覆盖；非法缓存值回退跟随系统；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M25 | 创建房间预填上次内容 | M7 | 是（可注入草稿存储） | 成功创建房间后记住集合点 / 人数上限 / 距离 / 配速 / 备注；再次打开创建房间自动预填（集合点失效回退第一个、人数限制 2–20）；草稿读写失败不阻塞创建；清除本地数据一并删草稿；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M26 | 跑步详情页删除记录 | M11 | 是（可注入假仓库 / 回调） | 记录详情页底部「删除记录」二次确认后删除本机记录并返回列表，仓库与列表同步移除；取消不删除；删除失败提示可重试且停留在详情页；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M27 | 跑步记录按月分组 | M9 | 是（可注入假仓库） | 记录列表按本地自然月分组（从新到旧），每组显示「YYYY年M月」与次数 · 距离小计，组内按开始时间倒序；删除记录后小计同步更新；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M28 | 记录页累计统计 | M9 | 是（可注入假仓库 / 时钟） | 记录页近 7 天柱状图下方显示全部记录的「累计」里程 · 次数 · 总时长；删除记录后同步更新；不新增依赖、权限与上传；`dart analyze` / 测试全过 |
| M29 | 轻云房间（Cloudflare Workers + D1） | M7 | 是（可注入假传输 / 假时钟 / 内存 D1） | Worker 提供创建 / 查房 / 房主删除接口与 24h 过期、字段校验、令牌哈希；D1 schema + wrangler 配置 + Node 单测；客户端配置 `CLOUD_ROOM_API_BASE` 后创建写云端、输入码先本机再缓存再云端、别人云房间只读、房主退出删云端并清缓存、失败有提示可重试；不配置时纯本地行为不变；不上传设备 ID / 账号 / 位置；`dart analyze` 0 issue、Flutter 与 Worker 测试全过 |
| M30 | 轻云房间匿名限流（Workers + D1） | M29 | 是（内存 D1 + 假传输） | Worker 对创建 / 查房 / 删除按动作 + 固定时间窗 + IP 哈希限流，超限 429 + `Retry-After` + `retry_after_seconds`，换 IP 或新窗口恢复，过期计数自动清理，不存原始 IP；阈值可由环境变量覆盖；客户端查房 / 创建 / 退出把 429 提示为「操作太频繁，请稍后再试」，退出被限流保留房间；`dart analyze` 0 issue、Flutter 与 Worker 测试全过 |
| M31 | 房间信息编辑（本机 + 轻云房主） | M7, M29, M30 | 是（可注入假传输 / 内存 D1 / 假仓库） | 房间详情页「编辑房间信息」预填原字段并可保存；过期 / 只读远程房间不显示入口；本机房间改本机，轻云房主走 `PUT /v1/rooms/:code`（Bearer 令牌，401 / 403 / 404 / 410 / 400 / 429 区分）并刷新本机缓存；房间码、校区、创建时间、24h 有效期与令牌不变；集合点变化清本机到场记录；错误有提示且留在弹层；不新增依赖、权限与个人身份上传；`dart analyze` 0 issue、Flutter 222 条与 Worker 9 条测试全过 |
| M32 | 自动匹配池（Cloudflare Workers + D1 + Flutter） | M7, M29, M30, M31 | 是（内存 D1 / 假传输 / 假仓库） | 校区主页「快速匹配」选集合点 / 时间窗 / 距离 / 配速 / 人数上限后直接进房间详情，无需房间码；同校区范围重叠且未满员的最早池房间自动加入，否则当前用户创建新池；第一个匹配者持房主令牌、后续成员持成员令牌，成员只读且退出只释放名额；池与成员只存必要公开字段及令牌哈希，不存原始令牌 / 设备 ID / 账号；匹配与退出独立限流；未配置轻云时只弹说明；`dart analyze` 0 issue、Flutter 227 条与 Worker 14 条测试全过 |
| M33 | 跑步洞察（本周目标 + 个人纪录 + 配速趋势，借鉴 RunnerUp / OpenTracks） | M6, M9, M20, M28 | 是（本机记录 + SharedPreferences mock） | 记录页可设 5 / 10 / 20 / 30 / 50 km 每周目标并显示进度条 / 百分比 / 剩余或达成，可改可取消；个人纪录显示最远距离、跑满 1 km 的最快均速、最快 1 公里（数据不足显示「—」不编造）；详情页 ≥2 个有效分段显示后半程更快 / 更慢 / 持平、前后半程均速与最快公里；全部只读本机记录、不新增依赖 / 权限 / 上传；`dart analyze` 0 issue、Flutter 235 条测试全过 |
| M34 | 跑步距离目标 + 预计剩余时间（借鉴 RunnerUp 目标反馈） | M2, M8, M20, M22 | 是（SharedPreferences mock + 假定位流） | 跑步页可选 2 / 3 / 5 / 10 km 目标或不设目标，本机记住 `run_goal_km_v1`；开跑后实时显示「已跑 X / 目标 km」、百分比、进度条、「还差 X km」及按当前平均配速估算的剩余时间，达成后显示「目标已达成」；跑步中可改可取消，保存失败弹提示；无配速或已达成不编造预计；不新增依赖 / 权限 / 上传；`dart analyze` 0 issue、Flutter 241 条测试全过 |
| M35 | 目标配速提示（等待配速 / 稳定 / 快慢秒数，窄屏自适应） | M2, M8, M20, M22, M34 | 是（本机存储 + 假定位流 + 320×568 小屏） | 跑步页可选 5'00" / 5'30" / 6'00" / 6'30" / 7'00" 目标配速或不设，本机记住 `run_pace_goal_s_v1`；有平均配速后提示「配速稳定（±5 秒）/ 比目标快 X 秒/km / 比目标慢 X 秒/km」，无配速提示「等待配速」；可与距离目标同时使用，跑步中可改可取消；内容区可滚动、底部按钮固定、头部自适应缩放，320×568 不溢出；不新增依赖 / 权限 / 上传；`dart analyze` 0 issue、Flutter 244 条测试全过 |
| M36 | 分段配速差反馈（详情页 + 跑步页最新分段，纯本地） | M20, M22, M33 | 是（领域单测 + 详情页 / 假定位流 widget） | 跑步页每完成一公里追加「快 X 秒 / 慢 X 秒 / 与上公里持平」，首段不追加；详情页公里分段配速下方显示「比上一公里快 / 慢 X 秒 / 与上一公里持平」，首个有效分段不显示；按序号排序，时长为 0 的异常分段不参与比较；不新增依赖 / 权限 / 上传；`dart analyze` 0 issue、Flutter 247 条测试全过 |
| M37 | 快速匹配偏好记忆（预填上次范围，纯本地） | M32, M25 | 是（SharedPreferences mock + 假匹配器 widget） | 快速匹配 sheet 记住上次集合点 / 时间窗 / 距离范围 / 配速范围 / 人数上限（`quick_match_draft_v1`），再次打开自动预填，集合点不在当前校区回退第一个；点开始匹配时保存本次选择，偏好读写出错不阻塞匹配；非法值清洗回退默认；清除本地数据一并清除；不新增依赖 / 权限 / 上传；`dart analyze` 0 issue、Flutter 253 条测试全过 |
| M38 | 匹配池进度刷新（轻云查房 + 本机缓存同步） | M29, M32, M37 | 是（内存 D1 / 假云端传输 / 假仓库 widget） | 轻云匹配池房间详情显示「刷新匹配进度」，手动拉取最新人数与公开信息并更新本机房主 / 成员缓存（保留令牌）；提示已刷新 / 已是最新；404 清缓存并提示房间已不存在、隐藏刷新，410 / 429 / 网络 / 异常有提示且不改原信息；普通本机房间不显示；不新增 Worker 接口 / 数据表 / 依赖 / 个人信息上传；`dart analyze` 0 issue、Flutter 258 条测试全过 |
| M39 | 匹配池人数保护与解散提示（编辑下限 + Worker 校验 + 满员标识） | M32, M31, M38 | 是（内存 D1 / 假仓库 widget） | 编辑池房间人数上限不得低于已匹配人数并提示；Worker 拒绝 `max_members < joined_count`（400 `max_members_below_joined`）；满员池详情显示「已满员」；池房主退出改为「解散匹配池」并说明会移出已匹配成员，失败提示「解散失败」；关于页版本 1.0.0；`dart analyze` 0 issue、Flutter 261 条测试全过 |
| M40 | 匹配池详情自动刷新（前台每 20 秒 + 静默更新 + 生命周期暂停） | M38, M32 | 是（假刷新仓库 widget / 定时 pump） | 池详情前台每 20 秒自动刷新并静默更新人数；显示自动刷新提示；404 / 过期 / 限流停止自动刷新并提示，网络失败静默重试；切后台暂停、回前台立即刷新；手动刷新与自动刷新互斥；不新增接口 / 依赖 / 存储键 / 上传；`dart analyze` 0 issue、Flutter 264 条测试全过 |
| M41 | 快速匹配防重复进池（已有匹配池提示 + 回到当前池 / 重新匹配） | M32, M40 | 是（假仓库 widget） | 已有匹配时间窗内的池时点快速匹配先提示并可回到当前池；成员身份保持只读；可仍然重新匹配并保留原池；匹配窗结束 / 其他校区不拦截；不新增依赖 / 存储键 / 接口 / 上传；`dart analyze` 0 issue、Flutter 268 条测试全过 |
| M42 | 匹配池时间窗到期停止自动刷新（到期提示 + 恢复自动刷新） | M40, M41 | 是（假刷新仓库 widget / 可变时钟） | 匹配时间窗结束后不再自动请求并显示已结束提示；手动刷新仍可用；停留期间到期自动停表并切换提示；手动刷新或房主编辑得到新时间窗后恢复自动刷新；不新增依赖 / 接口 / 存储键 / 上传；`dart analyze` 0 issue、Flutter 271 条测试全过 |
| M43 | 快速匹配恢复默认（表单归零 + 清除本机偏好） | M37 | 是（SharedPreferences mock + 假匹配器 widget） | 快速匹配弹层点「恢复默认」后集合点 / 时间窗 / 距离 / 配速 / 人数回到默认，清空错误提示并删除本机 `quick_match_draft_v1`；提交中禁用；清除失败不阻塞；不新增依赖 / 权限 / 上传；`dart analyze` 0 issue、Flutter 272 条测试全过 |
| M44 | 清除本地数据补齐（目标 / 外观 / 校区缓存 / 导出文件） | M24, M33, M34, M35, M14 | 是（SharedPreferences mock + 假仓库 widget + 临时目录单测） | 确认弹窗说明更新；确认后同时清除跑步距离目标、目标配速、每周目标、外观偏好并恢复跟随系统、远程校区缓存并回到内置数据、删除 exports 导出目录；清理失败不阻塞其它项；不新增依赖 / 权限 / 接口 / 上传；`dart analyze` 0 issue、Flutter 274 条测试全过 |

**v1.1（逐步做）**：数据可视化（M9）、配速工具（M10）、轨迹导出 GPX（M11）、局域网房间发现（M12）、房间二维码（M13）、校区数据远程更新（M14）、房间二维码图片分享（M15）、蓝牙 BLE 前台发现（M16）、集合点到场确认（M17）、当前房间快捷入口（M18）、房间文字邀请分享（M19）、跑步公里分段（M20）、跑步摘要分享（M21）、跑步页实时分段提示（M22）、复制房间码（M23）、外观设置（M24）、创建房间预填（M25）、详情页删除记录（M26）、记录按月分组（M27）、累计统计（M28）、轻云房间（M29，Cloudflare Workers + D1）与匿名限流（M30）均已完成。后续增量 M31 补上房间信息编辑（本机 + 轻云房主），M32 补上自动匹配池（像游戏匹配一样自动进房），M33 借鉴 RunnerUp / OpenTracks 补上跑步洞察（本周目标、个人纪录、分段趋势），M34 补上跑步距离目标与预计剩余时间，M35 补上目标配速提示（与距离目标可同时使用，跑步页内容可滚动、按钮固定、窄屏自适应），M36 补上分段配速差反馈（跑步页最新分段 + 详情页每段快慢），M37 补上快速匹配偏好记忆（下次匹配自动预填上次范围），M38 补上匹配池进度刷新（详情页手动刷新最新人数并同步本机缓存），M39 补上匹配池人数保护与解散提示（编辑不能低于已匹配人数、满员标识、解散文案），M40 补上匹配池详情自动刷新（前台每 20 秒拉最新进度、后台暂停、失败静默重试），M41 补上快速匹配防重复进池（已有活跃池先提示，可回到当前池或重新匹配），M42 补上匹配池时间窗到期停止自动刷新（只匹配中轮询，到期提示，新时间窗恢复），M43 补上快速匹配恢复默认（一键归零范围并清除本机偏好），M44 补上清除本地数据补齐（同时清目标、外观偏好、校区缓存与导出文件）。剩余仅真机 / 部署验收项：实际部署 Worker 并做两台设备跨网络联调（含自动匹配池）、两台真机 BLE 互通、4 个校区 OSM 集合点实地核验。

---

## 7. UI 落地

### 7.1 四档字号（唯一 type scale）

| token | 字号 / 行高 | 字重 | 用途 |
|---|---|---|---|
| display | 28 / 34 | 600 | 页面大标题、跑步大数字 |
| title | 20 / 26 | 600 | 区块标题、弹层标题 |
| body | 17 / 24 | 400 | 正文、列表项、按钮文字 |
| caption | 13 / 18 | 400 | 辅助信息、距离、tab 标签 |

其它任何地方不得出现新字号。字体走系统默认（iOS SF / Android Roboto）。

### 7.2 色板 token（语义色，深浅两套；无渐变、无红）

| token | light | dark | 用途 |
|---|---|---|---|
| bg | #FFFFFF | #0B0B0C | 页面背景 |
| bgSecondary | #F4F4F5 | #1C1C1E | 分组底、输入框底 |
| separator | #E5E5EA | #2C2C2E | 0.5 pt 分隔线 |
| textPrimary | #0A0A0B | #F5F5F7 | 主文字 |
| textSecondary | #6B6B70 | #9C9CA3 | 次级 |
| textTertiary | #A1A1A6 | #6B6B70 | 三级 / 占位 |
| accent | #2563EB | #6B8AFD | 唯一主色：主按钮、选中、关键操作 |
| onAccent | #FFFFFF | #FFFFFF | 主按钮文字 |
| scrim | 黑 40% | 黑 60% | sheet 遮罩 |

- 主色只用于：主按钮、选中态（✓）、链接式操作；不大面积铺。
- 没有红色：危险操作（清除数据）用 textPrimary 加粗 + 二次确认 sheet。
- 阴影只给 sheet / 浮层，普通页面不加投影。

### 7.3 间距 / 圆角 / 触控

- `space-1 = 8`、`space-2 = 16`、`space-3 = 24`、`space-4 = 32`；页面左右固定 16；区块间距 24；列表行上下 8；行高 ≥ 44。
- 圆角：`radius-s = 8`（按钮 / 输入框）、`radius-l = 16`（sheet 顶、地图容器）。
- 最小触控 44×44；所有页面读 `MediaQuery.padding` 安全区。

### 7.4 图标

- 单一家族：**CupertinoIcons**（内置 `cupertino_icons`，SF Symbols 风格）。不用 emoji。
- 尺寸：工具栏 / tab 24，列表行内 20；不混用其它图标库。
- 映射：位置 `location`、校区 `graduationcap`、地图 `map`、记录 `chart_bar`、设置 `settings`、搜索 `search`、加号 `plus`、返回 `chevron_back`、关闭 `xmark`、对勾 `checkmark`。

### 7.5 核心页面线框

**A. 定位页（tab「约跑」，未确认校区）**

```
[safe area]
约跑                                  (display 28)
──────────────────────────────
纬度 23.039200°N
经度 113.384500°E        ±12 m        (body + caption)
[ 重新定位 ]                           (次要按钮)

附近校区                               (title 20)
广州大学 · 大学城校区          120 m ✓
华南师范大学 · 大学城校区       460 m
广州美术学院 · 大学城校区       780 m
都不是？搜索校区 →                      (caption 链接)

[ tab bar ]  约跑   记录   设置
```

**B. 确认 sheet**（底部弹层，圆角 16，有阴影）

```
广州大学 · 大学城校区
距你约 120 m（定位精度 ±12 m）
[ 在此校区约跑 ]                       (accent 主按钮，44)
```

**C. 校区主页**

```
‹ 切换校区    广州大学 · 大学城校区     (title)
──────────────────────────────
[ 地图：中心圈 + 集合点 marker ]       (radius-l)
集合点
· 田径场
· 图书馆前广场

[ 创建房间 ]   [ 输入房间码加入 ]
[ 开始跑步 ]                           (accent 主按钮)
```

**D. 创建房间 sheet**：集合点 / 出发时间 / 距离（可选）/ 配速（可选）/ 人数上限（默认 4）/ 备注 → 「创建」→ 显示 6 位房间码（display 字号）。

**E. 房间详情**：房间码（display）/ 校区 + 集合点 / 出发时间 / 距离 · 配速 / 人数 / 备注 / 「退出房间」。

**F. 跑步页**：三列大数字 `0.00 km` · `00:00` · `6'00"`（display 28）+ 小地图 polyline + 「暂停」「结束」（结束二次确认）。

**G. 记录 / 设置**：记录列表（日期 + 距离 + 时长）；设置：已确认校区（切换 / 重置）、清除本地数据、关于（项目性质 + 红线 + 署名）。

### 7.6 空状态规则

| 场景 | 呈现（标题 + 至多一行） | 主操作 |
|---|---|---|
| 未定位 | 还没有定位 | 获取定位 → 权限说明 |
| 权限被拒 | 未开启定位权限 | 去设置 |
| 系统定位关闭 | 定位服务已关闭 | 打开设置 |
| 定位失败 / 超时 | 定位失败 | 重试 · 搜索校区 |
| 无候选 | 附近没有已收录校区 | 搜索校区 |
| 没有跑步记录 | 还没有跑步记录 | 开始一次跑步 |
| 没有房间 | 还没有房间 | 创建房间 · 加入 |
| 搜索无结果 | 没有找到这个校区 | 无（可重输） |

规则：不编造数字；空状态只有一个标题 + 一个主操作，不塞长文。

---

## 8. pubspec / CI / iOS 边界

### 8.1 依赖（v1.0 最少）

```yaml
dependencies:
  flutter: {sdk: flutter}
  cupertino_icons: ^1.0.8
  flutter_map: ^8.4.0        # 首次 pub get 后已锁 pubspec.lock
  latlong2: ^0.10.1
  geolocator: ^14.2.0
  shared_preferences: ^2.5.6
  path_provider: ^2.1.6
  uuid: ^4.7.0
  share_plus: ^13.3.1       # M11 GPX 导出：调系统分享面板，不上传
  qr_flutter: ^4.1.0        # M13 房间二维码展示
  mobile_scanner: ^7.5.1    # M13 扫码加入（仅本地识别）
  bluetooth_low_energy: ^6.2.1  # M16 蓝牙前台近场发现（广播 + 只读 GATT 特征）
dev_dependencies:
  flutter_test: {sdk: flutter}
  flutter_lints: ^6.x
```

- 不引状态管理库：`ChangeNotifier` / `ValueNotifier` 够了。版本号以实际 `flutter pub add` 写入的为准。
- 不引 `permission_handler`：`geolocator` 自带定位权限请求；BLE 使用 `bluetooth_low_energy` 自带 `authorize()`（仅 Android 调用），不额外引权限库。

### 8.2 GitHub Actions 打 APK

`.github/workflows/android.yml`，push main / PR / tag 触发：
1. checkout → setup-java（Temurin 17）→ subosito/flutter-action（3.47.5，开 cache）
2. `flutter pub get` → `dart run tool/validate_campus_data.dart` → `flutter analyze` → `flutter test --timeout 30s`
3. `flutter build apk --release --split-per-abi --target-platform android-arm64`（只构建 arm64-v8a）
4. `actions/upload-artifact` 上传 `*arm64-v8a*.apk`

签名：Secrets 里放 `ANDROID_KEYSTORE_BASE64`、`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`；workflow 解码生成 `key.properties`（永不进仓库）。没有 secrets 时回退 debug 签名，artifact 名标 `debug-signed`。

`.gitignore` 已排除 `key.properties`、`*.jks`、`*.keystore`、`local.properties`。

### 8.3 iOS 第一版边界

- 只承诺 Android APK 能直接分发。
- iOS 没有「一键安装」：要 Mac + Xcode 自签；免费 Apple ID 的 7 天过期限制写进 README；不承诺普通用户零门槛。
- iOS 后台 BLE 限制（R1）写进 README；CI 不跑 iOS 构建。M16 已接入 `bluetooth_low_energy`：Android 声明 `BLUETOOTH_SCAN`（`neverForLocation`）/ `ADVERTISE` / `CONNECT` 与旧版 `BLUETOOTH` / `BLUETOOTH_ADMIN`（maxSdk 30），iOS 添加 `NSBluetoothAlwaysUsageDescription`；BLE 仅前台、只在房间详情页手动开启共享或附近房间页手动搜索时使用，不后台扫描。

---

## 9. 下一步

**已完成 M1 → M8（v1.0 蓝图）→ M9（数据可视化）→ M10（配速工具）→ M11（记录详情 + 导出 GPX）→ M12（局域网房间发现）→ M13（房间二维码 + 扫码加入）→ M14（校区数据远程更新）→ M15（房间二维码图片分享）→ M16（蓝牙 BLE 前台发现）→ M17（集合点到场确认）→ M18（当前房间快捷入口）→ M19（房间文字邀请分享）→ M20（跑步公里分段）→ M21（跑步摘要分享）→ M22（跑步页实时分段提示）→ M23（复制房间码）→ M24（外观设置）→ M25（创建房间预填）→ M26（详情页删除记录）→ M27（记录按月分组）→ M28（累计统计）→ M29（轻云房间 · Cloudflare Workers + D1）→ M30（轻云房间匿名限流）→ M31（房间信息编辑 · 本机 + 轻云房主）→ M32（自动匹配池 · Workers + D1 + Flutter）→ M33（跑步洞察 · 本周目标 / 个人纪录 / 分段趋势）→ M34（跑步距离目标 · 进度 / 预计剩余时间）→ M35（目标配速提示 · 快慢反馈 / 小屏适配）→ M36（分段配速差 · 最新分段 / 详情页每段快慢）→ M37（快速匹配偏好记忆 · 预填上次范围）→ M38（匹配池进度刷新 · 手动拉最新人数 / 同步缓存）→ M39（匹配池人数保护与解散提示 · 编辑下限 / 满员标识）→ M40（匹配池详情自动刷新 · 前台每 20 秒 / 静默更新）→ M41（快速匹配防重复进池 · 已有池提示 / 回到当前池）→ M42（匹配池时间窗到期停止自动刷新 · 到期提示 / 恢复）→ M43（快速匹配恢复默认 · 表单归零 / 清除偏好）→ M44（清除本地数据补齐 · 目标 / 外观 / 校区缓存 / 导出文件）。** 假数据可跑。

- M5 验收：校区主页 OSM 底图 + 固定 attribution 可见；中心圈按 `radius_m`（米）绘制；集合点 marker 与集合点列表一一对应（4 个校区各 1–2 个 OSM 待核验集合点）；`dart analyze` 0 issue、全部测试通过。
- M5 备注：默认瓦片源 `https://tile.openstreetmap.de/{z}/{x}/{y}.png`（当前网络实测 `tile.openstreetmap.org` 超时），可用 `--dart-define=OSM_TILE_URL=...` 换成其它合规 OSM 瓦片源；不接商业地图瓦片。Android 已声明 `INTERNET` 权限。
- M6 验收：记录 tab / 校区主页「开始跑步」→ 前台定位流；走 / 跑 ~100 m、30 s 保存后距离 0.10 km、配速 5'00"（单测用 +0.0009° 纬度 ≈ 100.08 m）；记录列表可见，左滑确认删除；设置页清除本地数据后记录同步消失；`dart analyze` 0 issue、78 条测试全过。
- M6 备注：跑步页含三列大数字 + 轨迹小地图（OSM 底图与署名复用同一套配置）+ 暂停 / 继续 / 结束；确认「结束跑步？」期间自动暂停计时；暂停期间不接收点，继续后首点只作新段起点；数据存 `<app documents>/runs/<runId>.json`（`schema_version: 1`），损坏的单个文件读取时跳过；应用前后台切换无后台定位（仅前台记录，页面有说明）。

- M7 验收：校区主页「创建房间」填集合点 / 出发时间 / 可选距离与配速 / 人数上限（默认 4，2–20）/ 备注 → 生成 6 位房间码并进详情；详情字段齐全；「输入房间码加入」非法码（非 6 位数字）/ 未找到 / 已过期分别提示，有效码进详情；「退出房间」确认后本机记录删除；创建 24 h 后过期（输入码提示「房间已过期」，详情仍可查看并标「已过期」）；`dart analyze` 0 issue、98 条测试全过。
- M7 备注：v1.0 为纯本地演示，`RoomRepository` 接口 + `LocalRoomRepository`（SharedPreferences `rooms_v1` + 匿名 `device_id_v1`）；房间不联网、不收集成员身份信息，详情固定显示「1 / maxMembers 人」与本地演示说明；设置页「清除本地数据」同时清房间与设备 ID。云端/BLE 房间与真实成员列表留待后续里程碑。

- M8 验收：`.github/workflows/android.yml` 在 push main / PR / tag `v*` / 手动触发时跑校区数据校验、`flutter analyze`、`flutter test`、`flutter build apk --release --split-per-abi` 并上传 APK artifact；未配签名 Secrets 时回退 debug 签名且 artifact 名标 `debug-signed`；`dart run tool/validate_campus_data.dart` 通过；`dart analyze` 0 issue、98 条测试全过；README 补齐 APK 下载、签名、CI 与 iOS 边界说明。
- M8 备注：签名 Secrets 为 `ANDROID_KEYSTORE_BASE64` / `KEYSTORE_PASSWORD` / `KEY_ALIAS` / `KEY_PASSWORD`，workflow 解码生成 `android/app/upload-keystore.jks` 与 `android/key.properties`（永不进仓库）；`android/app/build.gradle.kts` 检测到 `android/key.properties` 时用 release 签名，否则回退 debug 签名。CI 只构建 Android，不跑 iOS。

- M9 验收：记录 tab 有记录时顶部显示「本周 / 本月」汇总（距离 + 次数 · 时长）和「近 7 天」距离柱状图；本周按本地时区周一 00:00 起算，本月按自然月，近 7 天含今天并按本地自然日合并；空列表保持「还没有跑步记录」空状态、不显示零统计；新增 `test/run_stats_test.dart`，`dart analyze` 0 issue、105 条测试全过。
- M9 备注：统计为纯函数 `lib/features/run/domain/run_stats.dart`，不改动记录的存储结构；柱状图只用 accent / bgSecondary 与 8 的倍数高度，无新依赖、无图表库；`RunListPage` 支持注入 `clock` 便于固定日期测试。后续 v1.1 候选：配速工具、二维码（等房间能跨设备加入再议）、BLE / 局域网 / 轻云房间。

- M10 验收：记录页右上角「配速工具」入口（空记录状态也可见）进入独立配速页；算配速（距离 + 用时 → 配速）、算用时（距离 + 目标配速 → 预计用时）、算距离（用时 + 目标配速 → 可跑距离）三模式实时计算；例如 5 km + 25:00 → `5'00"`，5 km + 5'30"/km → `27:30`，30:00 + 6'00"/km → `5.00 km`；空输入显示占位不报错，分 / 秒超出 0–59 或距离 ≤ 0 给出提示并回占位；切换模式保留已填输入；新增 `test/pace_calculator_test.dart`，`dart analyze` 0 issue、112 条测试全过。
- M10 备注：计算为纯函数 `lib/features/run/domain/pace_math.dart`（不合法返回 null）；页面 `lib/features/run/presentation/pace_calculator_page.dart` 只用现有 token（无红色、无新依赖、无新权限、不存储输入）；`TabPageScaffold` 增加可选 `trailing`，记录页标题右侧放入口。后续 v1.1 剩余项：BLE 前台发现、局域网、轻云房间、二维码。

- M11 验收：记录列表点击一条记录进入详情页，显示日期、距离 / 时长 / 配速、轨迹地图（OSM 底图 + polyline + 署名）与轨迹点数；点「导出 GPX」生成 GPX 1.1 文件（`<?xml ...?>`、`<gpx version="1.1" creator="campus-run-match">`、每个轨迹点含 6 位小数 WGS-84 `lat` / `lon` 与 UTC `<time>`，不补造点），写 `<app documents>/exports/run_<id>.gpx` 后调系统分享；无轨迹点的记录显示占位且按钮不可用；导出失败弹提示。新增 `test/gpx_test.dart` 7 条，`dart analyze` 0 issue、119 条测试全过。
- M11 备注：纯函数 `lib/features/run/domain/gpx.dart`（含 XML 转义与安全文件名）；导出封装 `lib/features/run/data/run_gpx_exporter.dart`（`ShareGpxExporter`，测试可注入假导出器）；新增依赖 `share_plus`（仅系统分享，不联网上传；iPad 分享以按钮位置为锚点）。后续 v1.1 剩余项：BLE 前台发现、局域网、轻云房间、二维码。

- M12 验收：房间详情页点「共享给附近设备」开启（再点停止 / 退出页面自动停止），同一 Wi-Fi 下另一台设备从校区主页「附近房间（局域网）」能看到房间并按出发时间排序；点进详情只读显示房间码 / 校区 / 集合点 / 出发时间 / 距离 · 配速 / 人数 / 备注，底部「关闭」返回；UDP probe / offer 协议对 app、版本、类型、房间码、人数、距离、时间、长度做校验，坏包 / 超长包忽略；无设备 ID 外泄；共享开启失败或搜索失败有文案提示不崩溃；新增 `test/lan_room_test.dart` 10 条，`dart analyze` 0 issue、129 条测试全过。
- M12 备注：协议与传输 `lib/features/room/domain/lan_room_protocol.dart`、`lib/features/room/data/lan_transport.dart`（`LanTransport` 可注入内存假网络）、`lan_room_announcer.dart`、`lan_room_finder.dart`；只在房间详情页前台且用户手动开启时监听固定 UDP 端口 45454，发现端用临时端口广播 probe、共享端单播回 offer；发现页 2.5 s 收集结果。iOS 已加 `NSLocalNetworkUsageDescription`，Android 沿用 `INTERNET`；校园网 AP 隔离 / 访客网络可能发现不到。剩余 v1.1：BLE 前台发现、轻云房间、二维码。

- M13 验收：本地房间详情页底部点「显示房间二维码」进入二维码页，显示白底黑码二维码（载荷为 `campusrun:room:1:` + 局域网 offer JSON，不含设备 ID）、房间码与出发信息；校区主页「扫码加入」用相机识别有效二维码后进入只读远程详情（房间码 / 校区 / 集合点 / 出发时间 / 距离 · 配速 / 人数 / 备注 + 底部「关闭」，无退出房间 / 共享 / 二维码按钮）；扫到非房间二维码提示「不是有效的房间二维码」、过期房间提示「房间已过期」，均停留扫码页不跳转；新增 `test/room_qr_test.dart` 6 条，`dart analyze` 0 issue、135 条测试全过。
- M13 备注：二维码载荷编码 / 解码在 `lib/features/room/domain/room_qr.dart`（复用 `lan_room_protocol.dart` 的 offer 格式与校验，过期在扫码页判定）；页面 `room_qr_page.dart`（`qr_flutter`，用 `AppColors.qrBackground / qrForeground` 固定白底黑码，避免深色主题反色不可扫）、`scan_room_qr_page.dart`（`mobile_scanner`，可注入 `scannerBuilder` 测试，仅本地识别、不保存照片、不依赖网络）；`AppColors` 新增 `qrBackground` / `qrForeground` token。Android 新增 `CAMERA` 权限与 `android.hardware.camera`（`required=false`），iOS 新增 `NSCameraUsageDescription`。剩余 v1.1：BLE 前台发现（需真机）、轻云房间（需先定后端方案）。

- M14 验收：启动先显示内置或较新的本地缓存校区数据，后台静默 GET GitHub raw `assets/data/campuses.json`（User-Agent + `If-None-Match`，5 s 总超时，512 KB 上限）：收到 304 保持当前数据；200 经 `CampusDataset.decode` 校验通过后写缓存并刷新当前校区列表；断网 / 超时 / 非 200 / 非法 JSON 均静默回退本地数据，不崩溃；设置页「校区数据」显示 `内置 · 日期` / `已更新 · 日期`，点按可手动检查并提示「校区数据已更新 / 已是最新版本 / 更新失败」。新增 `test/campus_remote_data_test.dart` 5 条（含本地 `HttpServer` 验证 304 / ETag / 500），`dart analyze` 0 issue、140 条测试全过。
- M14 备注：请求 `lib/features/campus/data/campus_remote_fetcher.dart`（纯 `dart:io`，不新增依赖）、缓存 `campus_data_cache.dart`（SharedPreferences `campus_data_body_v1` / `campus_data_etag_v1`，读取时重新校验）、编排 `campus_data_updater.dart`；`CampusSelectionController` 增加可空 `updater`（不注入就不联网，测试不受影响），生产在 `HomeShell` 默认注入；`AppConfig.campusDataUrl` 可用 `--dart-define=CAMPUS_DATA_URL=...` 覆盖。只拉公开校区 JSON，不上传设备 / 用户信息。剩余 v1.1：BLE 前台发现（需真机）、轻云房间（需先定后端方案）。

- M15 验收：本地房间二维码页新增「分享二维码图片」按钮，将当前二维码（`campusrun:room:1:` + 局域网 offer JSON，不含设备 ID）渲染为 1024×1024 白底黑码 PNG（四边留白 128 px），写到 `<app documents>/exports/room_<code>.png` 后调用系统分享面板（`image/png`，主题含房间码与校区名，iPad 以按钮位置为锚点）；成功后提示「生成白底黑码 PNG，可通过系统分享发送或保存。」，生成 / 分享失败提示「分享失败，请重试。」且可再次点击重试、不崩溃；原有二维码展示、说明文案与 `test/room_qr_test.dart` 保持通过；新增 `test/room_qr_share_test.dart` 4 条（含真实 PNG 头与 IHDR 1024×1024 校验、导出文件路径 / 字节 / 分享参数、页面成功与失败重试），`dart analyze` 0 issue、144 条测试全过。
- M15 备注：纯函数与渲染 `lib/features/room/domain/room_qr_image.dart`（`roomQrImageSize=1024`、`roomQrImageMargin=128`、`roomQrFileName` 把非 `[0-9A-Za-z_-]` 替换为 `_`、`renderRoomQrPng` 用 `QrPainter` + `toImage` 输出 PNG，非法数据 / 尺寸抛 `ArgumentError`）；导出封装 `lib/features/room/data/room_qr_exporter.dart`（`RoomQrExporter` 接口 + `ShareRoomQrExporter`，可注入 `directoryProvider` / `shareInvoker` 测试，不新增依赖）；二维码页 `room_qr_page.dart` 改为 StatefulWidget，可注入 `exporter` / `pngRenderer`，颜色取 `AppColors.qrForeground / qrBackground`。只写本机 exports 并调系统分享，PNG 只含房间二维码数据，不包含设备 ID、不上传。剩余 v1.1：BLE 前台发现（需真机）、轻云房间（需先定后端方案）。

- M16 验收：本地房间详情页点「共享给附近设备」同时启动局域网 UDP 与蓝牙 BLE 前台广播（任意一路成功即显示共享中，两路都失败才提示「共享失败：请确认已连接 Wi-Fi、开启蓝牙，并允许附近设备权限。」；再点或退出页面同时停止两路）；校区主页「附近房间」同时搜索同一 Wi-Fi 与附近蓝牙房间，只保留当前校区且未过期的房间，合并去重按出发时间排序并标注「Wi-Fi / 蓝牙」来源；点进详情为只读远程详情，底部提示「来自附近设备（局域网 / 蓝牙）…」；蓝牙广播只暴露自定义 Service UUID（`6d2f6a1e-7b3c-4c8e-9f42-0a1b2c3d4e5f`），完整房间 offer 放在只读 GATT 特征（`6d2f6a1f-7b3c-4c8e-9f42-0a1b2c3d4e5f`）中，单次读取上限 480 字节，超长备注自动截断；offer 不含设备 ID；新增 `bluetooth_low_energy` 依赖、Android 蓝牙权限与 iOS `NSBluetoothAlwaysUsageDescription`；新增 `test/ble_room_test.dart` 9 条，`dart analyze` 0 issue、153 条测试全过。
- M16 备注：协议 `lib/features/room/domain/ble_room_protocol.dart`（复用 `lan_room_protocol.dart` 的 offer 校验，`encodeBleRoomOffer` / `decodeBleRoomOffer`，`bleMaxOfferBytes = 480`）；传输抽象 `lib/features/room/data/ble_room_transport.dart`（`BleRoomTransport` 可注入内存假传输，`PlatformBleRoomTransport` 封装 `bluetooth_low_energy`：Android 申请权限后广播 / 扫描，扫描端连接后读特征再断开，单设备失败不影响其它设备）；广播端 `ble_room_announcer.dart`（`BluetoothBleRoomAnnouncer`，失败清理）；发现端 `ble_room_finder.dart`（`BleNearbyRoomFinder`，按校区 / 过期过滤去重排序，来源 `NearbyRoomSource.ble`）与 `composite_nearby_room_finder.dart`（局域网 + 蓝牙合并，任一路成功即可）；`LanRoom` 新增默认 `source = NearbyRoomSource.lan`。权限：Android `BLUETOOTH_SCAN`（`neverForLocation`）/ `ADVERTISE` / `CONNECT` + 旧版 `BLUETOOTH` / `BLUETOOTH_ADMIN`（maxSdk 30）+ `android.hardware.bluetooth_le`（`required=false`），`minSdk` 沿用 Flutter 默认 24；iOS 添加 `NSBluetoothAlwaysUsageDescription`。仍只做前台、手动开启，不后台扫描；蓝牙不参与定位。**待办：两台真机（Android / iOS）互通验证**；剩余 v1.1：轻云房间（需先定后端方案）。

- M17 验收：本地房间详情页在集合点有坐标时显示「到场确认」：点按后单次定位（`LocationFix.normalized()` 自动把 GCJ-02 转 WGS-84），在集合点 150 米内则记录「已到场 · 时间」并写本机，按钮变为「重新确认到场」；超出范围提示「距离集合点约 X 米，进入 150 米内再确认。」；权限被拒 / 定位服务关闭 / 超时 / 其它失败分别提示，不崩溃；重新打开房间仍显示已到场时间；远程只读房间与无集合点坐标时不显示到场确认；退出房间或设置「清除本地数据」一并删掉到场记录；新增 `test/room_arrival_test.dart` 5 条，`dart analyze` 0 issue、158 条测试全过。
- M17 备注：纯函数 `lib/features/room/domain/arrival_check.dart`（`arrivalRadiusM = 150`、`evaluateArrival` 复用 `haversineMeters`、`formatArrivalDistance`）；本机记录 `lib/features/room/data/room_arrival_store.dart`（`RoomArrivalStore` 接口 + `SharedPreferencesRoomArrivalStore`，键前缀 `room_arrival_v1_`，可注入测试）；`RoomDetailPage` 新增可选 `spotCoordinate` / `locationService` / `arrivalStore`，沿用现有定位权限不新增权限；`CampusHomePage`（创建房间）与 `JoinRoomPage`（输入房间码）从校区数据取集合点坐标传入；`LocalRoomRepository.clear()` 同步清理 `room_arrival_v1_` 键；`RoomDetailPage` 退出房间时也清理该房间的到场键。到场确认只是本机弱校验，不上传、不同步给其他成员，也不做服务端核验；剩余 v1.1：轻云房间（需先定后端方案）。

- M18 验收：校区主页读取本机房间后，只显示当前校区未过期的房间（按出发时间从早到晚排序），展示「当前房间」标题、房间码、集合点与出发时间；点按卡片进入房间详情，退出房间返回后卡片自动消失；创建房间 / 输入房间码返回后列表自动刷新；无房间或读取失败时不显示区块、不崩溃，原「创建房间 / 输入房间码加入 / 附近房间 / 扫码加入 / 开始跑步」入口不受影响；新增 `test/active_room_test.dart` 3 条，`dart analyze` 0 issue、161 条测试全过。
- M18 备注：纯函数 `lib/features/room/domain/active_rooms.dart`（`activeRoomsForCampus`）；区块 `lib/features/room/presentation/active_rooms_section.dart`（`ActiveRoomsSection`，可注入仓库 / 时钟 / 定位服务，请求带序号防止旧请求回写，读取失败静默隐藏）；`CampusHomePage` 改为 StatefulWidget 以支持 `_roomReloadToken` 刷新，新增可选 `clock`，创建 / 加入房间返回后刷新；只读本机 `RoomRepository`，不新增依赖、权限或后端，不收集任何身份信息；剩余 v1.1：轻云房间（需先定后端方案）。

- M19 验收：本地房间详情页显示「分享房间信息」按钮，点按生成邀请文字并交给系统分享（含房间码、校区、集合点、出发时间、距离 · 配速、人数、备注；不含 `hostDeviceId` / 房间内部 ID）；成功后显示「已生成房间邀请文字，可通过系统分享发送。」，失败显示「分享失败，请重试。」可再点重试；空备注不输出备注行；远程只读房间不显示该按钮；原有房间详情、退出房间、到场确认、二维码入口测试保持通过；新增 `test/room_invite_share_test.dart` 4 条，`dart analyze` 0 issue、165 条测试全过。
- M19 备注：邀请文字纯函数 `lib/features/room/domain/room_invite.dart`（`buildRoomInviteText`，复用 `room_text.dart` 时间与距离 · 配速格式）；分享封装 `lib/features/room/data/room_invite_sharer.dart`（`RoomInviteSharer` 接口 + `ShareRoomInviteSharer`，复用已有 `share_plus`，可注入 `shareInvoker` 测试；iPad 以按钮位置为锚点）；`RoomDetailPage` 新增可选 `inviteSharer` 与 `share-room-text` 按钮、`room-invite-hint` / `room-invite-error` 提示；仅调起系统分享面板，不上传、不落盘；剩余 v1.1：轻云房间（需先定后端方案）。

- M20 验收：跑步中累计距离每满 1 公里生成一条分段（跨整公里按位移比例插值有效用时，暂停期间不计时，未满 1 公里不计分段）；结束后保存到本机记录的 `splits` 数组；跑步记录详情有分段时显示「公里分段」列表（`第 1 公里` + 用时即配速），旧记录没有 `splits` 时仍可读取且不显示该区；无新增权限、依赖与上传；新增 `test/run_splits_test.dart` 6 条，`dart analyze` 0 issue、171 条测试全过。
- M20 备注：分段模型 `RunSplit` 与可选 `splits` 字段在 `lib/features/run/domain/run_session.dart`（`schema_version` 保持 1，旧 JSON 兼容，`splits` 非列表 / 非法项抛 `FormatException`）；纯计算 `lib/features/run/domain/run_split_accumulator.dart`（`RunSplitAccumulator`，`addSegment` / `syncElapsed`）；`RunTrackingController` 在有效位移累计时记录分段、暂停后 `syncElapsed` 不跨暂停计距离，完成时写入记录；`RunDetailPage` 显示分段列表；不修改 GPX 导出格式；剩余 v1.1：轻云房间（需先定后端方案）。

- M21 验收：跑步记录详情页新增「分享文字摘要」，生成含日期、距离、时长、平均配速与公里分段的文字（不含轨迹坐标 / 轨迹点 / 内部 ID）并调起系统分享面板；无轨迹点的记录按钮仍可用；成功后显示「已生成跑步摘要文字，可通过系统分享发送。」，失败显示「分享失败，请重试。」可再次点击重试；默认说明「只分享文字摘要（日期 / 距离 / 时长 / 配速 / 分段），不含轨迹坐标。」；原有详情页 / GPX 导出 / 公里分段测试保持通过；新增 `test/run_summary_share_test.dart` 4 条，`dart analyze` 0 issue、175 条测试全过。
- M21 备注：摘要纯函数 `lib/features/run/domain/run_summary.dart`（`buildRunSummaryText`，复用 `RunSession` 格式化与 `formatRunPace`）；分享封装 `lib/features/run/data/run_summary_sharer.dart`（`RunSummarySharer` 接口 + `ShareRunSummarySharer`，复用已有 `share_plus`，可注入 `shareInvoker` 测试；iPad 以按钮位置为锚点）；`RunDetailPage` 新增可选 `summarySharer`、`share-run-summary` 按钮与 `run-summary-hint` / `run-summary-error` / `run-summary-default` 提示；仅调起系统分享面板，不上传、不落盘；剩余 v1.1：轻云房间（需先定后端方案）。

- M22 验收：跑步页运行中跑满整公里后状态行显示最近完整分段（`第 X 公里 · 配速`，key `run-latest-split`）；暂停时优先显示暂停提示；未满 1 公里不显示；保存后的 `splits` 与详情页「公里分段」一致；原有跑步流程 / 暂停 / 分段测试保持通过；扩展 `test/run_splits_test.dart` 断言，`dart analyze` 0 issue、175 条测试全过。
- M22 备注：仅在 `lib/features/run/presentation/run_tracking_page.dart` 读取 `RunTrackingController.splits` 最后一项并复用 `formatRunPace`，不改变记录格式、不新增依赖或权限；剩余 v1.1：轻云房间（需先定后端方案）。

- M23 验收：本地房间详情页底部显示「复制房间码」按钮，点按后把当前 6 位房间码写入系统剪贴板并显示「已复制房间码。」；复制失败显示「复制失败，请重试。」且不崩溃；远程只读房间不显示该按钮；原有房间详情 / 分享 / 二维码 / 局域网 / 蓝牙 / 到场确认测试保持通过；新增 `test/room_code_copy_test.dart` 4 条，`dart analyze` 0 issue、179 条测试全过。
- M23 备注：复制封装 `lib/features/room/data/room_code_copier.dart`（`RoomCodeCopier` 接口 + `ClipboardRoomCodeCopier`，用 Flutter 内置 `Clipboard.setData`，不新增依赖）；`RoomDetailPage` 新增可选 `codeCopier`、`copy-room-code` 按钮与 `copy-room-hint` / `copy-room-error` 提示；仅写本机剪贴板，不上传；剩余 v1.1：轻云房间（需先定后端方案）。

- M24 验收：设置页新增「外观」行，显示当前偏好「跟随系统 / 浅色 / 深色」，点按弹出选择面板；选择后全站主题立即切换并写入本机 `appearance_v1`，下次启动恢复；系统为深色时保存的浅色偏好可强制浅色主题；无法识别的缓存值回退跟随系统；取消选择不改变当前偏好；原有设置页 / 三 tab / 清除本地数据测试保持通过；新增 `test/appearance_test.dart` 4 条，`dart analyze` 0 issue、183 条测试全过。
- M24 备注：状态 `lib/core/theme/appearance_controller.dart`（`AppAppearance` 枚举 + `AppearanceStore` SharedPreferences + `AppearanceController`，沿用现有 ChangeNotifier 模式）；`CampusRunApp` 改为 StatefulWidget 持有控制器，在 `CupertinoApp.builder` 中按偏好重置 `MediaQuery.platformBrightness` 并套用 `AppTheme.light / dark`；`HomeShell` / `SettingsPage` 增加可选 `appearanceController`，测试未注入时不显示该行；只改本机主题偏好，不新增依赖、权限与上传；剩余 v1.1：轻云房间（需先定后端方案）。

- M25 验收：成功创建房间后，再次打开创建房间 sheet 自动预填上次的集合点、人数上限、距离、配速与备注；上次集合点在新校区数据中不存在时回退第一个集合点，非法人数限制回退默认 4；草稿读取或保存失败时仍可正常打开并创建房间；设置页「清除本地数据」一并删除房间草稿；原有创建房间 / 房间详情流程测试保持通过；新增 `test/room_draft_test.dart` 5 条，`dart analyze` 0 issue、188 条测试全过。
- M25 备注：草稿模型与存储 `lib/features/room/data/room_draft_store.dart`（`RoomDraft` + `RoomDraftStore` 接口 + `SharedPreferencesRoomDraftStore`，键 `room_draft_v1`，读取时宽松清洗非法字段）；`showCreateRoomSheet` 改为先在 sheet 外异步读草稿再打开，`_CreateRoomSheet` 在 `initState` 预填，创建成功后保存草稿（失败不阻塞）；`LocalRoomRepository.clear()` 同步清理草稿键；只存本机、不上传，剩余 v1.1：轻云房间（需先定后端方案）。

- M26 验收：从记录列表点进详情页，底部显示「删除记录」；点按弹出二次确认，取消不删除；确认后删除本机记录文件、返回记录列表，列表与仓库同步移除该记录；删除失败提示「没有删除这条记录，请再试一次。」并停留在详情页可重试；原有详情页 / GPX / 摘要分享 / 公里分段 / 列表流程测试保持通过；新增 `test/run_detail_delete_test.dart` 5 条，`dart analyze` 0 issue、193 条测试全过。
- M26 备注：`RunListController.delete` 改为返回 `Future<bool>`（成功 true，失败回滚并 false）；`RunDetailPage` 新增可选 `onDelete` 回调、`delete-run-button` 按钮与二次确认（`confirm-delete-run-detail`），为 null 时不显示删除入口；`RunListPage` 打开详情时传入 `() => _controller.delete(session.id)`，不新增依赖、权限与上传；剩余 v1.1：轻云房间（需先定后端方案）。

- M27 验收：记录列表按本地自然月分组（月份从新到旧），每组标题显示「YYYY年M月」与「N 次 · X.XX km」小计，组内记录保持开始时间倒序；删除记录后对应月份小计同步更新；空列表仍保持空状态；原有统计 / 列表 / 删除 / 详情测试保持通过（`run_stats_test` 检查较旧记录时按新布局向下滚动）；新增 `test/run_month_groups_test.dart` 4 条，`dart analyze` 0 issue、197 条测试全过。
- M27 备注：纯函数 `lib/features/run/domain/run_month_groups.dart`（`RunMonthGroup` + `groupRunsByMonth`，按本地时区自然月聚合次数与距离）；`RunListPage` 用分组标题替换原来的扁平列表，`run-month-YYYY-M` / `run-month-summary-YYYY-M` 作为测试 key；不改变记录 JSON 结构，不新增依赖、权限与上传；剩余 v1.1：轻云房间（需先定后端方案）。

- M28 验收：记录页近 7 天柱状图下方显示「累计」行，内容为全部记录的里程 · 次数 · 总时长（如「7.50 km · 3 次 · 30:00」），不受本周 / 本月口径限制；删除记录后累计行同步更新；无记录时仍不显示统计、保持空状态；原有统计 / 按月分组 / 详情 / 列表测试保持通过；新增 `test/run_total_stats_test.dart` 3 条，`dart analyze` 0 issue、200 条测试全过。
- M28 备注：`lib/features/run/domain/run_stats.dart` 新增纯函数 `totalStats`（复用 `RunPeriodStats` 格式化）；`RunStatsSection` 在柱状图下增加累计行（`run-total-summary`），不改变记录结构、不新增依赖、权限与上传；剩余 v1.1：轻云房间（需先定后端方案）。

- M29 验收：`cloudflare/` 提供 Worker + D1 schema + wrangler 配置，`node --test cloudflare/worker.test.mjs` 5 条全过（创建 201 返回 6 位码 + 24h 过期 + 一次性 `owner_token`；非法字段 400 / 超大 413；查房 200 / 404 / 410；删除 401 / 403 / 204；过期清理 / 404 / OPTIONS / health）；Flutter 端未配置 `CLOUD_ROOM_API_BASE` 时保持纯本机（`createDefaultRoomRepository` 返回 `LocalRoomRepository`）；配置后创建房间写云端并缓存房主令牌，输入房间码先本机再缓存再云端，别人轻云房间为只读详情（`cloud-remote-note`，无退出 / 附近共享 / 二维码 / 复制码），房主详情显示云端说明、退出确认后带 Bearer 令牌删云端并清缓存、失败提示检查网络；服务端与请求均不含设备 ID / 账号 / 位置；`dart analyze` 0 issue、Flutter 214 条测试全过（新增 `cloud_room_api_test` 5 条、`cloud_room_repository_test` 5 条、`cloud_room_flow_test` 4 条）、Worker 5 条测试全过。
- M29 备注：Worker `cloudflare/worker.mjs`（纯 Web API 无 npm 依赖，`validateCreateRoom` / `handleRequest` 可测，D1 仅 `rooms` 表，owner token 只存 SHA-256，创建时清过期行）；配置 `cloudflare/wrangler.toml`、`cloudflare/schema.sql`、`cloudflare/README.md`（部署需自己的 Cloudflare 账号并填 `database_id`，建议控制台配 Rate limiting）；客户端 `lib/features/room/data/cloud_room_api.dart` + `cloud_room_transport.dart`（`dart:io HttpClient`，6 s 超时，不新增依赖）+ `cloud_room_cache.dart`（`cloud_rooms_v1`）+ `hybrid_room_repository.dart` + `default_room_repository.dart`；`RoomRepository` 接口不新增方法，用可选接口 `CloudRoomAware` / `RoomOwnershipAware` 兼容既有 fake；`RunRoom` 增加 `isCloud`（默认 false，旧本地 JSON 兼容），`JoinRoomPage` 区分 410 过期 / 网络失败提示并在启用轻云时更新说明文案，`RoomDetailPage` 增加 `cloudRemote` 只读说明与云端退出确认；`AppConfig.cloudRoomApiBase` 由 `--dart-define=CLOUD_ROOM_API_BASE` 注入；CI 增加 Node 22 + Worker 单测步骤。

- M30 验收：Worker 默认限流为创建 20 次 / IP / 小时、查房 30 次 / IP / 分钟、删除 30 次 / IP / 分钟，超限返回 429 + `Retry-After` + `{error:"rate_limited", retry_after_seconds}`；同 IP 超过配额被拒、换 IP 或进入下一时间窗恢复、过期计数自动清理、`rate_limits.key` 为 64 位 SHA-256 且不含原始 IP；查房与删除各自独立计数；阈值可由 `RATE_LIMIT_CREATE_MAX` / `RATE_LIMIT_LOOKUP_MAX` / `RATE_LIMIT_DELETE_MAX` 覆盖；客户端查房 429 提示「操作太频繁，请稍后再试」，创建 / 退出被限流同样提示且退出失败保留房间可重试；`dart analyze` 0 issue、Flutter 216 条测试全过（`cloud_room_api_test` 6 条、`cloud_room_flow_test` 5 条）、Worker 7 条测试全过。
- M30 备注：`cloudflare/schema.sql` 新增 `rate_limits(key TEXT PRIMARY KEY, count, expires_at)`；`cloudflare/worker.mjs` 新增 `rateLimitsFor` / `checkRateLimit`（固定时间窗、`INSERT ... ON CONFLICT DO UPDATE count = count + 1` 原子自增、每次请求先清过期桶、IP 取 `CF-Connecting-IP` 缺失时归入 `unknown` 桶）；`cloudflare/wrangler.toml` 注释给出可选 `[vars]` 阈值；客户端 `room_repository.dart` 增加 `RoomLookupError.rateLimited` 与 `RoomRateLimitedException`，`cloud_room_api.dart` 将 HTTP 429 映射为限流错误，`JoinRoomPage` / `CreateRoomSheet` / `RoomDetailPage` 统一提示「操作太频繁，请稍后再试」；不新增依赖、权限与存储的个人信息；旧部署升级需重跑一次 `schema.sql` 再 `wrangler deploy`。

- M31 验收：本机房间详情页可点「编辑房间信息」，弹层预填原集合点 / 出发时间 / 距离 / 配速 / 人数 / 备注；修改并保存后详情与仓库同步，房间码、校区、创建时间、24 小时有效期与匿名设备 ID 不变，合法校验与创建一致（非法距离不请求仓库）；换集合点后清掉该房间本机的到场记录；只读远程房间与已过期房间不显示编辑入口；轻云房主编辑走 `PUT /v1/rooms/:code`（Bearer 房主令牌，只上传公开字段，不延长有效期、不换房间码与令牌，并刷新 `cloud_rooms_v1` 缓存）；Worker 对编辑校验 401 / 403 / 404 / 410 / 400 / 413 与 429（编辑单独限流默认 30 次 / IP / 分钟，`RATE_LIMIT_UPDATE_MAX` 可覆盖），不影响创建 / 查房 / 删除计数；客户端失败分别提示「操作太频繁，请稍后再试」/「房间已失效，无法保存」/「保存失败，请重试」并留在弹层；`dart analyze` 0 issue、Flutter 222 条测试全过（`cloud_room_api_test` 8 条、`cloud_room_repository_test` 6 条、新增 `room_edit_test` 3 条）、Worker 9 条测试全过。
- M31 备注：`cloudflare/worker.mjs` 新增 `updateRoom` 与 `PUT` 路由、`update` 限流桶（默认 30 次 / 分钟），CORS 允许 `PUT`，D1 `rooms` 表结构不变；`room_repository.dart` 新增可选接口 `RoomEditable` 与 `RoomUpdateError` / `RoomUpdateException`（不修改 `RoomRepository` 既有方法，兼容旧 fake）；`LocalRoomRepository` 与 `HybridRoomRepository` 实现编辑，`CloudRoomApi.update` 用 `PUT` 并映射错误；`create_room_sheet.dart` 的 `_RoomFormSheet` 复用创建 / 编辑两种模式，`showEditRoomSheet` 供房间详情调用；`RoomDetailPage` 新增可选 `campus`，仅本机房主且未过期时显示 `edit-room-button`，编辑后刷新详情与集合点坐标；`CampusHomePage` / `ActiveRoomsSection` / `JoinRoomPage` 传入对应校区；不新增依赖、权限或数据表，旧 Worker 升级只需重新 `npx wrangler deploy`。
- M32 验收：Worker `POST /v1/match` 第一个匹配者返回 201 `{matched:false, role:"owner", room, owner_token}` 并创建池房间，第二个同校区且时间窗 / 距离 / 配速范围重叠的人返回 200 `{matched:true, role:"member", room, member_token}` 直接进入同一间且 `joined_count` 递增；校区 / 范围不重合 / 满员 / 时间窗不重叠时不进房并自动去重，范围不限可进入；成员退出只释放名额不删房间，房主删除房间清理 `match_pools` 与 `match_members`；请求校验 400，匹配与成员退出独立限流 429 + `Retry-After`；房主编辑池房间同步平移时间窗并保留池范围与人数；Flutter 侧 RunRoom 解析池字段与时间窗 / 范围文案，CloudRoomApi 匹配与成员退出、CloudMembershipCache 本机缓存 `cloud_memberships_v1`、HybridRoomRepository 匹配 / 成员识别 / 退出均通过；校区主页「快速匹配」选范围点开始匹配后直接进房间详情，成员只读（不显示编辑 / 分享 / 二维码）、显示匹配提示 / `joinedCount / maxMembers 人` / 出发时间窗 / 距离与配速范围，退出文案为「退出匹配」并确认释放名额；未配置轻云时只弹说明对话框；`dart analyze` 0 issue、Flutter 227 条测试全过（新增 `quick_match_test` 5 条）、Worker 14 条测试全过。
- M32 备注：`cloudflare/schema.sql` 新增 `match_pools` 与 `match_members` 表，升级已有 D1 需重跑一次 `schema.sql` 再 `npx wrangler deploy`；`cloudflare/worker.mjs` 新增 `validateMatchRequest` / `rangesOverlap` / `cleanupExpired` / `createPoolRoom` / `matchRoom` / `leaveMember`，`publicRoom` 返回 `joined_count` 与池字段，`match` / `leave` 独立限流桶（`RATE_LIMIT_MATCH_MAX` / `RATE_LIMIT_LEAVE_MAX`，默认 30 次 / IP / 分钟，先限流后校验）；客户端新增 `lib/features/room/domain/room_match.dart`、`CloudMembershipCache`、可选接口 `RoomMatchmaker` / `RoomMembershipAware`、`quick_match_sheet.dart`；`RoomDetailPage` 新增 `joinedMember` / `matchNotice` 与池范围 / 时间窗展示；`ActiveRoomsSection` 与 `JoinRoomPage` 识别成员房间；不新增依赖与权限，请求不传设备 ID / 账号 / 定位；未提供 Cloudflare 账号 / D1 database_id，实际部署与真机跨网络联调仍待做。
- M33 验收：记录页有记录时显示「本周目标」入口，可选 5 / 10 / 20 / 30 / 50 km，显示 `已跑 X / Y km`、百分比、进度条与「还差 X km / 本周目标已达成」，可改目标、可取消，写入 `weekly_goal_km_v1`，保存失败弹提示不崩；「个人纪录」显示最远距离、跑满 1 km 的最快均速、最快 1 公里（不足 1 km 或没有完整分段显示「—」并说明跑满 1 km 后生成，成绩相同取更早一次）；详情页 ≥2 个有效分段显示「后半程更快 / 更慢 / 前后半程基本持平」、前后半程均速与最快第 N 公里，1 个分段不显示趋势卡；全部只读本机数据，不上传、不新增依赖与权限；`dart analyze` 0 issue、Flutter 235 条测试全过（新增 `run_insights_test` 8 条）、Worker 14 条测试全过。
- M33 备注：借鉴 [RunnerUp](https://github.com/jonasoreland/runnerup) 的分段 / 配速反馈与训练目标、[OpenTracks](https://github.com/OpenTracksApp/OpenTracks) 的隐私优先本地记录思路、[Open Match](https://github.com/googleforgames/open-match) 的匹配池 / 范围过滤思路，仅借鉴概念不复制代码；新增 `lib/features/run/domain/run_insights.dart` 与 `lib/features/run/data/weekly_goal_store.dart`，`RunStatsSection` 增加可选 `weeklyGoalKm` / `onEditGoal`（保持旧调用兼容），`RunListPage` 负责目标加载 / 选择 / 保存，`RunDetailPage` 增加分段趋势卡；旧测试因统计区变高改为先滚动到记录行再断言，不改变功能断言；不新增数据表或 Worker 接口。
- M34 验收：跑步页右上角目标按钮可选 2 / 3 / 5 / 10 km 或不设目标，写入 `run_goal_km_v1`，重进页面自动恢复；设置后统计区与地图间显示「已跑 X / 目标 km」、百分比、进度条与状态行，未达成且有平均配速时显示「还差 X km · 按当前配速约 MM:SS」，没有配速只显示「还差 X km」，达成后显示「目标已达成」并封顶 100%；跑步中可改目标或取消，保存失败弹「保存失败」不崩；320×568 小屏不溢出；全部只读本机数据、不新增依赖与权限；`dart analyze` 0 issue、Flutter 241 条测试全过（新增 `run_goal_test` 6 条）、Worker 14 条测试全过。
- M34 备注：借鉴 [RunnerUp](https://github.com/jonasoreland/runnerup) 的训练目标与实时反馈思路（不复制代码）；新增 `lib/features/run/domain/run_goal.dart` 与 `lib/features/run/data/run_goal_store.dart`，`RunTrackingPage` 新增可选 `goalStore`（保持旧调用兼容）、目标选择弹层与进度块（keys `run-goal-button`、`run-goal-progress-text`、`run-goal-percent`、`run-goal-bar`、`run-goal-status`、`run-goal-2/3/5/10`、`run-goal-clear`）；预计剩余时间用当前平均配速估算，仅作展示不参与成绩计算；不新增数据表或 Worker 接口。
- M35 验收：跑步页右上角配速按钮可选 5'00" / 5'30" / 6'00" / 6'30" / 7'00" 或不设，写入 `run_pace_goal_s_v1` 重进自动恢复；未跑出距离时显示「目标配速 X · 等待配速」；有平均配速后相差四舍五入 ≤5 秒显示「目标配速 X · 配速稳定」，更快 / 更慢显示「比目标快 / 慢 X 秒/km · 目标 X」；可与距离目标同时显示；跑步中可改可取消，保存失败弹「保存失败」不崩；内容区可滚动、暂停 / 结束按钮固定，320×568 同时显示距离目标与配速提示时无溢出；不新增依赖与权限；`dart analyze` 0 issue、Flutter 244 条测试全过（`run_goal_test` 9 条）、Worker 14 条测试全过。
- M35 备注：延续 [RunnerUp](https://github.com/jonasoreland/runnerup) 的配速反馈思路（不复制代码）；`run_goal.dart` 扩展 `runPaceGoalPresetsS` / `PaceGuidance` / `runPaceGuidance`，`RunGoalStore` 增加 `loadPace` / `savePace`，`RunTrackingPage` 增加配速按钮、配速提示行（keys `run-pace-button`、`run-pace-guidance`、`run-pace-300/330/360/390/420`、`run-pace-clear`），并把内容区改为 `Expanded(SingleChildScrollView)` + 固定底部操作区、头部右侧 `FittedBox(scaleDown)`，避免窄屏横向 / 纵向溢出；配速提示只基于当前平均配速，不改变记录数据与成绩。
- M36 验收：跑步页第 1 公里最新分段提示保持「第 1 公里 · 配速」不追加比较；完成第 2 公里（比上一公里慢 60 秒）显示「第 2 公里 · 6'00" · 慢 60 秒」；详情页第 1 段不显示比较，之后每段配速下方显示「比上一公里慢 60 秒 / 比上一公里快 10 秒 / 与上一公里持平」；乱序分段按序号排序，时长为 0 的异常分段不参与比较且下一有效段仍与上一个有效段比较；不新增依赖与权限；`dart analyze` 0 issue、Flutter 247 条测试全过（新增 `run_split_delta_test` 3 条）、Worker 14 条测试全过。
- M36 备注：延续 [RunnerUp](https://github.com/jonasoreland/runnerup) 的分段统计反馈思路（不复制代码）；`run_insights.dart` 新增 `SplitComparison` / `compareSplits`，`RunTrackingPage` 最新分段提示追加 `shortDeltaLabel`（单行省略防溢出），`RunDetailPage` 分段行改为右侧配速 + 比较文案（keys `run-split-delta-N`）；原 `run-split-1/2` 与 `run-split-pace-1/2` 键保持不变；不改变记录数据、不新增存储键 / 数据表 / Worker 接口。
- M37 验收：快速匹配 sheet 首次打开为默认值；选集合点 / 时间窗 / 距离 / 配速 / 人数并点「开始匹配」后写入 `quick_match_draft_v1`，再次打开自动回填上次选择；保存的集合点不在当前校区时回退第一个集合点；非法 JSON 按无草稿处理，非法字段回退默认、非预设范围按不限处理；偏好读 / 写抛错时仍能正常打开并开始匹配；`LocalRoomRepository.clear()` 与混合仓库清数据一并删掉该键；不新增依赖与权限；`dart analyze` 0 issue、Flutter 253 条测试全过（新增 `quick_match_draft_test` 6 条）、Worker 14 条测试全过。
- M37 备注：`room_match.dart` 集中导出 `quickMatchTimeWindows` / `quickMatchDistanceRanges` / `quickMatchPaceRanges` 预设供界面和存储共用，避免选项与校验漂移；`quick_match_draft_store.dart` 定义 `QuickMatchDraft` 与 `SharedPreferencesQuickMatchDraftStore`（键 `quick_match_draft_v1`），沿用 `RoomDraftStore` 的宽松清洗风格；`showQuickMatchSheet` 增加可选 `draftStore` 便于测试注入，界面用 `_edited` 防止异步加载覆盖用户刚选的项；不改变 Worker 接口、不改变房间数据格式。
- M38 验收：轻云匹配池房主 / 匹配成员在未过期详情页看到「刷新匹配进度」（key `refresh-pool-button`）；点按后调用 `GET /v1/rooms/:code`，人数从 1 / 4 更新为 3 / 5 并提示「已刷新：当前 3 / 5 人」，再次刷新未变提示「已是最新：3 / 5 人」；房主缓存 `cloud_rooms_v1` 与成员缓存 `cloud_memberships_v1` 的 joinedCount / maxMembers 同步更新且原令牌保留；404 抛 `notFound`、清掉对应本机缓存、页面提示「房间已不存在，可能房主已退出或已过期」并隐藏刷新按钮；410 / 429 / 500 分别映射 `expired` / `rateLimited` / `network`，页面限流提示「操作太频繁，请稍后再试」且人数不变；普通本机房间不显示刷新按钮；不新增依赖与权限；`dart analyze` 0 issue、Flutter 258 条测试全过（新增 `room_refresh_test` 5 条）、Worker 14 条测试全过。
- M38 备注：`RoomRefreshable` 为可选接口，旧 fake 仓库无需改动；`HybridRoomRepository.refresh` 不经过本地缓存直接查云端，避免读到旧人数；刷新只发 6 位房间码路径、不带设备 ID / 令牌 / 位置，沿用现有查房接口与匿名限流（30 次 / IP / 分钟）；页面用 `_roomGone` / `_refreshFailed` 区分成功与错误文案颜色（仅用 `textPrimary` / `textSecondary`），不新增依赖、数据表、存储键与 Worker 改动。
- M39 验收：编辑已匹配 3 人的池房间（上限 5）时显示「已匹配 3 人，人数上限不能低于 3 人」，减号按到 3 后禁用，保存传出的 `maxMembers` 为 3；Worker 端池 `joined_count=3` 时 `PUT max_members=2` 返回 400 `max_members_below_joined` 且房间与池数据不变；满员池详情人数行显示「4 / 4 人 · 已满员」；池房主底部按钮为「解散匹配池」，确认弹窗标题「解散匹配池？」且说明已匹配成员会被移出，确认后调用 `leave`；失败弹窗标题「解散失败」且保留房间详情；关于页显示版本 1.0.0；不新增依赖与权限；`dart analyze` 0 issue、Flutter 261 条测试全过（新增 `pool_guard_test` 3 条）、Worker 14 条测试全过。
- M39 备注：`_minMembers` 取 `max(2, joinedCount)`，人数下限与 Worker 校验在同一语义上对齐；Worker 400 校验放在写库之前避免半更新；`_joinedLabel` 同时用于人数行和刷新提示；Cloudflare Worker 改动需要在部署时重新 `wrangler deploy` 才会生效。
- M40 验收：池房间详情显示「等待新成员时每 20 秒自动刷新」；停留 20 秒后自动触发 1 次刷新，人数从 1 / 4 变为 3 / 5 且不显示手动刷新成功文案；自动刷新 404 时提示「房间已不存在，可能房主已退出或已过期」、隐藏刷新按钮与自动提示并停止继续请求；网络失败时不显示错误、下一轮 20 秒自动重试并在恢复后更新人数；普通本机房间不显示自动提示；手动刷新遇限流仍提示「操作太频繁，请稍后再试」，手动成功后恢复自动刷新；页面退出后计时器释放、无残留定时器；不新增依赖与权限；`dart analyze` 0 issue、Flutter 264 条测试全过（新增 `room_refresh_test` 3 条）、Worker 14 条测试全过。
- M40 备注：自动刷新计时器由 `_syncAutoRefresh` 统一管理，`_autoRefreshActive` 要求池房间未过期、未 404、在自动刷新白名单内且应用处于前台；`_refreshInFlight` 保证手动与自动刷新互斥，自动刷新不占用 `_refreshBusy` 避免按钮文字闪动；`RoomRefreshError.rateLimited` 会自动停表，手动刷新成功后清除 `_autoRefreshStopped` 重新计时；不新增轮询接口，沿用 M38 的单次查房与匿名限流，20 秒间隔可减少同 IP 限流压力。
- M41 验收：已有匹配时间窗内池房间时点「快速匹配」不直接进表单，先显示「你已在一个匹配池中」操作表并展示房间码 / 集合点 / 人数；点「回到当前匹配池」直接打开房间详情且不发起新匹配，房主与匹配成员身份识别正确（成员只读、底部为「退出匹配」）；点「仍然重新匹配」进入快速匹配表单且不调用匹配接口；点「取消」留在主页；`match_until` 已早于当前时间的旧池不再拦截，可直接打开快速匹配表单；不新增依赖与权限；`dart analyze` 0 issue、Flutter 268 条测试全过（新增 `quick_match_test` 4 条）、Worker 14 条测试全过。
- M41 备注：判定条件只看「当前校区 + 未过期 + `match_until > now`」，避免已经结束匹配窗但仍在 24 小时有效期内的旧池阻止新约跑；`_activeMatchingPool` 与 `_openPoolRoom` 复用 `activeRoomsForCampus` 与 `RoomMembershipAware`，不改变匹配算法与 Worker 接口；读取本机房间失败直接返回 null，保持旧流程可用。
- M42 验收：`match_until` 已早于当前时间的池详情显示「匹配时间窗已结束，不再自动刷新」，不显示自动刷新提示，停留 60 秒不发起刷新请求，手动刷新按钮仍可点击并发出 1 次请求；手动刷新返回未来时间窗后人数更新、已结束提示消失、自动刷新提示出现，再过 20 秒自动发出第 2 次请求；页面停留期间可变时钟跨过 `match_until` 后，下一次 20 秒计时触发停表并切换提示，期间刷新次数为 0 且之后不再请求；不新增依赖与权限；`dart analyze` 0 issue、Flutter 271 条测试全过（新增 `room_refresh_test` 3 条）、Worker 14 条测试全过。
- M42 备注：`_matchWindowOpen` 统一用 `widget.clock ?? DateTime.now`，与快速匹配的防重复进池口径一致；`_autoRefreshTick` 在非活跃分支调用 `setState` 让提示从「自动刷新中」切到「匹配时间窗已结束」；`_editRoom` 更新 `_room` 后也调用 `_syncAutoRefresh`，房主把时间改到未来可立即恢复自动刷新；到期前不会额外多发请求。
- M43 验收：已保存偏好（图书馆 / 120 分钟 / 7 人 / 5–8 km / 6'30"–8'00"）时打开快速匹配弹层预填正确；点「恢复默认」后集合点变田径场、时间窗 60 分钟、距离与配速均显示不限、人数 4 人，本机 `quick_match_draft_v1` 读取为 null；提交中按钮禁用；清除偏好抛错时表单仍恢复默认；不新增依赖与权限；`dart analyze` 0 issue、Flutter 272 条测试全过（新增 `quick_match_draft_test` 1 条）、Worker 14 条测试全过。
- M43 备注：`_resetDefaults` 先同步更新表单并置 `_edited = true` 防异步加载回填，再异步清除本机偏好，清除失败静默处理；不修改 `QuickMatchDraftStore` 接口与存储键，预填 / 保存逻辑保持 M37 不变。
- M44 验收：设置页确认弹窗显示新说明「将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。」；预置跑步距离目标 5 km、目标配速 330 s、每周目标 20 km、外观深色、远程校区缓存与 ETag 后确认清除，读取各 prefs 键均为 null，外观立即恢复「跟随系统」、校区数据回到「内置」与内置版本；`LocalFilesCleaner` 删除 `<documents>/exports`（含 GPX / 二维码 PNG）但保留 runs 目录，exports 不存在时不报错；不新增依赖 / 权限 / 接口 / 上传；`dart analyze` 0 issue、Flutter 274 条测试全过（新增 `clear_local_data_test` 2 条）、Worker 14 条测试全过。
- M44 备注：`RunGoalStore.clear()` / `WeeklyGoalStore.clear()` / `AppearanceStore.clear()` + `AppearanceController.reset()` / `CampusDataCache.clear()` + `CampusDataUpdater.clearCache()` / `CampusSelectionController.clearLocalData()` / `LocalFilesCleaner` 各自捕获异常，任一项失败不影响其它清理；`SettingsPage` 新增可选 `filesCleaner` 便于测试，`_confirmClearLocalData` 先清校区与缓存，再并发清记录、房间、目标、外观与导出目录；不改变既有存储键名与数据格式。
- M45 验收：快速匹配时附近无兼容池 → 本机创建匹配池（`startAt = now`、`matchUntil = now + timeWindow`、`expiresAt = now + 24h`、joinedCount 1）并自动开启局域网 UDP + 蓝牙 BLE 前台广播；附近存在兼容池（同校区、未过期、池未关闭、未满员、时间窗与距离 / 配速范围有交集）→ 自动发 join 并被房主接受后成为成员（只读、每 15 秒心跳续期、退出只释放名额不删房间）；附近房间页点一下直接加入并进入房间详情（显示成员人数、可退出；满员 / 过期 / 已解散 / 未收到确认弹窗说明），不是只读旁观；房主详情页成员加入 / 退出 / 租约过期时人数实时更新并落盘；纯本地离线可用，不新增任何权限，不部署 Worker、无云配置；液态玻璃：主 / 次按钮、空状态次操作、底部 tab 栏为玻璃质感且不引入新依赖，桌面 / 组件测试不破坏；只构建 arm64-v8a APK；`dart analyze` 0 issue、`flutter test --timeout 30s` 全过（新增 `local_room_match_test` 15 条，删除 cloud 测试并适配受影响测试）。
- M45 备注：`joined_rooms_v1` 里只保存房间公开快照 + 随机成员令牌 + 房主地址 / 端口 / 蓝牙外设 id；成员令牌每设备随机生成，房主 `LocalRoomHostSession` 只保存活跃成员 token 与到期时间（45 秒租约，15 秒 sweep），不上传任何身份信息；`CompositeNearbyRoomJoiner` 仅当首选通道返回 `unavailable`（超时 / 发不出去）时尝试另一通道，房主明确拒绝（full / expired / not_found / invalid）不再重试；`RoomDetailPage` 退出页面或停止共享时释放 session 与定时器，无残留 timer；`GlassSurface` 背景层与高光层均包 `IgnorePointer`、`Stack(fit: StackFit.passthrough)` 保证按钮在紧约束下整块可点。


---

## M46：资料引导、审批流、房间聊天室、真正液态玻璃与大学城数据

### 1. 首次启动资料引导（仅本机）
- 新增 `lib/features/profile/`：`UserProfile`、`ProfileStore`（SharedPreferences `profile_v1`）、`ProfileController`、`ProfileSetupPage`。
- 用户名必填（≤20 字）；选填：所属大学、学院、专业、班级、姓名/昵称、QQ、微信（各 ≤40 字）。
- 整体开关 `showOverall` + 逐项开关 `fieldVisible`；`visibleSummary()` 只输出已授权且非空字段（用户名始终保留）。
- 资料只存本机、不上传；设置页「我的资料」可再次编辑；加入申请只携带授权展示字段。
- 定位页在权限拒绝 / 定位关闭 / 空闲时均提供「手动选择校区」，定位匹配按范围推荐候选，不卡死在「无法定位」。

### 2. 广州大学城校区数据
- `assets/data/campuses.json` 扩充为 16 个校区、42 个集合点（中大东校园、华工、华师、广大、广工、广外、广中医、广药、星海、广医番禺，以及中大南校园、华工五山、华师石牌、广工东风路、广外白云等），全部 `status = pending`、`source.type = manual`（公开地图估算，待核验）。
- `dart run tool/validate_campus_data.dart` 校验 schema 通过；OSM 署名 © OpenStreetMap contributors (ODbL) 保留。

### 3. 组队与审批
- 入口：「快速匹配」与「我要当房主」。快速匹配第一个匹配到的人创建房间成为房主；后续搜索者看到房主备注与资料摘要，提交申请后进入待审批。
- 房主端 `LocalRoomHostSession(requireApproval: true)` 维护 `pending` / `rejected` / `expired` 状态（`pendingTtl = 120s`），可同意 / 拒绝；同意后才计入人数，拒绝或过期通过 `LanJoinAck.reason` 回传并在成员端提示。
- 房主修改备注通过 `updateRoom()` 立即生效并随下一次 offer 广播给搜索者。

### 4. 房间内置聊天室（局域网 UDP + 蓝牙 BLE，无服务器）
- 协议：`room_chat.dart` 定义 `ChatLimits.lan`（≤600 字、单帧 ≤900B）、`ChatLimits.ble`（≤20 字、单帧 ≤180B，超出截断并提示）；JSON 分片帧 `{app,v,type:'chat',code,token,id,from,i,n,p}`，`ChatReassembler` 按 `token:id` 重组、30s TTL 清理并带最近 256 条消息 id 去重。
- 局域网：`UdpLanRoomAnnouncer` / `LanRoomChatService` 通过 UDP 单播与房主转发实现多成员广播；房主校验成员令牌并转发给其他成员端点。
- 蓝牙：复用 join 特征，`BleRoomChatService` 每 1200ms 轮询携带最多 2 个分片（载荷 ≤460B），收到 ack 后清队列；待发队列上限 12 帧，失败保留待下轮重试；超长消息截断提示「蓝牙 BLE 单条最多 20 字，已截断后分段发送」。
- 聊天消息只在会话内保留，不落盘上传；退出 / 解散 / 停止共享后停止通道并释放资源。
- 借鉴开源方案（仅设计思路，不复制代码）：Google Nearby（Apache-2.0）、android-BluetoothChat（Apache-2.0）、OpenPeerChat-flutter（AGPL-3.0）、Simple LAN Chat（未声明许可证）、flutter_nearby_connections（BSD-2-Clause）、FlutterBluePlus / bluetooth_low_energy（MIT/自定义许可）。
- 运行约束：不新增权限，不引入服务器 / 云依赖，继续沿用同一 Wi-Fi 与蓝牙 BLE 前台直连。

### 5. iOS 26/27 液态玻璃 UI
- 基于 Flutter 同架构开源项目调研（sdegenaar/liquid_glass_widgets、whynotmake-it/flutter_liquid_glass、berkaycatak/adaptive_platform_ui 等）重做 `lib/core/widgets/glass.dart`，以 `BackdropFilter` 模糊 + 渐变高光 + 折射风格描边 / 阴影实现玻璃质感，应用到 dock / 底部 tab 栏、导航栏、按钮、卡片与弹层；新增 `test/glass_ui_test.dart` 断言玻璃效果。
- 保持原有设计约束：4 档字号、8 的倍数间距、唯一 accent、无红色。

### 6. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` 全过；只构建并交付 arm64-v8a APK。


### 7. M46 追加：附近发现「能用的都加上」（纯本地，无服务器）
- **mDNS / DNS-SD（Android + iOS 跨平台）**：新增纯 Dart `lib/features/room/data/mdns_discovery.dart`，服务类型 `_campusrun._udp.local`，发布 PTR / SRV / TXT(`code`、`v`) / A 记录，查询后对房主端口发单播 UDP probe 取 `LanOffer`；Android `MainActivity.kt` 提供 `campus_run_match/multicast` 的 `MulticastLock` 获取 / 释放，Manifest 仅新增普通权限 `CHANGE_WIFI_MULTICAST_STATE`（不涉及定位、无需运行时申请）；iOS `Info.plist` 增加 `NSBonjourServices = [_campusrun._udp, _campusrun._tcp]`（复用已有 `NSLocalNetworkUsageDescription`，首次自动弹本地网络授权）。组播被拦 / 无权限时静默降级，不影响 UDP 广播、BLE 或二维码。
- **二维码 / 房间码直达**：`LanOffer` 增加可选 `host` / `port` 字段（局域网 IPv4 + 发现端口，不含设备 ID），房主二维码携带授权资料摘要与局域网直连信息；扫码页 `ScanRoomQrPage` 在二维码带地址且仓库支持 `RoomNearbyJoinable` 时直接走局域网 join（含待审批 / 已满 / 拒绝 / 过期提示），旧二维码（无地址）仍保持只读详情兼容；也可继续手输 6 位房间码或分享房间文字。
- **统一发现与多通道选择**：`CompositeNearbyRoomFinder` 并行跑 UDP、mDNS、BLE，同一房间多通道只保留一个，优先可直连通道（UDP > mDNS > BLE）；结果继续按同校区 / 未过期 / 未满员过滤；房主 `UdpLanRoomAnnouncer` 同时开启 UDP、BLE 与 mDNS 广播；附近房间页标注「Wi-Fi / mDNS / 蓝牙」来源，搜不到时提示改用房间码、二维码或手机热点。
- **Wi-Fi Direct（Android）评估**：Android 原生 `WifiP2pManager` DNS-SD 发现需要 `CHANGE_WIFI_STATE` / `ACCESS_WIFI_STATE` / `NEARBY_WIFI_DEVICES`（旧系统还需定位权限），且发现后必须再进行 P2P 建组 / GroupOwner 连接与自定义 socket 传输才能加入房间和聊天，工程量与机型差异大；为遵守「不申请无关定位权限、不新增多余权限」约束，本轮不启用，现由 UDP + mDNS + BLE + 二维码承担发现，后续可单独立项原生 P2P 通道并保留自动降级。
- **Multipeer Connectivity（iOS）评估**：仅 Apple 设备互通，需要在 Xcode 工程加入 Swift 原生 `MCNearbyServiceAdvertiser` / `MCNearbyServiceBrowser` 通过 MethodChannel 桥接，并声明 `NSBonjourServices` 服务类型；当前构建环境为 Windows 无法编译验证 iOS 原生，本轮明确降级为 mDNS + UDP + BLE + 二维码（Info.plist 已配置 Bonjour 服务，可供后续接入）。


---

## M47：聊天室 / 房主审批 / 退房清理落地，接入真实液态玻璃底包

### 1. 聊天与审批流补齐（修复“聊天记录里没有实现的功能”）
- `RoomDetailPage`：申请区与聊天室面板上移并始终显示；房主申请区固定在顶部（`applicants-count` / `applicants-hint` / `approve-applicant-<token>` / `reject-applicant-<token>`），无需翻到底部。
- 聊天室：固定 200 高度消息区（`room-chat-messages`）、空状态（`room-chat-empty`）、连接状态（`room-chat-connection`）、输入框与发送按钮始终可见；消息去重；聊天服务停止 / 页面退出时释放定时器与通道。
- 附近房间：点击整行先弹出详情（`nearby-room-sheet`：备注、房主资料摘要、房间码、出发时间、距离配速、人数、发现方式），再点 `nearby-sheet-join` 才申请加入；每行另提供 `nearby-join-<code>` 快捷申请按钮。
- 扫码加入：`ScanRoomQrPage` 注入默认房间仓库，二维码携带局域网地址时直接走 `RoomNearbyJoinable` 申请入房；旧码仍可只读查看。
- 房间码加入：`JoinRoomPage` 支持在附近局域网 / BLE 房间中按同房间码搜索并提交申请，明确提示“需房主同意后进入”；`CampusHomePage` 正确传入 repository / clock / campusId / nearbyFinder。
- 加入申请被拒绝 / 过期 / 满员 / 房间已解散均有明确提示，同意后自动进入房间与聊天室。

### 2. 退出即删除匹配记录（不残留在池子 / 房间列表）
- `LocalRoomRepository.leave` 按 `id + 房间码` 同时清理 `rooms_v1`、`joined_rooms_v1`、`pending_joins_v1` 三个存储桶，并删除到场确认记录；房主 / 成员退出或解散后不再出现在“当前房间”和房间列表里。
- 兼容 `leave('lan_<code>')` 形式：先收集成员 / 待审批记录对应的房间码，再过滤房主记录，避免同码残留；同时通知房主端释放名额。
- 新增 / 更新测试覆盖“退出房间：清掉房主房间 / 已加入 / 待审批记录，不残留在房间或匹配池列表”。

### 3. 真实液态玻璃 UI（替换旧手绘伪玻璃）
- 采用与 Flutter 同架构的开源项目 **`liquid_glass_widgets` 1.31.0**（pub.dev，MIT，零第三方依赖），直接复用其 Impeller 着色器折射 / 色散 / 菲涅尔高光 / 背景采样组件，不再用渐变模拟玻璃。
- `main.dart` 调用 `LiquidGlassWidgets.initialize()`；`app.dart` 用 `LiquidGlassWidgets.wrap(adaptiveQuality: true, respectSystemAccessibility: true, theme: GlassThemeData.ios27())` 包裹全局。
- 新增 `AppWallpaper` 高饱和柔光壁纸与 `LiquidGlassPage` 统一页面骨架（`GlassScaffold` + `GlassAppBar` + 自动玻璃返回键）；`HomeShell` 使用 `GlassScaffold` + `GlassTabBar.bottom`；所有推入式页面改用 `LiquidGlassPage`。
- `glass.dart` 的 `GlassSurface` / `GlassCard` / `GlassBar` / `GlassPill` 全部委托 `GlassContainer` 真实着色器；`GlassModalSheet` 承载校区确认、附近房间详情弹层；`GlassSheetSurface` 承载创建 / 编辑房间、快速匹配浮动玻璃面板；`GlassDialog` / `showGlassConfirmationDialog` 替换全部 `CupertinoAlertDialog` 与设置 / 快速匹配动作表。
- 遵循底包规则：仅从公开入口导入、不直接实例化内部 `LiquidGlass`、导航层用 premium、表单内按钮继承 solid 表面避免玻璃嵌套。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` 288 条全部通过（含 `glass_ui_test` 玻璃组件断言与 M47 首次实现测试）。


---

## M48：全弹层玻璃化与列表卡片精修

### 1. 剩余选项表全部切到液态玻璃
- 新增 `lib/core/widgets/glass_option_sheet.dart`：基于 `GlassModalSheet`（fitted detent）的通用单选玻璃弹层，支持 42 个集合点等长列表滚动、选中项高亮 ✓、取消按钮，并保留原有测试 key。
- 替换剩余全部 `CupertinoActionSheet`：创建 / 编辑房间的集合点、快速匹配的集合点 / 出发时间 / 距离 / 配速范围、记录页每周跑量目标、跑步页距离目标与目标配速。
- 创建房间的出发时间选择器改用 `GlassSheetSurface` 浮动玻璃面板承载 `CupertinoDatePicker`，不再铺不透明底色。

### 2. 加载页与列表卡片
- `app.dart` 启动加载页从 `CupertinoPageScaffold` 改为 `GlassScaffold` + `AppWallpaper` + `GlassContainer` 玻璃加载胶囊。
- 设置页改为两张分组玻璃卡（校区 / 资料 / 外观 与 清除数据 / 关于），底部预留悬浮 TabBar 高度；记录页统计（本周 / 本月、本周目标、近 7 天、个人纪录）与「当前房间」快捷入口、配速工具结果均改用 `GlassCard`。
- 记录页底部按钮增加 104 底部留白，避免被悬浮 `GlassTabBar` 遮挡。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` 288 条全部通过；构建并交付仅含 `arm64-v8a` 的 M48 APK。

---

## M49：房间详情与资料编辑玻璃收尾

### 1. 房间详情页
- 待审批面板、申请人卡片改用 `GlassCard`，审批列表卡片之间保留间距；审批状态与按钮 key 不变。
- 聊天消息区改用固定高度 `GlassCard`，聊天输入框改用 `GlassSurface` 承载 `CupertinoTextField`，继续复用原有 key（`room-chat-messages` / `chat-input`）。
- 聊天气泡保留纯色高对比底：自己为强调色、对方为浅分组底 + 分隔线，避免在玻璃卡片上继续叠加折射玻璃导致文字发虚。

### 2. 资料编辑页
- 个人资料输入框从旧半透明 `Container` 样式迁移到 `GlassSurface`，表单在浅色 / 深色壁纸下保持可读。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` 288 条全部通过；构建并交付仅含 `arm64-v8a` 的 M49 APK。

---

## M50：房间详情信息卡、聊天时间与壁纸折射细节

### 1. 房间详情页
- 房间码、有效期、校区、集合点、出发时间、距离 / 配速范围、人数、房主资料与备注统一收进一张 `GlassCard`，不再直接悬浮在壁纸上；待审批、申请人、聊天室与房主操作仍按原顺序排列。
- 聊天气泡抬头增加 `HH:mm` 发送时间（自己消息用半透明强调色前景，对方消息用弱化文字），不持久化、不上传，沿用原有会话内消息结构。

### 2. 液态玻璃壁纸
- `AppWallpaper` 在原有柔光色块上增加 3 个不同尺寸的半透明色环与 1 个高光圆片（浅 / 深色两套配色），给 `GlassAppBar`、`GlassTabBar` 与 `GlassContainer` 的折射和色散提供更清晰的背景边缘，仍保持 `IgnorePointer` 不拦截操作。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` 288 条全部通过；构建并交付仅含 `arm64-v8a` 的 M50 APK。

---

## M51：应用图标、自适应图标与启动窗口配色

### 1. 自定义应用图标
- 替换 Flutter 默认图标：蓝紫青渐变圆角底 + 半透明液态玻璃定位图钉 + 奔跑小人 + 弧形跑道，与 App 的液态玻璃壁纸和约跑主题一致。
- 生成 mdpi / hdpi / xhdpi / xxhdpi / xxxhdpi 五套 `ic_launcher.png`。
- 新增 Android 8+ 自适应图标：`mipmap-anydpi-v26/ic_launcher.xml` + 渐变背景 `drawable/ic_launcher_background.xml` + 透明前景五套 `ic_launcher_foreground.png`（主体位于 66dp 安全区内）。

### 2. 启动窗口
- 新增 `values/colors.xml` 与 `values-night/colors.xml` 的 `launch_background`（浅色 `#E9F1FF` / 深色 `#070B1A`），启动背景与 App 壁纸基调一致，减少白屏闪烁。
- Android 12+ 增加 `values-v31` / `values-night-v31` 的 `windowSplashScreenBackground` 配置。

### 3. 验证
- Android 资源编译通过；`dart analyze lib test` 0 issue；`flutter test --timeout 30s` 288 条全部通过；构建并交付仅含 `arm64-v8a` 的 M51 APK。

---

## M52：耄耋阅读同款分组灰底与紧凑 Dock、iOS 27 配色与性能优化

### 1. 背景与色彩（对齐「耄耋阅读」iOS 27 规范）
- `AppWallpaper` 删除渐变光斑、色环、高光圆片等装饰，改为纯分组灰底：浅色 `#F2F2F7`、暗色 `#000000`；不再绘制任何与内容无关的装饰背景，玻璃折射仍由 `liquid_glass_widgets` 对滚动到玻璃下方的内容实时采样。
- `AppColors` 对齐耄耋阅读令牌：浅色 accent `#0088FF`、暗色 `#0091FF`；`textSecondary #6E6E73`、`textTertiary #B0B0B5`、`separator #E6E6E6`（暗色 `#3A3A3C`）；玻璃填充改为 `#F8F8FA` 64% / `#1C1C1E` 54% 体系；启动窗口背景同步为 `#F2F2F7` / `#000000`。

### 2. 底部 Dock：比例参考耄耋阅读
- 新增 `lib/core/widgets/app_glass_dock.dart`：3 个页签按耄耋阅读 `GlassDock` 比例排布——单格最小宽 76、胶囊内边距 4，宽度由格数撑开（3 格 = `3 × 76 + 8 = 236`），居中悬浮，左右至少留 12；外胶囊高 64、内格高 56、距底部安全区 8，不再横贯整屏。
- 选中滑块为与图标格同宽的 76×56 胶囊，静息为 10% 黑白叠色，切换用 280ms `easeOutCubic` 滑动；图标 24、标签 11，选中系统蓝、未选中 88% 图标 / 70% 文字。
- 玻璃本体继续使用 `GlassContainer`（`GlassQuality.premium`，真实着色器模糊 / 折射 / 色散 / 菲涅尔高光），外加 10% 黑色 10px 柔影；保留 `tab-run / tab-records / tab-settings` key 与切换行为。
- `HomeShell` 移除 `GlassTabBar.bottom`，改用 `AppGlassDock`，并去掉无用的 `contentAwareBrightness` 采样；`LiquidGlassPage` 文案同步为分组灰底。

### 3. 性能与记录详情（同批完成）
- `AppWallpaper` 用 `RepaintBoundary` 隔离；`GlassSurface` 按场景分级：`subtle` → `minimal`（无着色器）、自定义着色 → `standard`，`premium` 留给导航控制层。
- `CampusMap` / `_RunDetailMap` / `_RunTrackMap` 改为 Stateful 缓存地图子树与 `TileProvider`，计时刷新且轨迹点未变时跳过 `FlutterMap` 重建。
- 记录详情页日期与三项统计、轨迹地图、公里分段 / 趋势洞察统一收进 `GlassCard` 分组。

### 4. 验证
- 新增 `test/glass_ui_test.dart` 断言：`AppWallpaper` 仅有分组灰 `ColoredBox`、无 `DecoratedBox`；`AppGlassDock` 在 390×844 下为 `236×64`、居中且底边距 8、可切换；并覆盖 3 / 4 格宽度公式。
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **290 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M52 APK。

---

## M53：耄耋阅读同款分组列表行、大标题与 iOS 27 细节

### 1. 约跑首页：大标题 + 分组卡片
- 与记录 / 设置统一为 `TabPageScaffold` 大标题「约跑」；右上角「切换校区」改为紧凑玻璃胶囊，不再和校区名挤在同一行导致换行。
- 当前校区收进 `GlassCard` 分组行（28×28 `accentSoft` 图标底 + 校区名 + 右箭头，点按同样进入切换校区）；校区名仍只出现一次，原有测试契约不变。
- 集合点由 `· 名称` 纯文本改为分组列表行（28×28 定位图标底 + 名称 + 0.5 分隔线缩进 56），保留 `spot-row-<id>` key。
- 5 个零散 SecondaryButton（2×2 网格 + 单行）收敛为一张 `GlassCard` 内的 5 个 iOS 设置式操作行：快速匹配 / 我要当房主 / 输入房间码加入 / 附近房间 / 扫码加入；每行高 52，图标底 28×28，右侧 chevron；保留 `quick-match-button` 等全部 key 与点击行为。

### 2. 设置页与记录页
- 设置页每个设置项左侧加 28×28 圆角图标底（校区 / 校区数据 / 我的资料 / 外观 / 关于，强调色 `#0088FF`）；行高提到 52，分隔线左缩进 56 与文字对齐，chevron 18；「清除本地数据」使用 `danger` 红字与红色图标底。
- 记录页按月把跑步记录收进 `GlassCard` 分组卡片（卡内 16pt 缩进分隔线）；左滑删除背景改为 iOS 红底 + 白色垃圾桶图标 + 「删除」文案。

### 3. 设计令牌
- 标题字重对齐耄耋阅读：`display` 28 → w800（不变字号，仍 4 档）、`title` 20 → w700；`TabPageScaffold` 不再单独覆写 w700。
- `AppColors` 新增 `accentSoft`（浅 `#D6EAFF` / 暗 `0x330091FF`）与 `danger`（浅 `#FF3B30` / 暗 `#FF453A`）；旧构造默认值保留，不破坏既有调用。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M53 APK。

---

## M54：iOS 设置式分组表单卡片、配速工具重排与触感反馈

### 1. 表单 Sheet 收敛为系统设置式分组卡片
- 新增 `lib/core/widgets/ios_form_card.dart`：`IosFormCard`（`bgSecondary` 圆角 16 底 + 0.5 细描边 + 12 blur 轻投影）、`IosFormSeparator`（左右 16 缩进 0.5 分隔线）、`IosFormLabel`（固定 108 宽左标题，右侧值与输入框纵向对齐）。
- 创建 / 编辑房间 Sheet（`create_room_sheet.dart`）：去掉逐字段外置标签 + 各自灰底输入框，集合点 / 出发时间 / 距离 / 配速 / 人数上限 / 备注全部收进同一张 `IosFormCard`；选择行改为「左标题 + 右值 + 16pt chevron」，文本行改为无边框右对齐输入，人数上限行保留 44 触控 ± 按钮；错误提示统一为 `danger` 红字加粗。保留 `room-spot-row`、`room-start-row`、`room-distance-input`、`room-pace-input`、`room-max-*`、`room-note-input` 等全部测试 key 与草稿 / 编辑行为。
- 快速匹配 Sheet（`quick_match_sheet.dart`）：集合点 / 出发时间窗 / 距离范围 / 配速范围 / 人数上限收进同一张 `IosFormCard`，保留说明文案、恢复默认、取消、全部 `quick-match-*` key 与本机草稿预填行为；错误提示同样使用 `danger`。
- 输入房间码页错误提示统一为 `danger` 红字加粗。

### 2. 配速工具对齐 iOS 27 风格
- 模式选择改为系统分段控件外观：`bgSecondary` 胶囊底（圆角 12 + 0.5 细边），选中段为 `bg` 白色圆角 10 小胶囊 + 轻投影，180ms 过渡；高度保持 44 触控。
- 输入区收进一张 `IosFormCard`：距离行「左标题 + 右侧灰底胶囊输入」，用时 / 目标配速改为带单位的行内胶囊输入组（时 / 分 / 秒），值居中显示；结果卡仍为玻璃卡。
- 保留 `pace-distance-input`、`pace-hours-input`、`pace-minutes-input`、`pace-seconds-input`、`pace-pace-minutes-input`、`pace-pace-seconds-input`、`pace-mode-*`、`pace-result` 全部 key 与实时计算逻辑。

### 3. 触感与反馈细节
- 底部 Dock 切换页签时触发 `HapticFeedback.selectionClick()`（点当前页签不触发）；`PrimaryButton` 点击触发 `HapticFeedback.mediumImpact()`，对齐 iOS 触感层级。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M54 APK。

---

## M55：房间详情 / 附近房间 / 当前房间分组列表化

### 1. 通用列表原件
- 新增 `lib/core/widgets/ios_list.dart`：`IosIconTile`（28×28 圆角 7 强调色图标底，支持自定义前景 / 背景色）与 `IosInsetSeparator`（默认左缩进 56 的 0.5pt 分隔线），供房间相关页面复用。

### 2. 房间详情页
- 房间码 / 有效期 / 校区 / 集合点 / 出发时间 / 距离 / 配速 / 人数 / 房主资料 / 备注收进一张 `GlassCard(padding: zero)`：顶部居中房间码主视觉，下方改为 iOS 设置式行——左 13pt 标签、右 17pt 值，行间 16 缩进分隔线；长文本（房主资料、长备注）自动切换为上下堆叠；过期状态用 `danger` 红字。
- 房主操作区（分享房间信息 / 显示房间二维码 / 共享给附近设备 / 复制房间码 / 编辑房间信息）由 5 个零散 `SecondaryButton` 收敛为一张 `GlassCard` 内的分组操作行：28×28 图标底 + 文案 + 右箭头，同步 / 失败状态以行下小字提示（错误 `danger`），并保留 `_inviteButtonKey` 分享锚点与全部原 key。
- 「加入申请」「房间聊天室」标题升级为 20pt 分组标题；申请人「同意加入」改为强调色 `PrimaryButton`，「拒绝」保持中性 `SecondaryButton`，主次更清晰。
- 房主「我展示给附近跑友的资料」收进独立 `GlassCard` 堆叠信息行。

### 3. 附近房间与当前房间
- 附近房间列表收进一张 `GlassCard`：每行 28×28 图标底（Wi-Fi / 蓝牙）、校区 · 集合点标题、人数 / 出发时间 / 距离配速 / 来源 / 备注 / 房主摘要，右侧保留「申请加入」`SecondaryButton` 与 loading；行间 56 缩进分隔线，保留 `nearby-room-*` / `nearby-join-*` key。
- 首页「当前房间」改为标题 + 进行中数量 + 单张 `GlassCard` 分组行（匹配池用 `bolt_fill`、普通房间用 `house_fill` 图标底，房间码加粗 + 摘要 + 右箭头），保留 `active-room-<code>` key、`房间码 <code>` 文案与退出后自动消失逻辑。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M55 APK。

---

## M56：跑步页玻璃卡片化、破坏性操作红色语义与渲染优化

### 1. 跑步进行页
- 三列大数字（距离 / 时长 / 配速）收进 `GlassCard` 分组卡片，与记录 / 详情页的玻璃卡片风格统一。
- 距离 / 配速目标进度与提示收进独立 `GlassCard`；进度条轨道改为 `separator` 半透明色，在玻璃卡片上对比度更清晰（记录页本周目标进度条同步调整）。
- 轨迹小地图外层包 `GlassCard(padding: 6, borderRadius: 24)`；地图缓存对象改为包含玻璃卡片的整棵子树，每秒计时刷新时直接复用同一 widget 实例，避免重建 `GlassContainer` 着色器与 `FlutterMap` 子树。

### 2. 破坏性操作统一 danger 语义
- `SecondaryButton` 新增 `destructive` 参数：启用时文字与描边使用 `danger` 红、玻璃底叠加 6% 红色 tint；禁用态保持灰色。
- 房间详情「退出房间 / 退出匹配 / 解散匹配池」与跑步详情「删除记录」改用 `destructive: true`，保留 `SecondaryButton` 类型与全部 key，二次确认逻辑不变。
- 扫码错误、二维码分享失败、跑步摘要分享失败统一改为 `danger` 红字加粗；跑步分段趋势内嵌提示块底色改为 `bg` 半透明，在玻璃卡片上层次更清楚。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M56 APK。

---

## M57：校区选择分组卡片、加入房间码卡片与二维码票券卡片

### 1. 校区选择与搜索
- 「搜索校区」结果由纯文本行改为单张 `GlassCard` 分组列表：每行 28×28 定位图标底、校区名与右侧 chevron，行间用缩进分隔线；保留 `search-result-<id>` key 与点击确认流程。
- 定位结果的「附近校区」候选同样收进单张 `GlassCard`：图标底 + 校区名 + 距边界距离 + 已确认校区打 ✓ / 其余显示 chevron，保留 `candidate-<id>` key、置顶排序与确认弹层。

### 2. 输入房间码
- 房间码输入从灰色输入框升级为玻璃卡片内的居中大号 6 位数字输入：顶部小字「6 位数字房间码」、下方 28pt 居中数字与 `000000` 占位、透明输入框、光标使用 accent 色；保留 `room-code-input` key、数字过滤、错误提示与提交流程。

### 3. 房间二维码
- 二维码、房间码与出发信息收进一张玻璃票券卡片：白色二维码底座（保持 240pt 尺寸）、大号房间码居中、出发时间与距离配速摘要、分隔线下方说明文案；保留 `room-qr-image`、`room-qr-code` key 与分享 PNG 流程。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M57 APK。

---

## M58：首次启动资料页 iOS 分组表单化与玻璃层性能收敛

### 1. 资料设置页重构
- 首次启动与「我的资料」页从 8 张折射玻璃卡片 + 8 个嵌套玻璃输入框，收敛为 2 张 `IosFormCard` 分组表单卡片（用户名 / 对外展示；7 个选填字段 + 各自展示开关），仅保留底部 1 张 `GlassCard` 预览卡，大幅减少玻璃着色器层数与嵌套折射。
- 输入行改为 iOS 设置式布局：左侧 108pt 标签、右侧右对齐输入框、行高 ≥52、透明无框输入，长度限制改用 `LengthLimitingTextInputFormatter` 不再显示计数器；错误提示使用 `danger` 红色加粗。
- 首次启动标题升级为大标题 28pt `AppText.display`，说明文案 17pt；分组标题与提示层级对齐耄耋阅读。
- 保留全部 key：`profile-form-card`、`profile-username-input/error`、`profile-show-overall`、`profile-field-card-<key>`、`profile-<key>-input/visible/hint`、`profile-preview`、`profile-save`。

### 2. 校区确认弹层
- 弹层标题前增加 28×28 定位图标底，校区名与距离信息右移对齐；保留 `GlassModalSheet` 玻璃面板与「在此校区约跑」主按钮。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M58 APK。

---

## M59：关于页卡片化、资料预览实时联动与 Tab 切换性能优化

### 1. 关于页
- 顶部改为玻璃 Hero 卡片：72pt 圆角应用图标底、标题、版本号与「开源 · 自用 · 无账号 · 无商业化」强调色文案。
- 下方为 `IosFormCard` 分组信息卡（28×28 图标底 + 标题/正文）：选校区与约跑说明、使用边界、OpenStreetMap 地图数据声明；保留全部原有说明文案。

### 2. 资料页预览实时更新
- 预览卡改为单独 `ListenableBuilder` 监听 8 个输入控制器：输入用户名 / 选填资料时预览内容实时更新，且只重建预览子树，不再触发整个资料表单重建。

### 3. Tab 切换性能
- `HomeShell` 缓存已访问 tab 的页面 widget 实例：切换约跑 / 记录 / 设置时相同 widget 实例直接跳过整棵子树重建，地图、玻璃卡片与列表不重复 build；未访问 tab 仍保持首次进入才惰性构建。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M59 APK。

---

## M60：跑步页按需重建、记录列表行与破坏性按钮触感

### 1. 跑步进行页按需重建
- 移除整页级 `ListenableBuilder`：页面只在「状态 / 保存中」变化时重建（`_onTrackingChanged` 严格比较 status 与 isSaving）。
- 每秒计时与定位更新仅重建对应小块：三列大数字玻璃卡、目标进度玻璃卡、轨迹地图包装、最新分段/暂停提示各自独立监听 `RunTrackingController`；页头、返回/目标按钮、暂停/结束按钮与底部说明不再每秒重建。
- 轨迹地图仍复用整棵玻璃地图缓存，数字刷新时不重建 `GlassContainer` 与 `FlutterMap`。

### 2. 记录列表行统一
- 月度分组的跑步记录行增加 28×28 图标底、行间改用缩进 56 的分隔线、右侧 chevron 改为 18pt `chevron_forward`，与房间/设置/关于等 iOS 列表行保持一致；保留 `run-row-<id>`、`run-detail-open-<id>` 与左滑删除。

### 3. 触感反馈
- `SecondaryButton` 在 `destructive: true` 且可点击时增加 `HapticFeedback.mediumImpact()`，退出房间/匹配池、删除记录等危险操作有更明确的触感区分；普通次要按钮保持无额外震动。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M60 APK。

---

## M61：空状态 iOS 化与扫码页取景框 / 提示玻璃卡

### 1. 空状态组件
- `EmptyState` 图标由平铺 44pt 灰图标升级为 64×64 圆角 18 `accentSoft` 图标底 + 30pt 强调色图标。
- 主 / 次操作按钮统一约束最大宽度 280 并撑满宽度，居中排版更接近 iOS 空状态；所有页面空状态一次性同步生效，保留原有标题、说明与按钮回调。

### 2. 扫码加入页
- 相机预览上叠加静态取景框四角（`CustomPainter` 绘制、`shouldRepaint=false`，不随相机帧重绘），无额外动画开销。
- 底部状态 / 错误 / 操作提示收进 `GlassCard` 玻璃提示卡，与全局玻璃卡片风格统一；保留 `room-qr-scanner`、`scan-room-error` 与相机错误 / 加载占位。
- 提升 `EmptyState` 主次按钮在窄屏下的点击区域一致性。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M61 APK。

---

## M62：记录页统计玻璃卡片合并

### 1. 统计区卡片收敛
- 本周 / 本月 / 本周目标由 3 张独立折射玻璃卡片合并为 1 张 `GlassCard`：本周与本月之间用 0.5pt 竖向分隔线，本周目标区用横向分隔线隔开，保持「本周 / 本月 / 本周目标」全部 key 与文案。
- 「近 7 天」柱状图与「个人纪录」合并为 1 张 `GlassCard`，中间以 0.5pt 分隔线隔开。
- 底部「累计」行收进 1 张紧凑 `GlassCard` 信息行；统计区玻璃着色器层数由 5 层降为 3 层，减少记录页滚动时的折射计算开销。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M62 APK。

---

## M63：首页校区行与地图合并玻璃卡片、选项弹层触感

### 1. 首页玻璃卡片收敛
- 当前校区行与校区地图由 2 张独立玻璃卡片合并为 1 张 `GlassCard`：校区行下方以缩进分隔线衔接地图，地图内边距 6；首页首屏玻璃着色器层数减少 1 层，校区行与地图整体感更强。
- 保留 `campus-map`、`campus-map-tiles`、`campus-map-circle`、`campus-map-markers`、`map-spot-<id>`、`campus-map-attribution` 等地图 key 与校区行点击切换校区逻辑。

### 2. 单选弹层触感
- `GlassOptionSheet` 选项点击时增加 `HapticFeedback.selectionClick()`，选目标距离 / 配速 / 每周跑量 / 集合点时触感与底部 Dock 选中一致；保留所有 `optionKey` 与返回值逻辑。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M63 APK。

---

## M64：聊天室消息气泡与输入框 iOS 化

### 1. 消息气泡
- 房间聊天室消息气泡改为 18pt 圆角、靠发送方一侧下角收紧为 6pt，对齐 iOS 消息气泡轮廓；保留「我 / 对方昵称 + 时间 + 正文 + 截断提示」与 `chat-message-<index>` key。
- 自己消息保持 accent 底 + onAccent 文字，对方消息保持浅灰玻璃底 + 分隔描边，深色模式沿用语义色。

### 2. 输入框
- 聊天输入框圆角由 8pt 调整为 18pt 胶囊，与 44pt 发送按钮高度对齐；沿用 `GlassLevel.subtle`（minimal 质量，无着色器开销），保留 `chat-input`、`chat-send`、`chat-hint` 与发送逻辑。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M64 APK。

---

## M65：附近房间详情弹层 iOS 分组表单化

### 1. 弹层详情重排
- 附近房间详情弹层标题前增加 28×28 Wi-Fi 图标底，校区与集合点标题右移对齐。
- 房间码、出发时间、距离 · 配速、人数、发现方式、备注、房主资料从纯文本堆叠改为 `IosFormCard` 白色分组表单卡片：短值左标签右值、行高 ≥52；长文本（备注 / 房主资料）上下堆叠，行间使用 `IosFormSeparator` 缩进分隔。
- 说明文案与底部「申请加入 / 关闭」按钮保留，`nearby-room-sheet`、`nearby-sheet-join`、`nearby-sheet-close` 与所有文案值不变。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M65 APK。

---

## M66：房间「加入申请」合并为单张分组玻璃卡片

### 1. 申请人列表重排
- 房主端「加入申请」面板由「每位申请人各套一张 `GlassCard`」改为整组申请人共用一张 `GlassCard`（无内边距），多个申请人只渲染一层液态玻璃，降低折射着色器开销。
- 每位申请人拆为 `_ApplicantBlock`：标题行前置 28×28 `IosIconTile(person_fill)` 图标底，资料文本左缩进 40 与标题对齐；申请人之间用 `IosFormSeparator` 缩进分隔线隔开。
- 保留 `applicant-<token>`、`approve-applicant-<token>`、`reject-applicant-<token>`、`applicant-status-<token>` 全部 key 与「同意加入 / 拒绝 / 已拒绝 / 已过期」文案及审批逻辑。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **291 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M66 APK。

---

## M67：隐藏 Tab 暂停动画与重绘隔离

### 1. 首页外壳性能
- `HomeShell` 的 `IndexedStack` 每个页签外层包 `TickerMode(enabled: i == _tab)`：切到其他页签后，隐藏页签内的动画（指示器、地图动效等）暂停，不再空耗每帧调度；切回时恢复。
- 每个页签外层包 `RepaintBoundary`（key `home-tab-page-<i>`），页签内部重绘不会牵连其他页签或 Dock。
- 重复点击当前 Dock 页签直接返回，不再 `setState` 重建整个外壳；页签缓存实例保持不变。

### 2. 验证
- 新增 `widget_test.dart`「隐藏 tab 暂停动画并隔离重绘」用例：验证初始仅首页 Ticker 开启、切到记录后首页暂停/记录开启、重复点击当前页签状态不变。
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **292 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M67 APK。

---

## M68：启动并行加载与内置校区数据复用

### 1. 启动耗时
- `CampusRepository.loadBundled` 在进程内缓存解码后的 `CampusDataset`：内置 `campuses.json` 只读取、解析一次，控制器重建或「清除本地数据」重新读取时直接复用；解析失败会清空缓存以便下次重试。
- `CampusSelectionController._load` 把本地校区选择、内置校区数据、远程缓存三路读取改为同时发起，再按需等待结果，缩短冷启动到首页的等待时间。

### 2. 验证
- 新增 `campus_data_test`「内置资产解码结果在进程内复用」、`campus_remote_data_test`「启动并行读取本地选择、内置校区与远程缓存」两个用例。
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **294 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M68 APK。

---

## M69：跑步详情「公里分段」iOS 分组列表化

### 1. 分段列表重排
- 「公里分段」标题行前增加 28×28 `IosIconTile(timer)` 图标底。
- 每公里拆为 `_SplitRow`：左侧 28×28 强调色圆角编号块，中间「第 N 公里」+ 与上一公里差值副标题，右侧加粗配速；行高 ≥52，行间使用 `IosInsetSeparator` 缩进分隔线，卡片改为零内边距 + 内层分组留白。
- 趋势分析说明框与底部提示保留并补齐左右内边距；`run-split-*`、`run-split-pace-*`、`run-split-delta-*`、`run-split-insight`、`run-split-trend` 等 key 与文案均不变。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **294 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M69 APK。

---

## M70：offer 载荷缓存与聊天历史只读视图

### 1. 局域网 / 蓝牙广播
- `LocalRoomHostSession.offerPayload()` / `bleOfferPayload()` 增加缓存：成员人数、房间信息、房主资料没有变化时直接复用同一份已编码字节，附近多台设备同时探测不再反复做 JSON 编码 + UTF-8 编码。
- 成员加入 / 离开 / 审批通过（`_syncCount`）、`updateRoom`、`updateHostSummary` 时失效缓存，下一次探测立即按最新状态重编。

### 2. 聊天与申请人列表
- `RoomChatHub.history` 改为缓存一个 `UnmodifiableListView`（同一底层列表的只读视图），每次读取不再复制整份历史；新消息加入后视图立即可见，外部仍不可修改。
- 房间详情页的待审批人数改为直接基于已取到的 `applicants` 列表过滤，不再二次重算并重排整份申请人列表。

### 3. 验证
- 新增 `test/host_offer_cache_test.dart` 2 条：offer 载荷复用与三种失效场景（加入、改备注、改房主资料）、聊天历史只读视图与新增可见。
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **296 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M70 APK。

---

## M71：记录页按需构建与设置行按压反馈

### 1. 记录页性能
- `RunListPage` 由一次性构造全部子项的 `ListView(children: ...)` 改为 `ListView.builder`：统计区、提示、月份标题、月份玻璃卡片与底部按钮按索引按需构建，记录很多时首屏只构建视口附近的卡片与行。
- 保留 `run-month-*`、`run-month-summary-*`、`run-row-*`、`run-detail-open-*` 等全部 key 与原有间距、左滑删除、月份分组逻辑。

### 2. 设置页触感与按压态
- 设置行由 `GestureDetector` 改为无内边距 `CupertinoButton`（最小高度 52，按压透明度 0.55），点按带 `HapticFeedback.selectionClick()`，与 Dock / 选项弹层的 iOS 触感层级一致。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **296 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M71 APK。

---

## M72：聊天室局部刷新、断线重连与分段分析缓存

### 1. 聊天室只刷新消息区
- `RoomDetailPage` 新消息到达时不再调用整页 `setState`，改用独立 `ValueNotifier<int>` 驱动 `ValueListenableBuilder` 只重建消息气泡区；测试用静态标题 widget 实例 identity 验证其它区域不重建。
- 消息去重由 `List.any` 线性扫描改为 `Set<String>` 按消息 id O(1) 去重。

### 2. 成员聊天通道失败可重试
- 通道 `start()` 抛错时清理失效 `_chatChannel` 与订阅，不再停留在「本地直连」假状态；房间聊天室显示「重试连接」按钮（`room-chat-retry`），重新走连接流程并清空旧提示。

### 3. 详情分段分析与行按压反馈
- `RunDetailPage` 把 `analyzeSplits` / `compareSplits` 缓存到 State，仅在 `session` 变化时重算，导出 / 分享 / 删除按钮引起的局部重建不再重复排序分析分段。
- 校区主页「当前房间」行改为 `CupertinoButton`（按压透明度 0.55 + `HapticFeedback.selectionClick()`），与设置页行触感一致。

### 4. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **298 条全部通过**（新增 `test/room_chat_panel_test.dart` 2 条）；构建并交付仅含 `arm64-v8a` 的 M72 APK。

---

## M73：跑步追踪零重复分配与最新分段增量缓存

### 1. 只读视图复用
- `RunTrackingController.points` 由每次访问 `List.unmodifiable(_points)`（整表复制）改为复用同一个 `UnmodifiableListView<RunPoint>`；每秒计时刷新不再复制整份轨迹点列表。
- `RunSplitAccumulator.splits` 同样复用 `UnmodifiableListView<RunSplit>`，控制器 `splits` 保持只读语义且零分配。

### 2. 最新分段差值增量维护
- `RunSplitAccumulator` 在完成新一公里时顺手记录 `latestComparison`（与 `compareSplits` 同样的忽略无效分段口径），跑步页状态栏直接读取，不再每秒获取分段列表并调用 `compareSplits` 排序计算。
- 跑步地图 `_RunTrackMap.didUpdateWidget` 改用「上次绘制末点」身份判断新增轨迹点，兼容复用的只读视图，避免旧/新 widget 指向同一视图而漏掉自动跟随。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **300 条全部通过**（新增 `test/run_tracking_cache_test.dart` 2 条）；构建并交付仅含 `arm64-v8a` 的 M73 APK。

---

## M74：聊天室输入区局部刷新

### 1. 发送状态与提示不再整页重建
- `RoomDetailPage` 新增独立 `_chatComposerRevision`（`ValueNotifier<int>`），把「空消息提示 / 发送中禁用 / 发送按钮文案 / 输入框占位」所在输入区包进 `ValueListenableBuilder`。
- `_sendChat` 中设置 `_chatSending`、`_chatHint`、清空输入框后改为 `_chatComposerRevision.value++`，不再调用整页 `setState`，因此发送每条消息不会重算、重绘房间信息 / 成员 / 到场确认等其它区域。
- `room_chat_panel_test` 增加断言：空消息提示与发送消息后，静态标题 widget 仍保持同一实例（页面未整页重建）。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **300 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M74 APK。

---

## M75：历史记录分批并发读取与校区主页行触感

### 1. 跑步记录分批并发加载
- `RunRepository.list()` 先收集目录内的 `.json` 文件，再按每批最多 8 个文件用 `Future.wait` 并发读取与解析，最后统一按 `startedAt` 倒序排列；仍跳过损坏 JSON、非文件条目和非 `.json` 文件，同时限制并发文件句柄数量。
- `test/run_session_test.dart` 新增 20 条记录（跨多个读取批次）+ 坏文件 / 目录干扰的回归测试，确认全部记录读取完整且顺序正确。

### 2. 校区主页行按压反馈
- `CampusHomePage` 的当前校区行与快速匹配 / 我要当房主 / 输入房间码 / 附近房间 / 扫码加入 5 个操作入口由 `GestureDetector` 改为 `CupertinoButton`（最小高度 52、按压透明度 0.55、`HapticFeedback.selectionClick()`），与设置页、当前房间行触感统一。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **301 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M75 APK。

---

## M76：历史记录后台 Isolate 解析

### 1. 不阻塞 UI 线程加载记录
- `RunRepository.list()` 在发现的 `.json` 记录文件超过 4 个时，通过 `Isolate.run` 把文件读取、JSON 解码与 `RunSession.fromJson` 放到后台 isolate 执行，完成后返回按 `startedAt` 倒序排列的记录列表；少量文件（≤4）仍在当前 isolate 直接读取，避免无谓的 isolate 启动开销。
- 后台解析继续按每批最多 8 个文件并发读取，并跳过损坏 JSON、非文件条目与非 `.json` 文件；M75 新增的 20 条记录跨批次回归测试同时覆盖该 isolate 路径。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **301 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M76 APK。

---

## M77：跑步小地图按轨迹点增量更新与附近房间行按压反馈

### 1. 跑步小地图只在新轨迹点到达时重建
- `_RunTrackMap` 改为直接监听 `RunTrackingController`，记录已绘制的轨迹点数量与末点身份；每秒计时刷新或同一点通知时直接返回，不再触发地图 `State.setState` 与父级 `ListenableBuilder` 重建，只有新增轨迹点（或重试清空）时才重建并自动跟随视野。
- 瓦片层 `TileLayer` 按瓦片源缓存并复用同一 widget 实例，新轨迹点重建折线层 / 当前点标记时 Flutter 跳过瓦片层子树更新，避免瓦片重新加载。

### 2. 附近房间列表行 iOS 按压反馈
- `_NearbyRoomRow` 的整行点击区域由 `GestureDetector` 改为 `CupertinoButton`（`pressedOpacity: 0.55`、`HapticFeedback.selectionClick()`），保留「申请加入」独立按钮、加入中指示器与只读箭头布局。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **302 条全部通过**（新增「跑步页新增轨迹点重建地图时复用瓦片层实例」）；构建并交付仅含 `arm64-v8a` 的 M77 APK。

---

## M78：记录页统计与月份分组缓存 + 房间详情操作行按压反馈

### 1. 记录页避免重复统计与分组
- `RunStatsSection` 改为带 `AutomaticKeepAliveClientMixin` 的 StatefulWidget，按「记录列表身份 + 本地自然日」缓存本周 / 本月 / 累计 / 近 7 天 / 个人纪录及柱状图最大值：滚动离开视口后仍保留统计区状态，设置每周目标时只重算目标进度，记录列表变化或跨自然日自动重算。
- `RunListPage` 缓存 `groupRunsByMonth` 结果，仅在控制器给出新的记录列表时重新分组和排序，页面重建或列表滚动不再重复排序全量记录。

### 2. 房间详情操作行 iOS 按压反馈
- `_RoomActionRow` 由 `GestureDetector` 改为 `CupertinoButton`（`pressedOpacity: 0.55`、`HapticFeedback.selectionClick()`），分享房间信息 / 显示房间二维码 / 共享给附近设备 / 复制房间码 / 编辑房间信息均有一致的 iOS 按压反馈与触感，禁用态保持灰色不可点。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **303 条全部通过**（新增「统计缓存按自然日失效：跨到下周一后本周统计归零」）；构建并交付仅含 `arm64-v8a` 的 M78 APK。

---

## M79：跑步详情操作区隔离重建 + 记录列表行按压反馈

### 1. 详情页导出 / 分享 / 删除只重建操作区
- 将导出 GPX、分享文字摘要、删除记录及其提示拆分为独立的 `_RunDetailActions` StatefulWidget，由它持有 `_exporting` / `_sharingSummary` / `_summaryShared` / `_summaryFailed` / `_deleting` 与按钮锚点 GlobalKey；这些状态变化只重建操作区，不再触发上方汇总卡片、轨迹地图与公里分段列表重建。
- `RunDetailPage` State 只保留记录本身的分段分析与对比结果，会话变化时仍按需重算。

### 2. 记录列表行 iOS 按压反馈
- `_RunRow` 点击区域由 `GestureDetector` 改为 `CupertinoButton`（`pressedOpacity: 0.55`、`HapticFeedback.selectionClick()`），保留左滑删除 `Dismissible` 与全部行内信息布局。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **304 条全部通过**（新增「分享中局部重建不重建上方汇总与公里分段」）；构建并交付仅含 `arm64-v8a` 的 M79 APK。

---

## M80：选择行 / 单选弹层 / 分段控件统一 iOS 按压反馈

### 1. 剩余可点列表行与分段控件统一为 CupertinoButton
- 校区搜索结果行 `_SearchResultRow`、定位候选行 `_CandidateRow`、创建房间 `_TapRow`、快速匹配 `_PickerRow` 由 `GestureDetector` 改为 `CupertinoButton`（`pressedOpacity: 0.55`、`HapticFeedback.selectionClick()`），与已统一的首页 / 附近房间 / 记录列表 / 房间操作行保持一致。
- 单选弹层 `glass_option_sheet` 的选项行与取消按钮、配速工具模式分段控件同样改为 `CupertinoButton` 按压变淡 + selectionClick，保留选中态、分隔线、圆角底与语义标记。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **305 条全部通过**（新增「配速模式分段控件使用 iOS 按压变淡反馈」）；构建并交付仅含 `arm64-v8a` 的 M80 APK。

---

## M81：房主申请列表缓存与申请区局部刷新

### 1. 申请列表复用只读排序缓存
- `LocalRoomHostSession.applicants` 改为缓存已按申请时间倒序排列的只读列表，新增申请、同意、拒绝、离开与 sweep 过期 / 清理时通过 `_notifyApplicants` 或对应无效化点使缓存失效；`sweep` 清理过期记录时只要数量变化也会通知刷新。页面因编辑房间、复制房间码等其它状态重建时不再重复构造与排序申请列表。

### 2. 加入申请区独立局部刷新
- 房主详情页的加入申请区改为 `_buildApplicantsPanel` 返回独立 `ValueListenableBuilder<int>`（监听 `_applicantsRevision`），收到新申请或申请状态变化时只重建申请区，不再触发整页 `setState`；房间头部、聊天室、到达等区域保持原 widget 实例。同意 / 拒绝操作本身仍按原逻辑更新房间人数与提示。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **307 条全部通过**（新增「申请列表复用已排序只读缓存，申请状态变化时失效重算」「房主收到新申请只局部刷新申请区，不重建房间头部」）；构建并交付仅含 `arm64-v8a` 的 M81 APK。

---

## M82：聊天分片编解码热路径减少临时分配

### 1. 按码点计算 UTF-8 字节数
- `encodeChatFrames` 不再为每个字符调用 `utf8.encode(String.fromCharCode(rune))` 分配临时字符串和字节列表，改用 `_runeUtf8Bytes` 按 Unicode 码点直接计算 1–4 字节长度（1 字节 ASCII、2 字节、3 字节中文、4 字节 emoji），用于超长判定、蓝牙截断与分片切分；分片写入改用 `StringBuffer.writeCharCode` 避免逐字符构造字符串。
- BLE 截断与 LAN 分片行为保持一致：4 字节 emoji 仍按总字节上限 60 字节截断，中文长消息按帧上限切分并能完整重组。

### 2. 帧解析复用正则
- `decodeChatFrame` 将 token / id 校验的两个 `RegExp` 提升为顶层静态实例，解析每个聊天分片时不再重复编译正则。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **308 条全部通过**（新增「聊天分片按 UTF-8 字节上限截断 4 字节 emoji 并可完整重组」）；构建并交付仅含 `arm64-v8a` 的 M82 APK。

---

## M83：跑步记录保存编码与写盘放入后台 Isolate

### 1. 长轨迹保存不阻塞 UI
- `RunRepository.save()` 在轨迹点数达到 128 时，把 `RunSession.toJson()` 编码、JSON 序列化与文件写入（含递归建目录与 flush）放到 `Isolate.run` 执行；少于 128 个点的短记录仍直接写盘，避免无谓的 isolate 启动开销。
- 新增顶层 `_writeRunSessionFile(path, session)` 统一两种路径的写盘逻辑；参数校验仍先在主 isolate 完成，避免非法 id 进入后台任务。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **309 条全部通过**（新增「轨迹点超过阈值时保存走后台 isolate，大记录仍完整落盘并可读回」）；构建并交付仅含 `arm64-v8a` 的 M83 APK。

---

## M84：GPX 导出拼接与写盘放入后台 Isolate

### 1. 长轨迹 GPX 导出不阻塞 UI
- 新增顶层 `writeRunGpxExport(root, session)` 统一 GPX 输出路径：轨迹点达到 128 时通过 `Isolate.run` 在后台执行 `buildRunGpx` XML 拼接与建目录 / flush 写盘，小记录直接写盘；`ShareGpxExporter` 改为复用该函数后再调用系统分享，行为与文件路径（`<documents>/exports/run_<id>.gpx`）保持不变。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **310 条全部通过**（新增「GPX 文件写入：大轨迹点记录走后台 isolate 并完整写出所有 trkpt」）；构建并交付仅含 `arm64-v8a` 的 M84 APK。

---

## M85：跑步地图轨迹坐标增量同步

### 1. 长距离轨迹不再逐点重建整段坐标
- 跑步页小地图改为在 State 内维护一份只读 `LatLng` 视图：新增轨迹点只追加对应坐标，重试 / 清空时才整份重建；绘制折线与自动跟随 `fitCamera` 直接复用同一份视图，不再每个定位点构造完整 `LatLng` 列表两次；连续定位到达时自动跟随合并为每帧一次。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **311 条全部通过**（新增「跑步页新增轨迹点增量复用已有点的 LatLng，不重建整段坐标」）；构建并交付仅含 `arm64-v8a` 的 M85 APK。

---

## M86：房主会话成员缓存与聊天文本规整

### 1. 聊天转发与发送热路径减少重复构造
- `LocalRoomHostSession` 的 `memberTokens` / `memberEndpoints` 改为只读缓存：成员加入、同意审批、退出、租约过期时同时失效；仅端点上报变化（地址或端口不同）时只失效端点缓存，重复上报同一端点直接复用；房主局域网 / 蓝牙发送直接传入缓存集合，不再每次 `.toList()` 复制。
- 聊天协议新增 `normalizeChatText`，把文本规整 / 截断逻辑从 `encodeChatFrames` 抽出复用但不再构造 JSON 分片帧；房主发送前校验改为只规整文本，发送时再由通道编码一次，避免每条消息多编码一整份分片。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **314 条全部通过**（新增「成员 token 与端点列表复用只读缓存，成员或端点变化后失效」「normalizeChatText 只规整文本不构造分片帧，截断 / 超长行为与编码一致」「房主聊天发送预处理直接复用文本规整：蓝牙超长截断并给出提示」）；构建并交付仅含 `arm64-v8a` 的 M86 APK。

---

## M87：成员侧聊天服务减少重复解码与复制

### 1. 成员聊天发送 / 轮询热路径优化
- `LanRoomChatService` 与 `BleRoomChatService` 的 `history` 改为缓存只读视图（同一实例、新消息立即可见、外部不可改），不再每次访问复制整份历史。
- 两种成员服务的 `send` 先保存生成的消息 id 再编码分片，直接用它构造本地消息，去掉为拿 id 而对首帧做一遍 `decodeChatFrame` 的 JSON 解码。
- 蓝牙成员聊天轮询复用同一个 `BleRoomTransport` 实例（`stop` 时释放），不再每 1.2 秒轮询都调用工厂新建传输对象。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **315 条全部通过**（新增「成员侧聊天服务复用历史只读视图，发送消息 id 与分片一致」）；构建并交付仅含 `arm64-v8a` 的 M87 APK。

---

## M88：跑步地图自动跟随改用增量包围盒

### 1. 自动跟随不再逐点扫描整段轨迹
- 跑步页小地图在增量同步轨迹坐标时同步维护最小 / 最大纬度与经度；自动跟随与初始适配改用 `CameraFit.bounds` 加包围盒，不再每来一个定位点就让 `CameraFit.coordinates` 重扫全部历史坐标；同步清理 / 重试时一并重置包围盒。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **315 条全部通过**（补充验证：新增轨迹点后自动跟随视野仍完整包含整段轨迹）；构建并交付仅含 `arm64-v8a` 的 M88 APK。

---

## M89：广东省内校区数据扩充

### 1. 校区数据扩展到 14 个地级市
- `assets/data/campuses.json` 从 16 个广州校区扩充到 **42 个广东省内校区 / 109 个校园跑集合点**（`updated_at` 更新为 2026-12-18）。
- 新增 26 个校区（各 2–3 个集合点，全部 `status = pending`、`source.type = manual`，`ref = 待核验：公开地图坐标估算（广东省内扩展）`）：深圳大学粤海校区、南方科技大学、哈尔滨工业大学深圳校区、香港中文大学深圳校区、深圳技术大学、中山大学珠海校区、北京师范大学珠海校区、暨南大学珠海校区、北京理工大学珠海校区、佛山大学仙溪校区、华南师范大学南海校区、佛山大学江湾校区、东莞理工学院松山湖校区、广东医科大学东莞校区、广东海洋大学湖光校区、广东医科大学湛江校区、岭南师范学院寸金校区、汕头大学桑浦山校区、广东以色列理工学院、惠州学院金山湖校区、电子科技大学中山学院、五邑大学、肇庆学院、韶关学院大学路校区、嘉应学院江北校区、广东石油化工学院官渡校区。

### 2. 测试与文档
- `test/campus_data_test.dart` 内置数据断言提升为至少 42 个校区，校验新增 26 个 id、全部 `province == 广东省`、覆盖 14 个地级市；`test/campus_remote_data_test.dart` 内置数据版本期望更新为 `2026-12-18`。
- README 核心功能 / 当前状态同步为 42 个校区、109 个集合点、覆盖广东 14 个地级市。

### 3. 验证
- `dart run tool/validate_campus_data.dart`：校区数据校验通过（42 个校区、109 个集合点）；`dart analyze lib test` 0 issue；`flutter test --timeout 30s` **341 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M89 APK。

---

## M90：校区搜索页城市筛选胶囊

### 1. 城市筛选 + 关键词叠加
- `CampusSearchPage` 在校区搜索框下方新增横向滚动的城市筛选胶囊（「全部」+ 按数据顺序去重的 14 个地级市：广州 / 深圳 / 珠海 / 佛山 / 东莞 / 湛江 / 汕头 / 惠州 / 中山 / 江门 / 肇庆 / 韶关 / 梅州 / 茂名），选中态使用主色 `accent` 与白色文字、未选中态使用分组底与 0.5pt 分隔线，带 `selectionClick` 触感反馈。
- 城市筛选与关键词搜索叠加生效：先按城市收窄，再匹配学校 / 校区 / 城市 / 区县 / 省份 / 展示名；已选城市不存在时自动按「全部」处理；搜索框提示改为「搜索学校、校区或城市」。
- 城市胶囊列表仅在搜索页构建，不改变首页校区推荐、确认 sheet 或远程校区数据结构。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **342 条全部通过**（新增 `campus_flow_test` 用例：点深圳只看深圳校区、叠加「南方科技」收窄到南方科技大学、切回全部仍保留关键词过滤）；构建并交付仅含 `arm64-v8a` 的 M90 APK。

---

## M91：补齐广东全部 21 个地级市校区

### 1. 校区数据 42 → 62
- `assets/data/campuses.json` 扩充到 **62 个广东省内校区 / 154 个校园跑集合点**，覆盖广东全部 21 个地级市（新增揭阳、汕尾、河源、阳江、云浮、清远、潮州）。
- 本批新增 20 个校区，均 `status = pending`、`source.type = manual`、`ref = 待核验：公开地图 POI 坐标`，校区中心与集合点坐标来自公开地图 POI（高德 / Bigemap 等公开数据，待人工核验）：华南农业大学五山校区、南方医科大学广州校区、广东财经大学广州校区、广东技术师范大学东校区、广州体育学院、广东第二师范学院海珠校区、广州航海学院黄埔校区、广州中医药大学三元里校区、华南理工大学广州国际校区、深圳大学丽湖校区、深圳职业技术大学留仙洞园区、深圳信息职业技术大学龙岗校区、广东工业大学揭阳校区、华南师范大学汕尾校区、广东技术师范大学河源校区、广东海洋大学阳江校区、广东药科大学云浮校区、广东金融学院清远校区、韩山师范学院中区、广东财经大学佛山校区。

### 2. 测试与文档
- `test/campus_data_test.dart` 内置数据断言提升为至少 62 个校区，校验新增 20 个 id 与广东全部 21 个地级市；README 核心功能 / 当前状态同步为 62 个校区、154 个集合点、21 个地级市。
- `test/run_flow_test.dart` 的 `_openRecordTab` 改为注入假校区仓库 + 已加载的 `CampusSelectionController`，避免测试里默认构造真实远程更新器时被网络状态影响导致 `pumpAndSettle` 偶发超时。

### 3. 验证
- `dart run tool/validate_campus_data.dart`：校区数据校验通过（62 个校区、154 个集合点）；`dart analyze lib test` 0 issue；`flutter test --timeout 30s` **362 条全部通过**；构建并交付仅含 `arm64-v8a` 的 M91 APK。

---

## M92：校区搜索索引与高校简称 / 组合词搜索

### 1. 预构建搜索索引 + 常用简称
- 新增 `lib/features/campus/domain/campus_search.dart` 的 `CampusSearchIndex`：把学校 / 校区 / 城市 / 区县 / 省份 / 展示名及高校简称一次性拼成小写检索串并去空白，输入关键词时只做 `contains`，不再每次按键重新 `join` / `toLowerCase`；索引按原始校区列表引用在 `CampusSearchPage` 内复用，远程数据刷新换新列表后自动重建。
- 内置 44 所高校常用简称 / 英文缩写（如华农 / 广财 / 深大 / 华工 / 中大 / 广工 / 广外 / 广中医 / 广药 / 广医 / 广师大 / 广体 / 广二师 / 广航 / 广金 / 南科大 / 深职大 / 深信院 / 佛大 / 莞工 / 广海 / 岭师 / 汕大 / 广以 / 韩师等），同校所有校区共享简称，并为每个简称生成「简称 + 校区名」「简称 + 城市」组合串，支持「深大丽湖」「华师南海」「广财佛山」等组合词。
- 关键词规整会忽略空格与大小写（「华师 南海」「SCAU」均可命中）；搜索框提示改为「搜索学校、校区、城市或简称」。城市筛选胶囊与简称关键词继续叠加生效。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **365 条全部通过**（新增 `CampusSearchIndex` 简称 / 组合词 / 空格 / 城市过滤 / 引用复用单测，以及搜索页输入「华农」「深大丽湖」的 widget 测试）；构建并交付仅含 `arm64-v8a` 的 M92 APK。

---

## M93：省外重点高校校区与省份 / 城市两级筛选

### 1. 校区数据 62 → 78，覆盖 6 个省级行政区 / 29 个城市
- `assets/data/campuses.json` 新增 16 个周边省份重点高校校区（48 个集合点）：广西大学主校区、广西师范大学雁山校区、桂林电子科技大学花江校区、海南大学海甸校区、海南师范大学龙昆南校区、中南大学岳麓山校区、湖南大学南校区、湖南师范大学二里半校区、湘潭大学主校区、南昌大学前湖校区、江西师范大学瑶湖校区、江西财经大学蛟桥园校区、厦门大学思明校区、福州大学旗山校区、福建师范大学旗山校区、华侨大学厦门校区。
- 新校区均为 `status = pending`、`source.type = manual`、`ref = 待核验：公开地图 POI 坐标`，校区中心与集合点坐标来自公开地图 POI 公开数据，待人工核验；广东 62 个校区与 21 个地级市覆盖保持不变，`note` 更新为 78 个校区、6 个省级行政区、29 个城市。

### 2. 省份 / 城市两级筛选 + 简称扩充
- `CampusSearchIndex` 新增 `provinces`、`citiesIn(province)`、`search(province:, city:, query:)` 与 `provinceShortName()`：按数据出现顺序去重省份，缓存每个省下属城市列表，支持「省份 + 城市 + 关键词」叠加过滤；简称库扩到 60 所高校，补充西大 / 广西师大 / 桂电 / 海大 / 海师 / 中南 / 湖大 / 湖南师大 / 湘大 / 昌大 / 江西师大 / 江财 / 厦大 / 福大 / 福建师大 / 华大及对应英文缩写。
- `CampusSearchPage` 在关键词框下新增横向省份筛选胶囊（全部 / 广东 / 广西 / 海南 / 湖南 / 江西 / 福建，短名显示）；下方的城市胶囊只展示当前省份下属城市，切换省份时自动清空已选城市并把城市列表滚回开头，重复点击已选胶囊不触发触感与重建。

### 3. 验证
- `dart run tool/validate_campus_data.dart`：校区数据校验通过（78 个校区、202 个集合点）；`dart analyze lib test` 0 issue；`flutter test --timeout 30s` **382 条全部通过**（更新内置数据省份 / 城市 / id / 简称断言，新增省份过滤、按省城市列表、简称「桂电」「厦大」「江西师大」单测，以及搜索页省份切换重置城市并联动城市胶囊的 widget 测试）；构建并交付仅含 `arm64-v8a` 的 M93 APK。

---

## M94：全国百校区（华东 / 华中 / 西南 / 华北 / 东北 / 西北）

### 1. 校区数据 78 → 100，覆盖 20 个省级行政区 / 43 个城市
- `assets/data/campuses.json` 新增 22 个全国重点高校校区（66 个集合点）：复旦大学邯郸校区、上海交通大学闵行校区、南京大学鼓楼校区、东南大学四牌楼校区、浙江大学紫金港校区、中国科学技术大学东校区、武汉大学本部、华中科技大学主校区、华中师范大学桂子山校区、四川大学望江校区、电子科技大学清水河校区、重庆大学 A 区、云南大学呈贡校区、北京大学燕园校区、清华大学校本部、中国人民大学中关村校区、南开大学八里台校区、大连理工大学凌水校区、吉林大学中心校区、哈尔滨工业大学一校区、西安交通大学兴庆校区、西北工业大学友谊校区。
- 新校区均 `status = pending`、`source.type = manual`、`ref = 待核验：公开地图 POI 坐标`；新增上海 / 江苏 / 浙江 / 安徽 / 湖北 / 四川 / 重庆 / 云南 / 北京 / 天津 / 辽宁 / 吉林 / 黑龙江 / 陕西 14 个省级行政区与 14 个城市；原有 78 个校区保持不变，`note` 更新为 100 个校区、20 个省级行政区、43 个城市。

### 2. 简称库 60 → 80 所高校与省份短名补全
- `CampusSearchIndex.schoolAliases` 新增复旦大学、上海交通大学、南京大学、东南大学、浙江大学、中国科学技术大学、武汉大学、华中科技大学、华中师范大学、四川大学、重庆大学、云南大学、北京大学、清华大学、中国人民大学、南开大学、大连理工大学、吉林大学、西安交通大学、西北工业大学及对应英文缩写（复旦 / 上海交大 / 上交 / 南大 / 东南 / 浙大 / 中科大 / 科大 / 武大 / 华科 / 华中师大 / 川大 / 重大 / 云大 / 北大 / 清华 / 人大 / 南开 / 大工 / 吉大 / 西安交大 / 西交 / 西工大）；电子科技大学、哈尔滨工业大学沿用已有简称覆盖新校区。
- `provinceShortName` 补齐 20 个省级行政区的短名映射（含直辖市与自治区），省份筛选胶囊不再逐个正则裁剪；`CampusSearchIndex` 的省份 / 城市 / 按省城市列表与搜索过滤自动适配 100 个校区。
- 搜索增加「简称精确命中优先」：`CampusSearchEntry` 缓存规整后简称集合，关键词完整命中某校简称（如「南大」「华科」）时只返回简称命中的校区，不再被「东南大学 / 湖南大学 / 中南大学 / 海南大学」等校名里的「南大」子串淹没；简称 + 校区 / 城市组合词仍走全文检索。

### 3. 验证
- `dart run tool/validate_campus_data.dart`：校区数据校验通过（100 个校区、268 个集合点）；`dart analyze lib test` 0 issue；`flutter test --timeout 30s` **404 条全部通过**（更新内置数据数量、22 个新 id、20 个省级行政区、43 个城市断言，新增 20 个高校简称、简称精确优先、直辖市短名与湖北 / 上海 / 北京 / 陕西省份过滤单测，地图 marker 测试自动覆盖 22 个新校区）；构建并交付仅含 `arm64-v8a` 的 M94 APK。

---

## M95：内地 31 个省级行政区全覆盖

### 1. 校区数据 100 → 111，覆盖内地全部 31 个省级行政区 / 54 个城市
- `assets/data/campuses.json` 新增最后 11 个省级行政区的 11 个重点高校校区（33 个集合点）：燕山大学主校区（河北秦皇岛）、太原理工大学迎西校区（山西太原）、内蒙古大学北校区（内蒙古呼和浩特）、山东大学中心校区（山东济南）、郑州大学主校区（河南郑州）、贵州大学花溪校区（贵州贵阳）、西藏大学河坝林校区（西藏拉萨）、兰州大学城关校区（甘肃兰州）、青海大学主校区（青海西宁）、宁夏大学贺兰山校区（宁夏银川）、新疆大学红湖校区（新疆乌鲁木齐）。
- 新校区均 `status = pending`、`source.type = manual`、`ref = 待核验：公开地图 POI 坐标`；`note` 更新为 111 个校区、内地全部 31 个省级行政区、54 个城市；原有 100 个校区保持不变。

### 2. 简称库 80 → 91 所高校与省级简称补全
- `CampusSearchIndex.schoolAliases` 新增燕山大学（燕大 / ysu）、太原理工大学（太理 / 太原理工 / tyut）、内蒙古大学（内大 / imu）、山东大学（山大 / sdu）、郑州大学（郑大 / zzu）、贵州大学（贵大 / gzu）、西藏大学（藏大 / xzu）、兰州大学（兰大 / lzu）、青海大学（青大 / qhu）、宁夏大学（宁大 / nxu）、新疆大学（新大 / xju），简称库共 91 所高校。
- `provinceShortName` 补齐全部 31 个内地省级行政区（含内蒙古 / 西藏 / 宁夏 / 新疆等自治区短名）；省份筛选胶囊、按省城市列表与简称精确命中逻辑自动适配 111 个校区。

### 3. 验证
- `dart run tool/validate_campus_data.dart`：校区数据校验通过（111 个校区、301 个集合点）；`dart analyze lib test` 0 issue；`flutter test --timeout 30s` **415 条全部通过**（更新数量、11 个新 id、31 个省级行政区、54 个城市断言，新增 11 个高校简称、自治区短名与山东 / 新疆 / 西藏筛选单测，地图 marker 测试自动覆盖 11 个新校区）；构建并交付仅含 `arm64-v8a` 的 M95 APK。

---

## M96：校区搜索页距离排序、结果数量与行缓存复用

### 1. 有定位时按距离排序并显示距离
- `CampusSearchPage` 使用 `lastFix.normalized()`（GCJ-02 先转 WGS-84）计算每个候选校区到定位点的 haversine 距离，有定位时将结果按距离由近到远排序；每行右侧在箭头前显示距离文案（小于 1 km 取整为 `N m`，1–10 km 保留一位小数 `X.X km`，10 km 以上取整 `X km`），无定位时保持原顺序且不显示距离；确认弹层的边缘距离也统一改用归一化坐标计算。
- 结果区上方新增一行说明：左侧显示「共 N 个校区」（key `search-result-count`），有定位时右侧显示「已按距离排序」（key `search-sorted-by-distance`）；空结果仍只显示空状态不显示数量。

### 2. 结果行缓存复用，减少输入与筛选时重建
- `_CampusSearchPageState` 新增按校区 id 的 `_rowCache`：相同校区的 `_SearchResultRow`（含稳定 key `search-result-<id>` 与点击回调）只创建一次，Flutter 对同一 widget 实例跳过子树重建；定位变化（`didUpdateWidget`）或校区索引因数据刷新重建时清空缓存，避免距离文案过期。
- 无新增依赖、权限与存储键；搜索索引、筛选栏与选中确认逻辑保持原样。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **416 条全部通过**（新增 `campus_flow_test` 测试：带 `lastFix` 时显示「共 111 个校区」「已按距离排序」与 `0 m` 距离，广州大学排在广州美术学院前，输入「广州大学」后数量收窄为「共 1 个校区」）；构建并交付仅含 `arm64-v8a` 的 M96 APK。

---

## M97：修复同日期旧缓存遮挡新内置校区数据

### 1. 问题与修复
- 背景：`campuses.json` 的 `updated_at` 只精确到日期，M89–M95 多次扩充校区时日期都还是 `2026-12-18`。旧版客户端拉过远程缓存后，`CampusSelectionController._load` 以 `cached.updatedAt >= bundled.updatedAt` 判断缓存优先，升级到包含 111 个校区的新 APK 后同日期旧缓存仍会命中，导致启动时继续显示旧的 62 / 78 / 100 个校区。
- 修复：缓存优先条件改为**严格晚于** `cached.dataset.updatedAt.compareTo(bundled.updatedAt) > 0`；同日期或更旧的缓存不再覆盖随包内置数据，同时仍以缓存 ETag 调 `refreshCampusData()` 做后台条件请求：远端有变更返回 200 后切到远程最新数据，返回 304 则继续使用内置新数据。日期更新的远程缓存仍按原逻辑优先，离线回退行为不变。
- 不新增依赖、权限与存储键，不改 `schema_version` 与 `updated_at` 展示格式（设置页仍显示「内置 · 2026-12-18」）。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **417 条全部通过**（`campus_remote_data_test` 新增「同日期旧缓存不覆盖内置新数据，仍带缓存 ETag 检查远程」：缓存内置同一天不同学校且 ETag 为 `"stale"` 时，启动来源为 bundled、首校为内置数据首校、请求仍携带 `"stale"`）；构建并交付仅含 `arm64-v8a` 的 M97 APK。

---

## M98：补齐 20 个重点高校校区（131 校区 / 361 集合点 / 56 城市）

### 1. 校区数据扩充
- 在 M95 的 111 个校区基础上新增 20 个遗漏的 985 / 211 / 双一流重点高校校区：北京航空航天大学学院路校区、北京理工大学中关村校区、北京师范大学北京校区、中国农业大学东校区、中央民族大学海淀校区、天津大学卫津路校区、东北大学南湖校区、同济大学四平路校区、华东师范大学闵行校区、南京航空航天大学明故宫校区、河海大学西康路校区、合肥工业大学屯溪路校区、中国海洋大学崂山校区、武汉理工大学马房山校区、华中农业大学主校区、中国地质大学（武汉）南望山校区、暨南大学石牌校区、西南交通大学犀浦校区、西南大学北碚校区、哈尔滨工程大学主校区。
- 每个校区配置 3 个校园跑集合点（共新增 60 个），坐标为公开地图 POI / 公开地图坐标估算，统一标记 `status: "pending"`、`source.type: "manual"`、`ref: "待核验：公开地图 POI 坐标"`；校区中心与集合点距离均在各自 `radius_m` 内。
- 数据总量更新为 **131 个校区 / 361 个集合点 / 31 个省级行政区 / 56 个城市**（新增沈阳市、青岛市；广东增至 63 个校区，暨南大学补全石牌校区+珠海校区两个校区）。

### 2. 搜索简称与测试
- `CampusSearchIndex.schoolAliases` 新增 17 所学校（北航 / 中国农大 / 中央民大 / 天大 / 东大 / 同济 / 华东师大 / 南航 / 河海 / 合工大 / 中国海大 / 武理工 / 华中农大 / 中国地大 / 西南交大 / 西南大 / 哈工程及英文缩写），共 **108 所**；已有学校（北京理工大学、北京师范大学、暨南大学）沿用原简称条目；「华农」仍精确指向华南农业大学，华中农业大学用「华中农大」，避免简称冲突。
- 更新 `campus_data_test`（数量下限 131、20 个新 id、新增城市、简称/城市/省份计数断言）与 `campus_flow_test`（搜索页「共 131 个校区」）；`campus_map_test` 自动遍历新校区校验 marker 与集合点。
- 省份短名与城市胶囊由数据动态生成，无需新增映射逻辑。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` 全部通过；`dart run tool/validate_campus_data.dart` 输出「131 个校区、361 个集合点」；构建并交付仅含 `arm64-v8a` 的 M98 APK。

---

## M99：远程旧版本校区数据不降级本机新数据

### 1. 问题与修复
- 背景：M97 只处理了本地缓存与内置数据的优先级；但后台刷新 / 手动检查更新收到远程 200 时，`CampusDataUpdater.refresh` 会无条件写缓存并让控制器切到远程数据。如果远程 CDN / Workers 仍停留在旧版本（`updated_at` 早于随包内置或本地已缓存版本），就会把 131 个校区的新数据降级回旧数据并覆盖缓存。
- 修复：`CampusDataUpdater.refresh` 增加可选参数 `minimumUpdatedAt`，解码远程响应后若 `dataset.updatedAt.compareTo(minimumUpdatedAt) < 0`，直接返回 `CampusRemoteNotModified`（不写缓存、不覆盖已有 ETag）；`CampusSelectionController._refreshRemote` 传入当前 `_dataUpdatedAt`。相同日期或更新的远程数据仍按原逻辑应用。
- 不新增依赖、权限与存储键；不清缓存、不改变 M97 的启动优先级与 ETag 条件请求流程。

### 2. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **438 条全部通过**（`campus_remote_data_test` 新增「远程旧版本 200 不降级本机新数据，也不污染缓存」：远程返回 `2026-12-17` 旧数据时来源保持 bundled、版本保持 `2026-12-18`、首校与数量仍为内置数据、缓存未被写入，随后手动刷新仍返回 upToDate）；构建并交付仅含 `arm64-v8a` 的 M99 APK。

---

## M100：第二批 20 个 211 / 双一流高校校区（151 校区 / 421 集合点 / 59 城市）

### 1. 校区数据扩充
- 在 M98 的 131 个校区基础上新增第二批 20 个 211 / 双一流重点高校校区：北京交通大学海淀校区、北京科技大学本部、北京林业大学主校区、上海大学宝山校区、华东理工大学徐汇校区、东华大学松江校区、南京理工大学南京校区、南京农业大学卫岗校区、苏州大学天赐庄校区、江南大学蠡湖校区、南京师范大学随园校区、中国矿业大学南湖校区、中国石油大学（华东）唐岛湾校区、西安电子科技大学北校区、西北大学太白校区、陕西师范大学雁塔校区、西南财经大学柳林校区、四川农业大学成都校区、大连海事大学主校区、东北师范大学人民大街校区。
- 每个校区配置 3 个校园跑集合点（共新增 60 个），坐标为公开地图 POI / 公开地图坐标估算，均标记 `status: "pending"`、`source.type: "manual"`、`ref: "待核验：公开地图 POI 坐标"`。
- 数据总量更新为 **151 个校区 / 421 个集合点 / 31 个省级行政区 / 59 个城市**：新增苏州市、无锡市、徐州市；江苏增至 10 个校区、北京 11 个、上海 7 个、西安 5 个、青岛 2 个、成都 4 个。

### 2. 搜索简称与测试
- `CampusSearchIndex.schoolAliases` 新增 20 所学校（北交大 / 北京交大、北科大 / 北京科大、北林、上大、华理、东华、南理工、南农、苏大、江大、南师大、矿大、中石大、西电、西北大、陕师大 / 陕西师大、西财、川农、大连海大、东北师大 / 东师及英文缩写），高校简称库扩到 **128 所**；「海大」仍指向海南大学、「西大」仍指向广西大学、「华农」仍指向华南农业大学，避免简称冲突。
- 更新 `campus_data_test`（数量下限 151、20 个新 id、新增城市、省市计数与简称断言）与 `campus_flow_test`（搜索页「共 151 个校区」）；`campus_map_test` 自动遍历新校区校验 marker 与集合点。
- 省份筛选胶囊与 59 个城市的动态城市胶囊自动适配，无需新增映射逻辑。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **458 条全部通过**；`dart run tool/validate_campus_data.dart` 输出「151 个校区、421 个集合点」；构建并交付仅含 `arm64-v8a` 的 M100 APK。

---

## M101：第三批 20 个 211 / 双一流高校校区（171 校区 / 481 集合点 / 62 城市）

### 1. 校区数据扩充
- 在 M100 的 151 个校区基础上新增第三批 20 个 211 / 双一流重点高校校区：北京工业大学平乐园校区、北京化工大学东校区、北京外国语大学海淀校区、中国传媒大学主校区、中央财经大学学院南路校区、对外经济贸易大学本部、华北电力大学北京校区、中国政法大学昌平校区、河北工业大学北辰校区、辽宁大学崇山校区、延边大学延吉校区、哈尔滨医科大学主校区、东北林业大学主校区、上海财经大学国定路校区、上海外国语大学松江校区、南京邮电大学仙林校区、安徽大学磬苑校区、西北农林科技大学北校区、石河子大学主校区、东北农业大学主校区。
- 每个校区配置 3 个校园跑集合点（共新增 60 个），坐标为公开地图 POI / 公开地图坐标估算，均标记 `status: "pending"`、`source.type: "manual"`、`ref: "待核验：公开地图 POI 坐标"`。
- 数据总量更新为 **171 个校区 / 481 个集合点 / 31 个省级行政区 / 62 个城市**：新增延吉市、咸阳市、石河子市；北京增至 19 个校区、上海 9 个、江苏 11 个、陕西 6 个、新疆 2 个、哈尔滨 5 个。

### 2. 搜索简称与测试
- `CampusSearchIndex.schoolAliases` 新增 20 所学校（北工大、北化、北外、中传、央财 / 中财 / 中财大、贸大 / 对外经贸、华电 / 华北电力、法大、河工大、辽大、延大、哈医大、东林 / 东北林大、上财 / 上海财大、上外、南邮、安大、西农 / 西北农林、石大、东北农大及英文缩写），高校简称库扩到 **148 所**；英文缩写 `lnu` 继续保留给岭南师范学院，辽宁大学只使用中文简称「辽大」避免冲突。
- 更新 `campus_data_test`（数量下限 171、20 个新 id、新增城市、省市计数与简称断言）与 `campus_flow_test`（搜索页「共 171 个校区」）；`campus_map_test` 自动遍历新校区校验 marker 与集合点。
- 省份筛选胶囊（31 个省级行政区）与 62 个城市的动态城市胶囊自动适配。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **478 条全部通过**；`dart run tool/validate_campus_data.dart` 输出「171 个校区、481 个集合点」；构建并交付仅含 `arm64-v8a` 的 M101 APK。

---

## M102：第四批 20 个 211 / 双一流高校校区（191 校区 / 541 集合点 / 64 城市）

### 1. 校区数据扩充
- 在 M101 的 171 个校区基础上新增第四批 20 个 211 / 双一流重点高校校区：中国矿业大学（北京）学院路校区、中国石油大学（北京）昌平校区、北京中医药大学和平街校区、首都师范大学本部、北京体育大学主校区、中央音乐学院本部、天津医科大学气象台路校区、中国药科大学江宁校区、南京信息工程大学主校区、南京林业大学新庄校区、南京中医药大学仙林校区、上海海洋大学临港校区、上海中医药大学张江校区、上海体育大学杨浦校区、上海音乐学院汾阳路校区、中南财经政法大学南湖校区、长安大学渭水校区、宁波大学主校区、山西大学坞城校区、河南大学明伦校区。
- 每个校区配置 3 个校园跑集合点（共新增 60 个），坐标为公开地图 POI / 公开地图坐标估算，均标记 `status: "pending"`、`source.type: "manual"`、`ref: "待核验：公开地图 POI 坐标"`。
- 数据总量更新为 **191 个校区 / 541 个集合点 / 31 个省级行政区 / 64 个城市**：新增宁波市、开封市；北京增至 25 个校区、上海 13 个、江苏 15 个、湖北 7 个、陕西 7 个、浙江 2 个、山西 2 个、河南 2 个。

### 2. 搜索简称与测试
- `CampusSearchIndex.schoolAliases` 新增 20 所学校（矿大北京、石大北京、北中医、首师大、北体 / 北体大、央音、天医大 / 天医、中国药大 / 药大、南信大 / 南信、南林、南中医、上海海大、上中医、上体 / 上体大、上音、中南财大 / 中南财经、长大、甬大、sxu、河大及英文缩写），高校简称库扩到 **168 所**。
- 简称冲突处理：「宁大」继续指向宁夏大学（宁波大学用「甬大」）、「山大」继续指向山东大学（山西大学用 `sxu`）、「矿大」继续指向中国矿业大学（北京用「矿大北京」）、「中石大」继续指向中国石油大学（华东）（北京用「石大北京」）。
- 更新 `campus_data_test`（数量下限 191、20 个新 id、新增城市、省市计数与简称断言）与 `campus_flow_test`（搜索页「共 191 个校区」）；`campus_map_test` 自动遍历新校区校验 marker 与集合点。
- 省份筛选胶囊（31 个省级行政区）与 64 个城市的动态城市胶囊自动适配。

### 3. 验证
- `dart analyze lib test` 0 issue；`flutter test --timeout 30s` **498 条全部通过**；`dart run tool/validate_campus_data.dart` 输出「191 个校区、541 个集合点」；构建并交付仅含 `arm64-v8a` 的 M102 APK。
