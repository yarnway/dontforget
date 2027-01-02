# DontForget v1.8.43 · Android / Windows / Linux / iOS

本版本围绕 RSI（持续自迭代优化）思路，从性能热路径、交互易用性与核心架构解耦三个维度同步推进：彻底消除完整备份导出时的多重全库 JSON 编解码与主线程卡顿，减少用药计划录入时的逐字落盘开销，为每日服药记录新增一键跨日步进与回今日体验，并将三大超过千行的核心模块进一步拆解清晰。

## 主要改进

- **AI 计划识别精度优化（`LlmTaskParser`）**
  - 优化 `LlmTaskParser.isPlanningPrompt()` 意图边界，对「提醒我下载／打印／发送／查看已有学习计划表」等针对既有计划文档的普通单条提醒保持走常规快捷捕获路径，同时完整保留真正要求制定、生成或多时段排期的学习计划拆解路由。

- **完整备份导出性能与内存热路径优化（`StreamingBackupService`、`streaming_backup_codec.dart`）**
  - 重构 `StreamingBackupService.redactedSnapshot()` 为局部浅拷贝加仅对 `Settings` 脱敏，彻底消除全库 `reminders`／`media_records` 的冗余 `jsonDecode(jsonEncode(...))` 深拷贝开销；
  - 将 `DFBK2` 备份清单组装优化为单遍快照序列化，并在记录总数达到 `>= 128` 时自动通过后台 `Isolate.run` 执行快照编码，避免大库导出阻塞界面渲染；`DFBK2` 二进制格式与校验语义保持 100% 字节级兼容。

- **用药计划编辑防抖落盘与每日服药记录一键跨日步进（`MedicationPlanPanel`、`medication_plan_sections.dart`）**
  - 将用药计划表单中的文本输入草稿持久化切换为 `WorkspaceDrafts.putDebounced` 合并写入，并在面板关闭时即时 `flushPending()` 保障零丢字，大幅减少连续键入时的 SQLite 同步落盘次数；
  - 每日服药记录栏新增「前一天」「后一天」一键步进按钮与非今日态「回到今天」快捷入口，无需反复打开日历弹窗即可核对昨日／今日／明日服药记录；中／英／日三语对齐并适配 `375×667 @ 2.0x` 大字号无障碍界面。

- **三大千行核心模块架构解耦**
  - 从 1,149 行 [streaming_backup_service.dart](../lib/services/streaming_backup_service.dart) 拆离底层二进制帧编解码与 `AES-256-GCM` 常驻隔离区模块 [streaming_backup_codec.dart](../lib/services/streaming_backup_codec.dart)（主文件缩减 372 行至 777 行）；
  - 从 1,220 行 [medication_plan_panel.dart](../lib/ui/widgets/medication_plan_panel.dart) 拆离表单区块、预览区与每日服药卡片 [medication_plan_sections.dart](../lib/ui/widgets/medication_plan_sections.dart)（主文件缩减 361 行至 859 行）；
  - 从 1,218 行 [home_screen.dart](../lib/ui/screens/home_screen.dart) 拆离顶栏、提醒横幅与工具切换壳层 [home_screen_chrome.dart](../lib/ui/screens/home_screen_chrome.dart)（主文件缩减 457 行至 761 行）。全程保持 SQLite `schema 17`、`DELETE` 回滚日志、`pubspec.lock` 及 DPAPI／Keystore／`DFBK2` 格式不变。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级，并持续剥离非移动端冗余资产。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
