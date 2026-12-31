# DontForget v1.8.38 · Android / Windows / Linux / iOS

本版本继续推进核心服务与状态管理层的架构模块化拆分，同时引入大库后台 Isolate 镜像序列化、通知窗口签名去重缓存、跨临时根目录全覆盖存储清理与单条删除后自动 SQLite 碎片紧缩，在严格维持 SQLite `schema 17`、`DELETE` 回滚日志与全端备份／凭据兼容的前提下进一步提升响应流畅度并降低长期磁盘占用。

## 主要改进

- **架构层核心服务与状态管理模块化**
  - **通知引擎职责三分**：将 1,412 行的 `NotificationService` 拆分为核心生命周期／日志／并发控制（`notification_service.dart`，主文件缩减 ~760 行）、投递范围／专注静音／多语注册策略（`notification_policy.dart`）及窗口对账／原生调度／桌面弹窗投递（`notification_delivery.dart`），消除单文件高耦合。
  - **提醒状态层领域切片**：从 `RemindersNotifier`（`providers.dart`）抽离智能捕获提炼与艾宾浩斯词汇复习打分模块（`reminders_capture_and_review.dart`）以及回收／删除／批量清理模块（`reminders_deletion.dart`），主文件缩减 ~480 行，各领域职责边界清晰。

- **运行时性能与响应流畅度优化**
  - **大库镜像快照后台 Isolate 序列化**：`DatabaseHelper._backupDatabase()` 在记录总数达到 64 条及以上时自动通过 `Isolate.run` 在后台线程完成 `ha_snapshot.json` 编码，避免大工作区备份与退出落盘阻塞主界面渲染帧率。
  - **通知原生窗口单遍签名缓存**：`NotificationService._reconcileNativeWindow()` 在单次对账周期内缓存每条任务的 `_nativeSignature`，消除重复 `jsonEncode` 序列化并跳过空窗口冗余列表拷贝。
  - **模型单时钟位掩码计算**：`Reminder` 新增 `bitmaskAt(DateTime now)` 与可注入时钟的 `isStagnant({now})`，单次位掩码计算仅采样一次时钟，减少热路径重复系统调用。

- **存储空间占用与磁盘卫生深度收口**
  - **跨临时根目录全链路泄漏封堵**：`StorageHygieneService` 新增清理过期的备份预检目录（`dontforget-backup-inspection-*`，单份最高可达 32 MiB）、日历／模板导出临时目录（`dontforget-calendar-export-*`、`dontforget-template-export-*`）以及异常中断遗留的通知原子临时文件（`notification-epoch/journal.json.<uuid>.tmp`）；`StorageMaintenanceCoordinator` 启动维护同步扫描去重后的 `Directory.systemTemp`，补齐移动端与 macOS 双临时目录差异。
  - **删除重型事项后即时回收 SQLite 空闲页**：对于 `4 MiB` 及以下的常规数据库，单条删除或批量清理后若可回收空闲页达到 `64 KiB` 以上，自动执行尽力而为的安全 `VACUUM` 紧缩（大于 `4 MiB` 的大型库保留空闲页复用于后续写入并在启动维护或手动整理时回收，避免阻塞前台交互；全程严守 `schema 17` 与 `DELETE` 模式）。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级，并持续剥离非移动端冗余资产。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
