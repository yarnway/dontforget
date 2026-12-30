# DontForget v1.8.37 · Android / Windows / Linux / iOS

本版本聚焦架构层模块化重构、运行时内存与热路径性能优化，以及全链路存储空间与安装包体积深度瘦身，在严格保持 SQLite `schema 17`、`DELETE` 回滚日志与既有备份／凭据格式完全兼容的前提下进一步降低长期运行的磁盘与内存开销。

## 主要改进

- **架构层解耦与模块化重构**
  - **数据存储层职责拆分**：将 `DatabaseHelper` 拆分为核心访问与生命周期（`database_helper.dart` / `database_access.dart`）、表结构与 v4–v17 迁移校验（`database_schema.dart`）及存储诊断／紧缩／内存回收／镜像备份（`database_storage_maintenance.dart`），单文件体积缩减 ~39%，模块边界清晰可独立演进。
  - **工作区视图层解耦**：从 `TaskWorkspaceOverview` 拆出独立无状态组件 `TaskWorkspaceEmptyState`、`TodayProgressStrip`（`task_workspace_empty_state.dart`）以及批量顺延筛选与弹窗模块 `WorkspaceBulkPostpone`（`task_workspace_bulk_postpone.dart`），消除视图状态与空态／顺延交互耦合。
  - **存储维护协调层（`StorageMaintenanceCoordinator`）**：将启动期临时文件清理、自动数据库碎片回收、图片缓存配额管理与空闲内存收缩统一收口到独立协调服务，彻底解耦应用根组件 `MyApp`。

- **性能与空闲内存优化**
  - **闲置／托盘态与内存压力自动收缩**：在应用切入后台、隐藏至桌面托盘或收到系统 `didHaveMemoryPressure` 信号时自动清理闲置解码图像缓存，并通过会话级 `PRAGMA shrink_memory` 立即归还 SQLite 内存页缓存（不触碰磁盘文件，带防抖冷却），显著降低长驻桌面托盘与移动后台内存占用；启动期设置合理图片缓存上限（80 张 / 36 MiB）。
  - **模型热路径零冗余解码与镜像写入去重**：`Reminder.copyWith()` 在 `subTasks` 未变更时自动沿用已解析的 `_subTasksView` 缓存，消除置顶／顺延／改名时的重复 JSON 解码；关闭阶段若本会话已完成同写入序列镜像备份则跳过重复落盘，减少退出等待与 SSD 写入磨损。

- **存储空间与安装包体积优化**
  - **自动回收 SQLite 碎片与过期轮转日志**：启动后台维护自动在可回收页 >= 128 KiB 时执行安全 `VACUUM` 紧缩（严守 `schema 17` 与 `DELETE` 模式且绝不生成额外统计表）；`StorageHygieneService` 新增清理超过 14 天的轮转崩溃日志 `error_log.txt.prev`（完整保留活跃 `error_log.txt`）及过期的分享／导出临时目录。
  - **Android 安装包彻底剥离非移动端冗余资源**：在 `android/app/build.gradle.kts` 增加 `copyFlutterAssets` 后处理钩子，于打包前真正剔除 Windows 专用托盘图标 `app_icon.ico`（~22.5 KiB）与 Web 专用 `packages/record_web`，消除 Gradle 资产合并阶段残留。

- **可靠性修复**
  - **单条逾期事项顺延事务级一键撤销**：随本版一并纳入逾期独立日期顺延的事务级撤销凭据修复，确保顺延后点「撤销」可精准恢复原逾期提醒时间、来源与循环锚点，同时在后续并发编辑、二次顺延或数据库代际切换时自动失效旧凭据。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
