# 校园跑组团匹配

> 校园跑步约伴 App（Flutter，Android）· 纯本地局域网 + 蓝牙直连 · 无账号、无服务器

定位或手动选择学校 / 校区，进入该校匹配池，用房间码、附近房间一键加入或扫码找到跑友，一起完成校园跑。

## 核心功能

- **校区与地图**：内置广州大学城及周边 16 个校区 / 42 个校园跑集合点（待核验，可手动选校）；定位成功按范围推荐校区，定位失败也能手动选择。
- **本机资料**：首次启动设置用户名（必填），可选填所属大学、学院、专业、班级、昵称、QQ、微信；整体 / 逐项控制是否展示，资料只存在本机，仅在申请加入时把授权展示的字段直接发给房主。
- **组队**：支持「快速匹配」与「我要当房主」；申请加入后进入待审批，房主查看申请人资料并同意 / 拒绝，拒绝或过期有提示；房主可随时修改房间备注。
- **附近发现**：同一 Wi-Fi 下同时使用 UDP 广播与 mDNS/DNS-SD 发现，附近 10–50 米支持蓝牙 BLE；扫码二维码可直接带局域网地址申请加入，搜不到时可改用房间码 / 二维码 / 手机热点。
- **房间聊天室**：房主与已加入成员通过同一 Wi-Fi（局域网 UDP）或蓝牙 BLE 直接聊天，不经过服务器；支持分片重组、去重、心跳续期、离线 / 截断提示，消息仅在当前会话内保留。
- **跑步记录**：前台记录距离、时长、配速、轨迹、公里分段，本机统计、配速工具、GPX 导出。
- **液态玻璃 UI**：接入同架构 Flutter 开源底包 `liquid_glass_widgets`（MIT，1.31.0），由真实着色器完成折射 / 色散 / 菲涅尔高光；AppBar、弹层、对话框、浮动面板与卡片均运行在其 `GlassScaffold` / `GlassModalSheet` / `GlassDialog` / `GlassContainer` 组件上。底部 Dock 为自研紧凑悬浮玻璃坞 `AppGlassDock`（3 格 236×64、居中、底部留 8，比例参考「耄耋阅读」），页面底色为同款纯净分组灰 `#F2F2F7` / `#000000`。

## 当前状态

- 最新版本：**M60（arm64-v8a）**，纯本地离线可用，不含任何云端 / 服务器依赖。退出房间 / 解散匹配池后会同时删除本机房间、已加入与待审批记录，不再残留在匹配池或房间列表里。首页 / 房间详情 / 附近房间 / 跑步页 / 记录 / 设置均采用「耄耋阅读」同款大标题 + 分组玻璃卡片 + 28pt 图标底列表行，底部 Dock 为 3 格 236×64 紧凑悬浮玻璃坞；校区选择与搜索、加入房间码、房间二维码、关于页采用同款分组玻璃卡片，创建房间 / 快速匹配 / 配速工具 / 首次启动资料设置统一为系统设置式分组表单卡片，退出 / 删除等破坏性操作为 danger 红色语义并带 mediumImpact 触感，Dock 与主按钮带 iOS 层级触感反馈；已访问 Tab 缓存 widget 实例，跑步页每秒计时只重建数字/目标/地图小块。
- 仅提供 **arm64-v8a APK**；可在 GitHub Actions 的 `Android CI` 运行记录底部 **Artifacts** 下载 `campus-run-match-debug-signed`（未配置签名 Secrets 时为 debug 签名）。

## 快速开始

```bash
flutter pub get
flutter run
flutter test --timeout 30s
dart analyze lib test
```

构建 arm64-v8a APK：

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
```

产物位于 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。

> 说明：中文目录下 `flutter analyze` 可能异常，可用 `dart analyze`；Android 构建若遇中文路径限制，请复制到纯英文路径构建。

## 文档

- [docs/v1-blueprint.md](docs/v1-blueprint.md) — 详细设计与实现说明

## 数据与隐私

- 地图底图 © OpenStreetMap contributors（ODbL）；校区坐标为公开地图估算的待核验数据。
- 资料、跑步记录、房间信息与聊天消息仅保存在本机；局域网 / 蓝牙消息只在本机之间点对点传输，不上传服务器。
- 仅声明必要权限，不新增后台定位、账号或云端能力。
