# 校园跑组团匹配软件

> 校园跑步约伴 App（Flutter）· 开源 · 自用 · 无账号 · 无商业化

[![Android CI](https://github.com/DRS6767/campus-run-match/actions/workflows/android.yml/badge.svg)](https://github.com/DRS6767/campus-run-match/actions/workflows/android.yml)

定位 → 给出附近「学校 + 校区」候选 → 用户确认或修正 → 进入对应校区匹配池 → 用房间码 / 局域网 / 蓝牙近场 / 二维码扫一扫 / 轻云约跑。

**自动识别只负责猜候选，永远不替你拍板。**

## 红线

以下 7 条任何 PR 都不碰：

1. 不做、不暗示、不优化「校园跑成绩」相关的任何功能：官方接口、成绩上传、虚拟定位、轨迹伪造、步频模拟、代登录、多开、接力、防检测。
2. README、UI、文案不出现「保过校园跑」「自动刷里程」「计入体育成绩」之类表述。
3. 不爬商业地图内部瓦片 / 私有 POI，不用任何校园跑 App 的接口或场地数据。
4. 不做高精度测绘和敏感地理采集，只存约伴需要的粗略位置。
5. 不强制收集学号、真实姓名、手机号。
6. 不做单点强制判定——系统说你在哪个学校不算数，用户说了算。
7. 不链接、不引用任何作弊脚本和逆向绕过项目。

## 当前状态

- **M1 完成**：Flutter 工程骨架（Android + iOS）、设计令牌（字号 / 色板 / 间距 / 圆角）、三个 tab 空壳、空状态组件。
- **M2 完成**：校区模型 + `assets/data/campuses.json`（4 条广州大学城 OSM 待核验示例）+ matcher 打分纯函数 + 坐标工具（WGS-84 / GCJ-02）+ 单测。
- **M3 完成**：定位页接入 `geolocator`（8 s 超时、高精度、权限拒绝 / 定位关闭 / 超时三种空状态都有出口），显示经纬度与 ±精度，并展示 matcher 候选；Android / iOS 定位权限声明已配。
- **M4 完成**：候选可点选 → 确认 sheet（校区名 + 距离 + 精度）→ 点「在此校区约跑」才写本地（`selected_campus_v1`）；重启直接进校区主页、不自动定位不弹窗；已确认校区候选置顶打 ✓；搜索校区可改选；设置页可切换 / 重置校区、清除本地数据（二次确认）。
- **M5 完成**：校区主页接入 `flutter_map` 地图（OSM 瓦片 + 固定显示「© OpenStreetMap contributors (ODbL)」署名、校区中心圈按 `radius_m` 绘制、集合点 marker 与列表一一对应）；4 个校区各补 1–2 个 OSM 待核验集合点；Android 加 `INTERNET` 权限；地图瓦片源可在 `lib/core/config/app_config.dart` 改，或用 `--dart-define=OSM_TILE_URL=...` 覆盖（默认用本机实测可达的 OSM 社区瓦片 `tile.openstreetmap.de`）。
- **M6 完成**：记录 tab + 校区主页「开始跑步」入口；跑步页三列大数字（距离 / 时长 / 配速）+ 轨迹小地图 + 暂停 / 继续 / 结束（二次确认，确认期间暂停计时）；仅前台定位流（Android 5 s 或位移 ≥ 10 m，iOS 位移 ≥ 10 m），过滤抖动与 >100 m 的低精度点，暂停期间不计时、不跨段累计距离；结束后写本机 `<app documents>/runs/<runId>.json`（`schema_version: 1`）；记录列表按时间倒序、左滑确认删除；设置页「清除本地数据」同时清校区选择与全部跑步记录；权限被拒 / 定位关闭 / 超时都有去设置或重试出口。
- **M7 完成**：房间码本地演示（`rooms_v1` + 匿名 `device_id_v1`）。校区主页可「创建房间」（选集合点 / 出发时间 / 可选距离与配速 / 人数上限 2–20 / 备注）→ 生成 6 位房间码并进入详情；也可「输入房间码加入」查本机已保存的房间（非法码 / 未找到 / 已过期分别提示）；详情显示房间码、校区、集合点、出发时间、距离 · 配速、人数、备注，未填项显示「未设置 / 无」，底部说明仅本机演示；「退出房间」二次确认后删除本机记录；房间创建后 24 小时自动过期；设置页「清除本地数据」同步清空房间与匿名设备 ID。房间不联网、不收集成员身份信息。
- **M8 完成**：新增 `.github/workflows/android.yml`（push main / PR / tag `v*` / 手动触发）：校验校区数据 → `flutter analyze` → `flutter test` → `flutter build apk --release --split-per-abi` → 上传 APK artifact；配置签名 Secrets 时用 release 签名，否则回退 debug 签名且 artifact 名标 `debug-signed`；新增纯 Dart 校验脚本 `tool/validate_campus_data.dart`；Android 应用名改为「校园跑组团匹配」；README 补齐 APK 下载、签名、CI、iOS 边界说明。
- **M9 完成（v1.1 首项）**：记录 tab 有记录时顶部显示「本周 / 本月」跑步汇总（总距离 + 次数 · 总时长）与「近 7 天」距离柱状图。统计按本地时区计算（周一为一周起点、自然月、近 7 天含今天），空列表保持原空状态不显示零统计；纯 Flutter 绘制，不引图表库，不改跑步记录存储格式。
- **M10 完成（v1.1 第二项）**：配速工具。记录页右上角「配速工具」进入独立页面，支持三种模式实时计算：算配速（距离 + 用时 → 每公里配速）、算用时（距离 + 目标配速 → 预计用时）、算距离（用时 + 目标配速 → 可跑距离）。切换模式保留已填输入；空输入或非法输入只显示占位并给出文案提示，不编造结果；分 / 秒超出 0–59 或距离 ≤ 0 时提示并回占位。
- **M11 完成（v1.1 第三项）**：跑步记录详情 + 导出 GPX。记录列表点击一条记录进入详情页，显示日期、距离 / 时长 / 配速、轨迹地图与轨迹点数；点「导出 GPX」生成 GPX 1.1 文件（`<app documents>/exports/run_<id>.gpx`，WGS-84 坐标 + UTC 时间，不补造轨迹点），再调系统分享面板发送或保存。没有轨迹点的记录显示占位且不能导出；导出失败有提示不崩溃。
- **M12 完成（v1.1 第四项）**：局域网房间发现（UDP 广播，前台手动开启）。房间详情页新增「共享给附近设备」开关，开启后仅在当前页面前台回应局域网发现请求，退出页面自动停止；校区主页新增「附近房间」入口，自动搜索同一 Wi-Fi / 热点内正在共享的房间并按出发时间排序，点进可查看房间码、校区、集合点、出发时间、距离 · 配速、人数、备注，只读展示不落盘（底部为「关闭」）。协议只收发房间信息，不带设备 ID、不上传互联网；校园网 AP 隔离 / 访客网络可能发现不到，页面有提示。
- **M13 完成（v1.1 第五项）**：房间二维码 + 扫码加入。本地房间详情页底部可「显示房间二维码」（白底黑码，深色模式也不反色），二维码载荷复用局域网 offer 协议并加 `campusrun:room:1:` 前缀，不包含设备 ID；校区主页新增「扫码加入」，用相机识别二维码后直接进入只读远程房间详情（不落盘、不依赖网络，也可在 AP 隔离 / UDP 不通时作为后备）。非法二维码提示「不是有效的房间二维码」，过期房间提示「房间已过期」且不跳转；相机仅本地识别，不拍照、不保存、不上传；Android / iOS 已声明相机权限与用途说明。
- **M14 完成（v1.1 第六项）**：校区数据远程更新（GitHub raw + ETag 缓存）。启动先用内置或较新的本地缓存数据，再后台静默请求 `assets/data/campuses.json`（带 User-Agent 与 `If-None-Match` 条件请求、5 s 超时）：304 表示没变；200 重新校验 schema 后写入本机缓存（`campus_data_body_v1` / `campus_data_etag_v1`）并刷新当前校区列表。网络失败、超时、非 200、非法 JSON 都静默回退本地数据，不弹窗不崩溃。设置页新增「校区数据」行显示当前版本（内置 / 已更新 · 日期），点按可手动检查更新并提示结果。只拉公开校区 JSON，不上传任何设备或用户信息；默认源可用 `--dart-define=CAMPUS_DATA_URL=...` 覆盖。
- **M15 完成（v1.1 第七项）**：房间二维码图片分享。房间二维码页新增「分享二维码图片」按钮，把当前房间二维码渲染成 1024×1024 白底黑码 PNG（固定白底黑码，深色模式也不反色），写到 `<app documents>/exports/room_<code>.png` 后调系统分享面板发送或保存；生成 / 分享失败显示「分享失败，请重试。」可再点重试，不崩溃。PNG 只包含房间二维码内容，不包含设备 ID，也不会上传。
- **M16 完成（v1.1 第八项）**：蓝牙 BLE 前台近场发现。房间详情页「共享给附近设备」现在同时开启局域网 UDP 与蓝牙前台广播（任意一路成功即可，退出页面自动停止）；「附近房间」同时搜索同一 Wi-Fi 与附近 10–50 米（蓝牙前台）正在共享的房间，只显示当前校区且未过期的房间，自动合并去重并标注「Wi-Fi / 蓝牙」来源。蓝牙广播只暴露自定义 Service UUID，完整房间信息放在只读 GATT 特征中（上限 480 字节，备注超长自动截断，不含设备 ID）；两路都失败才提示检查 Wi-Fi / 蓝牙 / 附近设备权限。仅前台、需手动开启，不后台扫描；真机互通待两台设备验证。
- **M17 完成（v1.1 第九项）**：集合点到场确认（本地定位校验 + 本机记录）。本地房间详情页在集合点有坐标时显示「到场确认」：点按后单次定位（GCJ-02 自动转 WGS-84），在集合点 150 米内则记录「已到场 · 时间」并存本机；超出范围提示「距离集合点约 X 米，进入 150 米内再确认。」；权限被拒 / 定位关闭 / 超时 / 失败分别有提示，不崩溃。到场记录只在本机按房间码保存，不上传、不同步给其他人；退出房间或「清除本地数据」一并删除。
- **M18 完成**：校区主页「当前房间」快捷入口。校区主页自动读取本机房间，只列出当前校区且未过期的房间（按出发时间从早到晚排序），显示房间码、集合点与出发时间；点按直接进入房间详情，创建 / 输入房间码返回或退出房间后列表自动刷新；无房间或读取失败时静默隐藏，不影响其它入口；不新增后端、不收集任何身份信息。
- **M19 完成**：房间文字邀请分享。本地房间详情页新增「分享房间信息」，生成包含房间码、校区、集合点、出发时间、距离 · 配速、人数与备注的邀请文字（不含设备 ID / 内部 ID），调起系统分享面板发送；成功后提示「已生成房间邀请文字，可通过系统分享发送。」，失败提示「分享失败，请重试。」可重试；远程只读房间不显示该入口；不新增依赖、权限与后端。
- **M20 完成**：跑步记录公里分段。跑步过程中按累计距离自动切出完整 1 公里分段，跨整公里时按位移比例插值该公里有效用时（暂停期间不计时，未满 1 公里不计分段）；结束后随记录一并保存在本机 JSON 的可选 `splits` 字段（旧记录没有该字段仍可正常读取）；跑步记录详情新增「公里分段」列表，显示每公里用时即配速。不新增依赖、权限与上传。
- **M21 完成**：跑步记录文字摘要分享。跑步记录详情页新增「分享文字摘要」，生成包含日期、距离、时长、平均配速与公里分段的文字（不含轨迹坐标与内部 ID），调起系统分享面板发送；无轨迹点的记录也可分享；成功 / 失败有提示可重试，默认文案说明不含轨迹坐标；不新增依赖、权限与上传。
- **M22 完成**：跑步页实时分段提示。跑步中跑满整公里后，跑步页状态行即时显示最近一个完整公里分段（如「第 1 公里 · 5'00"」）；暂停时仍显示暂停提示，未满 1 公里不显示；结束保存后与详情页「公里分段」一致；不新增依赖、权限与上传。
- **M23 完成**：复制房间码。本地房间详情页新增「复制房间码」，点按把 6 位房间码写入系统剪贴板并提示「已复制房间码。」；失败提示「复制失败，请重试。」不崩溃；远程只读房间不显示该入口；仅本机剪贴板，不新增依赖、权限与上传。
- **M24 完成**：外观设置。设置页新增「外观」，可选「跟随系统 / 浅色 / 深色」并记住本机选择；切换后全站主题立即生效，系统为深色时选浅色也能覆盖；不新增依赖、权限与上传。
- **M25 完成**：创建房间预填上次内容。成功创建房间后，本机记住集合点、人数上限、距离、配速与备注；下次打开创建房间自动预填（集合点失效回退第一个，人数限制 2–20）；读写失败不阻塞创建；清除本地数据时一并清掉草稿；不新增依赖、权限与上传。
- **M26 完成**：跑步详情页删除记录。记录详情页底部新增「删除记录」，二次确认后删除本机记录文件并回到记录列表；删除失败提示可重试且停留在详情页；取消不删除；不新增依赖、权限与上传。
- **M27 完成**：跑步记录按月分组。记录列表按本地自然月分组（从新到旧），每组显示「YYYY年M月」与当月次数 · 距离小计，组内仍按开始时间倒序；删除记录后小计同步更新；不新增依赖、权限与上传。
- **M28 完成**：记录页累计统计。记录页在近 7 天柱状图下方显示全部记录的「累计」里程、次数与总时长，不限于本周 / 本月；删除记录后同步更新；不新增依赖、权限与上传。
- **M29 完成（v1.1 最后一项：轻云房间）**：后端采用 Cloudflare Workers + D1（`cloudflare/`：创建 / 按 6 位码查房 / 房主删除三个接口、D1 schema、wrangler 配置与 Node 内存 D1 测试）。客户端新增轻云 API、房主缓存（`cloud_rooms_v1`，只存本机房主令牌）、本地 + 轻云混合仓库与 `--dart-define=CLOUD_ROOM_API_BASE=...` 开关：配置后创建房间写云端；输入房间码先查本机、再查本机房主缓存、最后查云端；别人的轻云房间进入只读详情（底部提示来自轻云，不显示退出 / 附近共享 / 二维码 / 复制码），房主退出会请求云端删除并清本机缓存；未配置时保持纯本地。服务端只存房间公开信息与房主令牌 SHA-256 哈希，不存设备 ID / 账号 / 位置，固定 24 小时过期并顺带清理过期房间；部署步骤见 [cloudflare/README.md](cloudflare/README.md)。
- **M30 完成**：轻云房间匿名限流（补齐蓝图 R7）。Worker 对创建（默认 20 次 / IP / 小时）、查房（默认 30 次 / IP / 分钟）、房主删除（默认 30 次 / IP / 分钟）按固定时间窗计数，超限返回 `429` + `Retry-After` + `{error:"rate_limited", retry_after_seconds}`；计数 key 是「动作 + 时间窗 + IP」的 SHA-256 哈希，不存原始 IP，窗口结束自动清理过期计数；D1 新增 `rate_limits` 表，阈值可用 `RATE_LIMIT_CREATE_MAX` / `RATE_LIMIT_LOOKUP_MAX` / `RATE_LIMIT_DELETE_MAX` 覆盖。客户端把 429 映射成「操作太频繁，请稍后再试」：查房、创建房间、房主退出都有对应提示且不崩溃，退出被限流时保留房间可重试。升级已有 D1 需重新执行一次 `schema.sql`。
- **M31 完成**：房间信息编辑（本机 + 轻云房主）。房间详情页底部新增「编辑房间信息」：预填原集合点 / 出发时间 / 距离 / 配速 / 人数 / 备注，可修改并保存；房间码、校区、创建时间、24 小时有效期与房主令牌不变，过期房间与只读远程房间不显示入口；本机房间写本机，轻云房主房间通过 Worker 新增的 `PUT /v1/rooms/:code`（Bearer 房主令牌）更新云端并同步本机缓存；集合点变化后会清掉该房间本机的到场确认记录。失败提示「操作太频繁，请稍后再试」/「房间已失效，无法保存」/「保存失败，请重试」并留在弹层可重试；不新增依赖、权限与个人信息上传。升级线上 Worker 只需重新 `npx wrangler deploy`（无新表）。
- **M32 完成**：自动匹配池（像游戏匹配一样，不再手动输房间码）。校区主页新增「快速匹配」：选集合点 / 出发时间窗（30 / 60 / 120 分钟内）/ 距离范围（不限、3–5 km、5–8 km、8 km 以上）/ 配速范围（不限、5'00"–6'30"、6'30"–8'00"、8'00" 以上）/ 人数上限（2–20），点「开始匹配」自动进入房间详情。Worker 新增 `POST /v1/match`：同校区、时间窗重叠、距离与配速范围重叠（null 为不限）且未满员的最早池房间自动安排进入并原子占用名额；没有合适的池则由当前用户创建新池房间。第一个匹配的人成为房主（返回 `owner_token`），后面匹配的人成为成员（返回 `member_token`），不需要输入房间码；成员详情只读、不显示编辑 / 分享 / 二维码，退出只释放名额不删房间（`DELETE /v1/rooms/:code/members`，Bearer 成员令牌）。D1 新增 `match_pools`（时间窗、距离 / 配速范围、`joined_count`）与 `match_members`（只存成员令牌 SHA-256 哈希，不存原始令牌 / 设备 ID / 账号）；匹配与成员退出各有独立匿名限流桶（默认 30 次 / IP / 分钟，`RATE_LIMIT_MATCH_MAX` / `RATE_LIMIT_LEAVE_MAX` 可覆盖）；房主删除池房间会清理池与成员记录，房主编辑池房间会按原窗口长度同步平移时间窗。未配置轻云地址时点「快速匹配」只弹说明对话框，本地房间行为不变。升级已有 D1 需重新执行一次 `schema.sql` 再部署 Worker。
- **M33 完成**：跑步洞察（借鉴 GitHub 成熟开源跑步项目 RunnerUp / OpenTracks 的思路，纯本地、不上传）。记录页统计区新增「本周目标」：可选 5 / 10 / 20 / 30 / 50 km 或不设目标，本机记住 `weekly_goal_km_v1`，显示已跑 / 目标、完成百分比、进度条与「还差 X km / 已达成」，保存失败留在页面提示；新增「个人纪录」：最远距离、跑满 1 km 的最快平均配速、最快 1 公里分段（不足 1 km 或没有完整分段显示「—」不编造）。跑步详情页≥2 个有效公里分段时新增配速趋势卡：后半程更快 / 更慢 / 基本持平（前后半程相差 2% 内算持平，奇数分段中间一公里不参与比较）、前后半程均速与最快公里。不新增依赖、权限与联网。
- **M34 完成**：跑步距离目标（借鉴 RunnerUp 的目标与实时反馈思路，纯本地）。跑步页右上角可选 2 / 3 / 5 / 10 km 距离目标或不设目标，本机记住 `run_goal_km_v1`；开跑后显示「已跑 X / 目标 km」、完成百分比、进度条与「还差 X km」，有平均配速时按当前配速估算剩余时间（如「按当前配速约 12:30」），达成后显示「目标已达成」；跑步中也可修改或取消目标，保存失败弹提示不崩。不新增依赖、权限与联网。
- **M35 完成**：目标配速提示（延续 RunnerUp 的训练反馈思路，纯本地）。跑步页右上角可选 5'00" / 5'30" / 6'00" / 6'30" / 7'00" 每公里目标配速或不设，本机记住 `run_pace_goal_s_v1`；开跑后按当前平均配速提示「目标配速 5'30" · 等待配速 / 配速稳定（相差 ≤5 秒）/ 比目标快或慢 X 秒/km」，可与距离目标同时使用；跑步中可改可取消。内容区支持滚动、底部操作按钮固定，窄屏头部自适应缩放，320×568 同时显示距离目标与配速提示不溢出。不新增依赖、权限与联网。
- **M36 完成**：分段配速差反馈（RunnerUp 分段统计思路，纯本地）。跑步页每完成一公里，在最新分段提示里追加「快 X 秒 / 慢 X 秒 / 与上公里持平」；记录详情页的公里分段列表在每段配速下方显示「比上一公里快 X 秒 / 慢 X 秒 / 与上一公里持平」，首个有效分段不显示比较，时长为 0 的异常分段不参与比较。不新增依赖、权限与联网。
- **M37 完成**：快速匹配偏好记忆（只在本机）。快速匹配时选的集合点、时间窗、距离范围、配速范围与人数上限会保存到本机 `quick_match_draft_v1`，下次打开自动预填；集合点失效（如切换校区）自动回退到当前校区第一个集合点，偏好读写出错不阻塞匹配；「清除本地数据」一并清掉该偏好。不新增依赖、权限与联网。
- 设计蓝图：[docs/v1-blueprint.md](docs/v1-blueprint.md)
- 下一步：M32 自动匹配池、M33 跑步洞察、M34 跑步距离目标、M35 目标配速提示、M36 分段配速差与 M37 快速匹配偏好记忆已完成。后续可选：部署轻云 Worker 并配置 `CLOUD_ROOM_API_BASE` 后打包含云地址的 APK，做两台真机跨网络联调自动匹配池、Cloudflare 控制台再加一层 WAF 限流、两台真机验证 BLE 互通、真机核验 4 个校区的 OSM 集合点、配置 Android 签名 Secrets。

## 参考的成熟开源项目

只借鉴功能思路与交互，不复制代码（许可证与架构不同）：

- [googleforgames/open-match](https://github.com/googleforgames/open-match)：游戏匹配框架的票据、筛选条件、容量与过期思路 → 用于本项目「快速匹配」池房间与范围过滤。
- [jonasoreland/runnerup](https://github.com/jonasoreland/runnerup)：开源跑步记录 App 的配速反馈、分段统计与训练目标思路 → 用于公里分段趋势、个人纪录与本周目标。
- [OpenTracksApp/OpenTracks](https://github.com/OpenTracksApp/OpenTracks)：隐私优先的运动记录 App → 用于坚持本机记录、不收集身份、GPX 导出与清晰的统计呈现。

## 运行与构建

```bash
flutter pub get
flutter run
```

- 中文目录路径下 `flutter analyze` 可能崩溃，可用 `dart analyze` 代替。
- 默认 OSM 瓦片源为 `https://tile.openstreetmap.de/{z}/{x}/{y}.png`（官方 `tile.openstreetmap.org` 在当前网络实测超时）；要换成其它合规 OSM 瓦片源：`flutter run --dart-define=OSM_TILE_URL=https://tile.openstreetmap.org/{z}/{x}/{y}.png`。
- 远程校区数据默认从 `https://raw.githubusercontent.com/DRS6767/campus-run-match/main/assets/data/campuses.json` 拉取（GitHub raw 在部分网络不可达时自动静默回退内置数据）；要换源：`flutter run --dart-define=CAMPUS_DATA_URL=https://你的域名/campuses.json`。
- 轻云房间默认关闭（不联网）。按 [cloudflare/README.md](cloudflare/README.md) 部署 Cloudflare Worker + D1 后，用 `--dart-define=CLOUD_ROOM_API_BASE=https://你的-worker-地址` 开启跨网络房间；不传该参数就保持纯本机房间。
- 本地打 APK：`flutter build apk --release --split-per-abi`，产物在 `build/app/outputs/flutter-apk/`（按 ABI 拆分，现代手机通常装 `app-arm64-v8a-release.apk`）；要带轻云房间同样加 `--dart-define=CLOUD_ROOM_API_BASE=...`。
- 校验校区数据：`dart run tool/validate_campus_data.dart`；跑测试：`flutter test --timeout 30s`；跑 Worker 测试：`node --test cloudflare/worker.test.mjs`。

## 下载 APK（GitHub Actions）

- 触发条件：push 到 `main`、PR 到 `main`、推送 `v*` tag，或手动运行 `Android CI` workflow。
- 流程：跑 Worker 单测（`node --test cloudflare/worker.test.mjs`）→ 校验校区数据 → `flutter analyze` → `flutter test` → 构建 release APK（按 ABI 拆分）→ 上传 artifact。
- 在 Actions 运行详情页底部 **Artifacts** 下载：有签名 Secrets 时叫 `campus-run-match-release-signed`，没有时回退 debug 签名并标为 `campus-run-match-debug-signed`。也可用 `gh run download -n campus-run-match-debug-signed`。
- 签名 Secrets（Settings → Secrets and variables → Actions，四项都配齐才启用 release 签名）：
  - `ANDROID_KEYSTORE_BASE64`：keystore 文件的 Base64（macOS/Linux：`base64 -i upload-keystore.jks | tr -d '\n'`；Windows PowerShell：`[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks"))`）
  - `KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`
- 本地签名：新建 `android/key.properties`（已在 `.gitignore` 中排除，永不提交），填 `storePassword=...`、`keyPassword=...`、`keyAlias=...`、`storeFile=...`（相对 `android/app/` 的路径或绝对路径）；没有该文件时自动回退 debug 签名。

## iOS 第一版边界

- 只承诺 Android APK 能直接分发；CI 只构建 Android，不跑 iOS 构建。
- iOS 没有「一键安装」：需要 macOS + Xcode 自签；免费 Apple ID 签名 7 天过期，到期需重新签名。不承诺普通用户零门槛安装。
- iOS 对后台 BLE 广播 / 扫描限制严格：不能承诺 iOS 后台可用或常驻。当前 v1.1 已有本地房间码、局域网 UDP 广播发现、蓝牙 BLE 前台发现（均仅前台、需在房间详情页手动开启共享或附近房间页手动搜索）与轻云房间（需部署 Worker 并用 `--dart-define=CLOUD_ROOM_API_BASE=...` 开启；默认关闭）；蓝牙仅用于近场发现，不用于定位追踪，不后台扫描；跑步记录也只在前台采集，不申请后台定位权限。
- 局域网发现需要同一 Wi-Fi / 热点：iOS 已声明 `NSLocalNetworkUsageDescription`（首次使用会弹本地网络权限）；Android 使用现有 `INTERNET` 权限。校园网常开 AP 隔离、访客网络或部分公共 Wi-Fi 会拦 UDP 广播，此时发现不到属正常，可改用手机热点或直接口述房间码（本机房间码仅创建它的设备上有效；配置轻云房间后，轻云房间码可跨网络使用）。
- 扫码加入需要相机：iOS 已声明 `NSCameraUsageDescription`（仅扫码时弹权限），Android 已声明 `CAMERA` 权限（无相机设备不强制要求）。相机画面只在本地识别房间二维码，不拍照、不保存、不上传；无法打开相机时可改用「输入房间码加入」或「附近房间」。iOS 本地构建需 Xcode 自签。
- 蓝牙近场发现需要开启蓝牙并授权附近设备权限：Android 12+ 使用 `BLUETOOTH_SCAN`（声明 `neverForLocation`，不用于定位）/ `ADVERTISE` / `CONNECT`，旧版系统使用 `BLUETOOTH` / `BLUETOOTH_ADMIN`（maxSdk 30）；iOS 已声明 `NSBluetoothAlwaysUsageDescription`。仅在房间详情页前台手动开启共享或附近房间页手动搜索时运行，退出页面即停止；锁屏或切到后台时发现不到属正常。

## 项目结构

```text
lib/
├─ core/            # 设计 token、主题、公共组件、坐标工具、配置
├─ features/
│  ├─ campus/       # 校区数据（内置 + GitHub raw ETag 更新）、匹配打分、定位页、校区主页与地图
│  ├─ home/         # 底部三 tab（约跑 / 记录 / 设置）
│  ├─ location/     # geolocator 封装（单次定位 + 前台定位流）
│  ├─ room/         # 房间：6 位房间码、创建 / 输入码 / 编辑 / 详情 / 24h 过期 / 集合点到场确认 / 局域网 UDP 与蓝牙 BLE 前台发现 / 二维码、扫码、PNG 分享 / 轻云房间（Workers + D1 客户端与本地缓存）
│  ├─ run/          # 跑步记录：前台轨迹、暂停继续、本机 JSON、列表、统计汇总、配速工具、详情与 GPX 导出
│  └─ settings/     # 校区切换 / 重置、清除本地数据、关于
assets/data/campuses.json
cloudflare/         # 轻云房间后端：Cloudflare Workers + D1（worker.mjs / schema.sql / wrangler.toml / README / worker.test.mjs）
tool/validate_campus_data.dart
test/
docs/v1-blueprint.md
.github/workflows/android.yml
```

## 文档

- [docs/v1-blueprint.md](docs/v1-blueprint.md) — 需求复述与风险、v1 范围、技术对比、架构与数据 schema、关键流程、任务拆分、UI token、依赖与 CI、下一步

## 数据与版权

- 地图底图：© OpenStreetMap contributors（ODbL）；校区与集合点均为 OSM 待核验示例数据（`status=pending`），可提 PR 核验修正（改完跑 `dart run tool/validate_campus_data.dart`）。
- 跑步记录仅保存在本机 `<app documents>/runs/<id>.json`，不联网、不上传；导出 GPX 时写到 `<app documents>/exports/run_<id>.gpx`，是否分享由你在系统分享面板决定。
- 到场确认仅本机记录（`SharedPreferences` `room_arrival_v1_<code>`），点按时才请求单次定位，需在集合点 150 米内；不上传、不同步给其他成员，退出房间或「清除本地数据」即删除。
- 本机房间保存在本机 `SharedPreferences`（`rooms_v1`）与匿名设备 ID（`device_id_v1`），不联网、不上传；快速匹配偏好（`quick_match_draft_v1`）只存在本机用于预填，不上传；「退出房间」或「清除本地数据」即删除。配置 `CLOUD_ROOM_API_BASE` 后启用的轻云房间：创建 / 编辑 / 查房 / 房主退出会通过 HTTPS 访问你部署的 Cloudflare Worker + D1；请求只含房间公开字段（校区、集合点、出发时间、距离、配速、人数、备注），编辑仅由房主用本机保存的令牌发起，不延长有效期、不换房间码；不传设备 ID、账号或定位，服务端只额外保存房主令牌的 SHA-256 哈希与 24 小时过期时间，不保存位置或身份信息；Worker 内置匿名限流只在 D1 `rate_limits` 表暂存「动作 + 时间窗 + IP」的 SHA-256 哈希计数（不落原始 IP，窗口结束自动清理）；房主令牌与本机云房间副本仅存本机 `cloud_rooms_v1`，加入别人的轻云房间不落盘；房主退出会删除云端房间，「清除本地数据」清掉本机缓存与令牌，云端房间最迟 24 小时自动清理。国内访问 Cloudflare 可能较慢，失败会提示重试且不影响本地房间。局域网共享需手动开启，仅在房间详情页前台用 UDP 广播收发房间信息；蓝牙近场共享同样只在房间详情页前台手动开启，广播只暴露自定义 Service UUID，房间信息放在只读 GATT 特征里由附近同校区设备读取（不包含设备 ID、不上传互联网），退出页面即停止。房间二维码同样只包含房间信息（不含设备 ID）；「扫码加入」仅本地识别二维码，照片 / 相机画面不保存、不上传。分享二维码图片时，PNG 写到本机 `<app documents>/exports/room_<code>.png`，是否发送由你在系统分享面板决定，不上传服务器。
- 校区数据默认用安装包内置的 `assets/data/campuses.json`；启动时后台 GET 公开的 GitHub raw JSON（只带 User-Agent / `If-None-Match`，不带设备或用户信息），成功后缓存到本机 SharedPreferences（`campus_data_body_v1` / `campus_data_etag_v1`）；失败静默回退本地数据。设置页「校区数据」可查看当前版本并手动检查。
- 项目许可证：待定（尚未选择，暂未添加 LICENSE 文件）