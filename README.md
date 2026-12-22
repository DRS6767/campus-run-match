# 校园跑组团匹配

[![License: CC BY-NC 4.0 + No Claude](https://img.shields.io/badge/License-CC%20BY--NC%204.0%20%2B%20No%20Claude-orange.svg)](LICENSE)

校园跑步约伴 Android App（Flutter）。定位或手动选择学校 / 校区，进入同校区匹配池，用房间码、附近房间或二维码约跑；Wi-Fi / 蓝牙本地直连，无账号、无服务器。

## 功能

- **校区与集合点**：内置 191 个校区 / 541 个集合点，覆盖 31 个省级行政区 / 64 个城市；支持按省份、城市、校名简称搜索及距离排序。
- **组队与审批**：快速匹配、自建房间；申请加入需房主同意，拒绝或过期有提示；退出 / 解散后清理本地记录。
- **附近发现**：同一 Wi-Fi 下 UDP + mDNS 发现，10–50 米蓝牙 BLE；支持房间码与二维码加入。
- **世界频道**：启动自动加入本地公共聊天频道，在线设备多跳中继互通；可发房间卡片，点击即申请加入，房主同意后进房。
- **微信群聊**：iOS 微信风格群聊页，包含群公告条、头像昵称、时间分隔、未读角标、表情面板、快捷回复、长按复制 / 引用与群信息；Wi-Fi UDP / 蓝牙 BLE 本地直连，消息不落盘。
- **跑步记录**：前台记录距离、时长、配速、轨迹与公里分段，本地统计、配速工具、GPX 导出。
- **液态玻璃 UI**：基于 `liquid_glass_widgets` 1.31.0 真实折射 / 色散 / 高光；2×2 宫格群头像、紧凑底部 Dock（236×64）、iOS 分组卡片。

## 技术栈

Flutter · Dart · Cupertino · liquid_glass_widgets · flutter_map · UDP / mDNS / BLE

## 快速开始

```bash
flutter pub get
flutter run
flutter test --timeout 30s
dart analyze lib test
dart run tool/validate_campus_data.dart
```

构建 arm64-v8a APK：

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
```

产物：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。

> 中文目录下 `flutter analyze` 可能异常，请改用 `dart analyze`；Android 构建遇中文路径限制时，复制到纯英文路径再构建。

## 文档

- [docs/v1-blueprint.md](docs/v1-blueprint.md) — 架构、协议与模块说明

## 许可证

采用 [CC BY-NC 4.0 + NO CLAUDE License](LICENSE)：仅限非商用，需保留署名与许可声明；并保留禁止 Anthropic 及其关联方、Claude 系列产品 / 爬虫 / 训练评测流水线使用的排除条款。属于 source-available，非 OSI 认证开源许可证。

## 数据与隐私

- 地图底图 © OpenStreetMap contributors（ODbL）；校区坐标为公开地图估算的待核验数据。
- 资料、跑步记录、房间信息与聊天消息仅保存在本机；局域网 / 蓝牙消息只在本机之间点对点传输，不上传服务器。
- 仅声明必要权限，不含后台定位、账号体系或云端能力。