# v1 设计蓝图 · 校园跑组团匹配

> 状态：M107（2026-12-22）· Android arm64-v8a · 纯本地直连，无账号、无服务器

定位：校园跑步约伴 App。定位或手动选择「学校 + 校区」，进入同校区匹配池，通过世界频道 / 房间码 / 附近房间 / 二维码约跑，并用本地群聊沟通。

## 1. 核心流程

1. **选择校区**：定位给出附近校区候选，用户确认或手动选择；本地记住选择。校区最小单位为「学校 + 校区」。
2. **进入匹配池**：校区主页展示当前校区活跃房间与匹配池。
3. **组队**：快速匹配或自建房间（集合点、出发时间、人数上限、可选距离 / 配速 / 备注）。
4. **加入审批**：附近 / 扫码申请加入后进入待审批，房主查看授权资料并同意 / 拒绝；拒绝或过期会提示申请人。
5. **附近发现**：同一 Wi-Fi 使用 UDP 广播 + mDNS/DNS-SD；10–50 米使用蓝牙 BLE；支持房间码与二维码兜底。
6. **世界频道**：启动即接入本地公共频道（UDP 45455），在线设备互发聊天、自动转发最多 3 跳；可发布房间卡片，点击卡片走申请审批，房主同意后加入。退出房间同步清理频道成员与本地记录。
7. **房间群聊**：房主与已加入成员通过 Wi-Fi UDP 或 BLE 直接群聊，消息仅在当前会话保留。
8. **跑步记录**：前台记录距离、时长、配速、轨迹、公里分段，本地统计与 GPX 导出。

## 2. 模块结构

| 目录 | 职责 |
|------|------|
| `lib/features/campus` | 校区数据、搜索索引、定位与校区主页 |
| `lib/features/room` | 房间模型、本地存储、审批、附近发现、群聊、二维码 |
| `lib/features/run` | 跑步追踪、记录列表 / 详情、配速工具、GPX 导出 |
| `lib/features/profile` | 本机资料与字段展示控制 |
| `lib/features/settings` | 校区切换、清除本地数据、关于 |
| `lib/features/home` | 根壳与底部 Dock 导航 |
| `lib/core/theme` | 颜色 / 字号 / 间距令牌（`AppColors`、`AppText`） |
| `lib/core/widgets` | 液态玻璃表面、对话框、列表与按钮 |

## 3. 本地直连协议

- **房间广播 / 加入**：`lan_room_protocol.dart` 定义房间快照、加入申请、审批与心跳；局域网走 UDP，蓝牙走 BLE 特征读写。
- **聊天分片**：
  - `room_chat.dart`：`ChatFrame` / `ChatPacket` / `ChatReassembler` 按消息 id 分片重组，256 条去重窗口。
  - 局域网：单条最多 600 字 / 1800 字节，单帧上限 900 字节。
  - 蓝牙：单条最多 20 字 / 60 字节，单帧上限 180 字节，超长截断并提示。
  - 成员侧经房主转发；消息仅通过 `RoomChatChannel` 当前会话保留，不落盘、不上传。
- **世界频道协议**：`world_channel.dart` / `world_channel_service.dart`：presence、chat、room、join / joinAck / leave 控制包，单包 ≤ 1400 字节；20 分钟历史与 9 秒在线 TTL、最多 3 跳中继、新节点历史同步；成员需续期，房主审批通过后才写入加入记录。
- **群聊界面**：`RoomChatPage` + `RoomChatController`：微信风格气泡与 2×2 宫格群头像、群公告条、时间分隔、未读角标、表情 / 快捷动作面板、长按复制 / 引用、群信息弹层与成员进出系统提示；房间详情页通过聊天卡片进入。导航栏、提示条、消息区（`messagesRevision`）、输入区（`connectionRevision`）、表情 / 动作面板、未读浮标与提示各自局部刷新，整页不触发 `setState` 全量重建；房间详情页聊天入口卡片把玻璃背景与群头像设为静态子树，新消息只刷新文字行。

## 4. 数据与存储

- **校区数据**：`assets/data/campuses.json`，校验脚本 `tool/validate_campus_data.dart`；支持远程刷新且版本只升不降（旧版本响应不覆盖本机新数据）。
- **本机数据**：SharedPreferences / 应用文档目录保存资料、校区选择、房间、跑步记录与到场记录。
- **敏感边界**：位置只用于本地校区推荐与到场确认；资料仅在申请加入时发送授权展示的字段。

## 5. UI 规范

- iOS 风格 + 真实液态玻璃：`liquid_glass_widgets` 1.31.0 驱动 AppBar、弹层、对话框、卡片。
- 颜色与间距统一取 `AppColors` / `AppSpacing` / `AppText` 四档字号。
- 底部 Dock 为自研紧凑玻璃坞 `AppGlassDock`（3 格 236×64，底部留 8）。
- 群聊使用独立聊天色板（`AppColors.chat*`）：页面 `#EDEDED`、自己绿色气泡、对方白色气泡、微信绿发送按钮；支持浅色 / 深色。
- 退出 / 删除等破坏性操作使用 danger 红并带 mediumImpact 触感反馈。

## 6. 测试与构建

```bash
dart analyze lib test
dart run tool/validate_campus_data.dart
flutter test --timeout 30s
flutter build apk --release --split-per-abi --target-platform android-arm64
```

- CI：`Android CI` 运行数据校验、静态分析与测试，并上传 debug 签名 APK 工件。
- 发布：仅提供 arm64-v8a APK。

## 7. 边界与不做

不做账号体系、好友 / 排行榜 / 积分、支付、云端房间或跨网络匹配；不做官方服务器或校园跑官方接口，不提供成绩上传、虚拟定位、轨迹伪造、步频模拟、代登录、多开或防检测；不使用商业地图 SDK；不强制收集学号、真实姓名、手机号。