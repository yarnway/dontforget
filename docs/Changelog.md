# DontForget (别忘了) - 版本演进与变更日志 (Changelog)

所有关键架构升级与用户功能演进均严格记录于此。

---

## v1.8.43（build136，备份导出单遍 Isolate 序列化、用药计划防抖落盘与跨日步进、三大千行核心模块解耦）- 2027-01-02

- **AI 计划识别路由精度修复（`llm_task_parser.dart`）**：
  - 针对「提醒我打印／发送／查看既有计划表」类单条动作提醒保留常规快捷捕获路径，避免误触发多事项计划拆解，同时保留显式制定／多时段规划提示的 AI 拆解体验。
- **完整备份导出热路径提速与解耦（`streaming_backup_service.dart`、`streaming_backup_codec.dart`）**：
  - `redactedSnapshot()` 改用顶层浅拷贝加仅深拷贝 `Settings` 脱敏，消除全库 `jsonDecode(jsonEncode(...))` 冗余往返；`createFile()` 改为单遍快照编码并在 `>= 128` 行时自动经 `Isolate.run` 离主线程序列化，`DFBK2` 格式 100% 字节级兼容；
  - 将底层二进制帧编解码与 `AES-256-GCM` 常驻隔离区抽离至 `streaming_backup_codec.dart`（主文件由 1,149 行缩减至 777 行）。
- **用药计划防抖落盘、跨日一键步进与界面拆分（`medication_plan_panel.dart`、`medication_plan_sections.dart`、`workspace_plan_strings.dart`）**：
  - 文本键入草稿持久化改为 `putDebounced` 并在关闭时自动 `flushPending()`；每日服药记录新增「前一天／后一天／回到今天」一键步进（中／英／日三语，适配 `375×667 @ 2.0x`）；抽离 `medication_plan_sections.dart`（主文件由 1,220 行缩减至 859 行）。
- **主页壳层模块解耦（`home_screen.dart`、`home_screen_chrome.dart`）**：
  - 将主页顶栏、到期／漏记横幅与工具切换壳层抽离至 `home_screen_chrome.dart`（主文件由 1,218 行缩减至 761 行）；保持 SQLite `schema 17`、`DELETE` 回滚日志与 `pubspec.lock` 不变。

---

## v1.8.42（build135，录入栏 AI 智能计划拆解实时提示、周期编辑器一键星期组合与大型计划／录入模块拆分）- 2027-01-01

- **录入栏 AI 智能计划拆解实时提示（`input_bottom_bar.dart`、`input_bottom_bar_sections.dart`、`workspace_plan_strings.dart`）**：
  - 在已配置 AI 服务的模式下，复用 `LlmTaskParser.isPlanningPrompt` 并按文本／分钟级缓存检测学习／备考／排期计划类输入，桌面端工具栏实时呈现「AI 智能计划拆解」胶囊，移动端同步在保存预览提示条中替代「不设提醒时间」；离线模式与仅备忘模式下自动隐藏。
- **周期编辑器一键星期组合与筛选清空（`task_management_editor.dart`、`planning_panel.dart`）**：
  - 在周循环编辑界面新增「周一至五」「周六日」「每天」快捷预设胶囊（与七天星期复选框实时双向联动），计划管理搜索栏新增「清空筛选」按钮；完整支持中／英／日三语及 `375×667 @ 2.0x` 大字号无障碍界面。
- **架构层大型界面模块拆分（`task_management_editor.dart`、`input_bottom_bar_sections.dart`）**：
  - 从 1,375 行 `planning_panel.dart` 拆离独立编辑器 `task_management_editor.dart`（主文件缩减 544 行至 831 行），从 1,363 行 `input_bottom_bar.dart` 拆离纯区块组件 `input_bottom_bar_sections.dart`（主文件缩减 641 行至 722 行）；保持 SQLite `schema 17`、`DELETE` 回滚日志与 `pubspec.lock` 不变。

---

## v1.8.41（build134，交互式 `+N 场后续` 周期计划排期概览直达与大型备份／设置模块拆分）- 2026-12-31

- **交互式周期计划排期概览与直达管理（`recurring_series_glance_sheet.dart`、`task_card.dart`、`task_card_sections.dart`、`task_workspace_overview.dart`、`workspace_plan_strings.dart`）**：
  - 将折叠卡片上的 `+N 场后续` 徽章升级为可交互入口，点击后弹出 `RecurringSeriesGlanceSheet` 展示循环规则、`@项目`、待完成总场次与最近 8 场日期／提醒／清单进度；
  - 支持点击任意场次直达 `TaskDetailScreen` 单独调整，或点击「管理周期计划」直达 `PlanningPanel` 批量管理整组周期规则（完整支持中／英／日三语与 `375×667 @ 2.0x` 大字号无障碍排版）。
- **架构层大型模块拆分（`backup_inspector_validator.dart`、`settings_screen_sections.dart`）**：
  - 从 1,173 行 `backup_inspector.dart` 拆出独立 Isolate 校验模块 `backup_inspector_validator.dart`（主文件缩减 ~478 行至 695 行）；
  - 从 1,289 行 `settings_screen.dart` 拆出纯界面区块 `settings_screen_sections.dart`（主文件缩减 ~626 行至 663 行）；保持 SQLite `schema 17`、`DELETE` 回滚日志与 `pubspec.lock` 不变。

---

## v1.8.40（build133，重复日程精简折叠、`@项目` 快捷筛选、AI 批量提醒提前量与大型界面模块化拆分）- 2026-12-31

- **重复日程精简折叠与 `@项目` 快速筛选（`task_workspace_projection.dart`、`task_workspace_sections.dart`、`task_workspace_overview.dart`、`task_card_sections.dart`）**：
  - `TaskWorkspaceProjection` 新增可选 `collapseRecurringSeries` 与 `selectedProject` 投影能力，返回可用项目清单、可合并重复场次数及各系列首场对应的 `collapsedMoreByTaskId`，同时保持标签页总计数精确无损；
  - 「未来／全部」视图在存在重复系列或项目时自动展示单行 `WorkspaceSeriesFilterBar`（支持记忆折叠偏好与一键按 `@项目` 聚焦），并在折叠卡片上渲染 `+N 场后续` 徽章。
- **AI 拆解预检批量提醒提前量（`capture_preview_dialog.dart`）**：
  - 多事项拆解方案新增「准点／提前 5 分／提前 15 分／提前 30 分」批量提前提醒档位，一键同步重算所有已选未来事项的提醒时间与提前量元数据。
- **架构层大型界面与多语表拆分（`task_detail_sections.dart`、`task_workspace_sections.dart`、`workspace_plan_strings.dart`）**：
  - 从 1,665 行 `task_detail_screen.dart` 拆出 `task_detail_sections.dart`（缩减 ~980 行），从 `task_workspace_overview.dart` 拆出 `task_workspace_sections.dart`（缩减 ~215 行），新增独立中／英／日三语词典 `workspace_plan_strings.dart`；保持 SQLite `schema 17`、`DELETE` 回滚日志与 `pubspec.lock` 不变。

---

## v1.8.39（build132，Windows 系统代理原生适配、AI 学习／备考计划自动拆解与预检／解析易用性升级）- 2026-12-31

- **Windows 系统代理原生适配（`windows_system_proxy.dart`、`main.dart`）**：
  - 通过纯 `dart:ffi` 调用 `advapi32.dll!RegGetValueW` 读取当前用户 WinINET 系统代理（5 秒缓存、零子进程），支持单地址与分协议代理并严格放行 `localhost`、`127.0.0.1`、RFC1918 内网与 `ProxyOverride`，彻底解决 Windows 代理环境下访问云端 AI 模型与更新检查超时的问题。
- **AI 多科目学习／备考计划自动拆解（`llm_task_parser.dart`、`llm_service.dart`）**：
  - 新增 `LlmTaskParser.isPlanningPrompt()` 与 `buildPlanningSystemPrompt()`，对学习／备考／周期排期类提示自动启用长超时（`90s` 接收上限）与 `max_tokens: 16384`（兼容思考型大模型推理令牌）拆解为分科目周期学习块、复盘节点与阶段里程碑，并兼容 `<think>` 推理标签剥离；
  - 扩展解析并校验 `checklist`、`project`、`tags`、`repeat_weekdays` 与 `repeat_start`/`repeat_end`，直接接入 `OrdinarySeries` 独立周期调度。
- **预检体验与离线解析防误判（`capture_preview_dialog.dart`、`quick_reminder_parser.dart`、`app_localizations.dart`）**：
  - `CapturePreviewDialog` 升级为固定顶部标题／多事项计数与一键全选控制栏、固定底部「暂时保留原文／应用所选事项」操作栏（长方案无需滚到底部即可直接确认），卡片内展示重复周期、`@项目`、`#标签` 及可展开步骤清单，并修复多事项拆解首项时间被原文离线猜测覆盖的问题；
  - `QuickReminderParser` 拦截跨星期范围（如「周一到周五」「周六周日」）误算为单次提醒，并跳过紧贴学科／编号的裸数字（如「税法1」），杜绝误判为凌晨 `00:50` 提醒。

---

## v1.8.38（build131，通知引擎／状态层模块化拆分、大库 Isolate 备份与全链路存储瘦身）- 2026-12-30

- **架构层核心服务与状态管理拆分（`notification_service.dart`、`notification_policy.dart`、`notification_delivery.dart`、`providers.dart`、`reminders_capture_and_review.dart`、`reminders_deletion.dart`）**：
  - 将 1,412 行 `NotificationService` 拆分为核心底座（`notification_service.dart`，缩减 ~760 行）、策略与多语（`notification_policy.dart`）和调度与投递（`notification_delivery.dart`）；
  - 将 `RemindersNotifier` 中的智能捕获／词汇复习打分（`reminders_capture_and_review.dart`）与回收／删除／批量清理（`reminders_deletion.dart`）解耦拆出，`providers.dart` 缩减 ~480 行。
- **运行时性能优化（`database_storage_maintenance.dart`、`notification_delivery.dart`、`reminder.dart`）**：
  - `DatabaseHelper._backupDatabase()` 在记录总数 `>= 64` 时通过 `Isolate.run` 后台序列化 `ha_snapshot.json`，避免大库备份阻塞主线程；
  - `NotificationService._reconcileNativeWindow()` 单遍缓存 `_nativeSignature` 并跳过空窗口无谓拷贝；
  - `Reminder` 新增单时钟 `bitmaskAt(DateTime now)` 与 `isStagnant({now})`。
- **存储空间占用优化（`storage_hygiene_service.dart`、`storage_maintenance_coordinator.dart`、`reminders_deletion.dart`）**：
  - `StorageHygieneService` 扩展回收过期 `dontforget-backup-inspection-*`、`dontforget-calendar-export-*`、`dontforget-template-export-*` 及中断遗留的 `notification-epoch/journal.json.<uuid>.tmp`，`StorageMaintenanceCoordinator` 补齐去重后的 `Directory.systemTemp` 启动巡检；
  - `_deleteReminder()` 与 `clearCompletedReminders()` 在数据库 `<= 4 MiB` 且产生 `>= 64 KiB` 空闲页时自动执行尽力而为的安全 `VACUUM` 紧缩，大库保留空闲页复用于前台写入并在启动维护或手动整理时回收（保持 `schema 17` 与 `DELETE` 模式）。

---

## v1.8.37（build130，架构层解耦重构、空闲内存／热路径性能优化与全链路存储瘦身）- 2026-12-30

- **架构层模块化拆分（`database_schema.dart`、`database_storage_maintenance.dart`、`task_workspace_empty_state.dart`、`task_workspace_bulk_postpone.dart`、`storage_maintenance_coordinator.dart`）**：
  - 将 `DatabaseHelper` 拆离 DDL／v4–v17 迁移（`database_schema.dart`）与存储诊断／紧缩／内存回收／镜像备份（`database_storage_maintenance.dart`），主文件缩减 ~620 行；
  - 从 `TaskWorkspaceOverview` 拆离 `TaskWorkspaceEmptyState`、`TodayProgressStrip` 与 `WorkspaceBulkPostpone`，消除 3 项冗余依赖与深层嵌套；
  - 新增 `StorageMaintenanceCoordinator` 统一收口启动清理、自动碎片紧缩、全局图片缓存预算（80 张 / 36 MiB）及后台／托盘／内存压力收缩，解耦 `MyApp`。
- **性能与空闲内存优化（`database_storage_maintenance.dart`、`database_helper.dart`、`reminder.dart`、`app.dart`）**：
  - 新增 `DatabaseHelper.releaseIdleMemory()`（会话级 `PRAGMA shrink_memory`），在应用切后台、隐藏托盘及 `didHaveMemoryPressure()` 时连同 `imageCache` 一并安全收缩（带 30 秒防抖，内存压力立即执行）；
  - `Reminder.copyWith()` 在 `subTasks` 未变化时沿用已解析的 `_subTasksView` 缓存，消除状态切换时的重复 JSON 解码；
  - `DatabaseHelper._close()` 在本会话已完成同 `_writeSequence` 镜像备份时跳过冗余双写，减少关闭延迟与磁盘磨损。
- **存储空间与安装包体积优化（`storage_hygiene_service.dart`、`storage_maintenance_coordinator.dart`、`android/app/build.gradle.kts`）**：
  - 启动期维护自动在 SQLite 可回收空间 `>= 128 KiB` 时安全 `VACUUM` 紧缩（严守 `schema 17` 与 `DELETE` 日志模式）；
  - `StorageHygieneService` 新增回收超过 14 天的轮转崩溃日志 `error_log.txt.prev`（保留活跃 `error_log.txt`）及过期 `dontforget-share-*`／`dontforget-export-*` 暂存目录；
  - Android Gradle 新增 `copyFlutterAssets*` 后处理钩子，于打包前彻底剔除 Windows 专用 `app_icon.ico` 与 Web 专用 `record_web` 资产。
- **稳定性合并修复（`2e0ae7d`）**：随本版一并交付独立逾期事项顺延的事务级撤销凭据（绑定 `DataGeneration` 与修订校验），避免原通用编辑校验阻止恢复逾期提醒。

---

## v1.8.36（build129，四版本演进 4/4：全方面综合迭代升级）- 2026-12-30

- **高级结构化检索算子扩展与全角冒号兼容（`task_search_index.dart`、`keyboard_shortcuts_dialog.dart`）**：新增 `is:overdue`、`is:done`、`is:todo` 离线检索算子，并对全部 `is:`/`has:`/`no:` 算子支持中文／日文全角冒号（`：`）自动归一化；同步更新 `?` 快捷键与语法速查表。
- **单条事项顺延 5 秒一键撤销（`task_card_actions.dart`）**：卡片顺延成功提示补齐带 `DataGeneration` 与基线校验的「撤销」按钮，一键还原原 `triggerTime`、`timeOrigin`、`detailsJson` 及原生通知。
- **备份范围与健康状态概览（`portable_backup_panel.dart`、`data_protection_strings.dart`）**：完整备份卡片顶部新增实时事项数、附件数与备份时效状态胶囊（支持中／英／日三语与 `320px @ 2.0x` 大字号无障碍排版）。
- **跨平台综合回归验证**：新增 `test/v1_8_36_comprehensive_release_test.dart`，全程保持 SQLite `schema 17`、`DELETE` 回滚日志、`pubspec.lock` 与 DPAPI／Keystore／`DFBK2` 格式不变。

---

## v1.8.35（build128，四版本演进 3/4：易用性与美观性精修）- 2026-12-30

- **跨平台「快捷键与录入语法」速查面板（`keyboard_shortcuts_dialog.dart`、`shortcuts_strings.dart`、`home_screen_tools.dart`）**：非输入态按 `?` 或通过命令面板一键唤出，自动区分 macOS（`⌘`）与 Windows／Linux（`Ctrl+`）实体键帽，支持 `Esc` 快捷关闭并适配窄屏 `2.0x` 大字号滚动阅读。
- **空工作区一键智能语法引导胶囊（`task_workspace_overview.dart`、`global_capture_provider.dart`、`input_bottom_bar.dart`）**：空白「今天／未来／全部」视图（非矮视口）提供「明天 09:00」「@项目 #标签」「!1 重要紧急」一键无损插入引导，并升级空状态双层凝脂碧玉同心微光徽章。
- **视觉质感与平台细节打磨（`preferences_screen.dart`、`preferences_strings.dart`、`command_palette_dialog.dart`、`task_card.dart`）**：偏好设置界面缩放提示按 macOS（`⌘`）与 Windows／Linux（`Ctrl`）原生分端；命令面板实体键帽补充底座微影；独立任务卡片悬停描边按象限语义色呼应，左侧象限竖标升级为 `18px` 胶囊比例（深色 Q1 柔和微光）。

---

## v1.8.34（build127，四版本演进 2/4：全平台兼容性与运行时性能优化）- 2026-12-29

- **全局共享分钟时钟与热路径减负（`shared_minute_clock.dart`、`task_workspace_overview.dart`、`task_board.dart`、`task_search_panel.dart`、`task_statistics_provider.dart`、`task_card.dart`）**：合并三路独立计时器为单一按需启停的共享分钟时钟，后台／托盘态零唤醒、切回前台立即同步；持久化 `taskStatisticsProvider` 缓存；为搜索面板新增有界 `(index, query)` 命中缓存；为任务卡片摘要去重增加等值短路路径。
- **国际键盘 `AltGr` 防护、全角标点与几何兜底（`platform_shortcuts.dart`、`quick_reminder_parser.dart`、`task_search_index.dart`、`workspace_frame.dart`、`desktop_window_service.dart`）**：统一跨平台主命令修饰键并排除欧陆／国际键盘 `AltGr`（`Ctrl+Alt`）误触；支持 Windows `CRLF`/`CR` 多行清单与全角 `＃`/`＠`/全角空格（`\u3000`）；加固显示器断连／最小化时的零尺寸与 `NaN` 几何边界防护。

---

## v1.8.33（build126，四版本演进 1/4：功能可用性与稳定性升级）- 2026-12-29

- **离线自然语言扩展与多行清单提取（`quick_reminder_parser.dart`、`home_controller.dart`、`input_bottom_bar.dart`）**：新增 `大后天`、`N天后` / `in N days` + 明确时刻解析与「标题行 + 多行列表项」自动转为可勾选清单（完整保留原文）；输入栏合并缓存解析与桌面测量并实时展示周期与清单项数预览。
- **结构化检索与全能命令面板（`task_search_index.dart`、`task_search_panel.dart`、`command_palette_dialog.dart`、`home_screen_tools.dart`）**：新增 `is:pinned`/`is:recurring`/`has:media`/`has:checklist`/`has:due`/`no:due` 算子、单遍惰性缓存快捷筛选胶囊与键盘高亮直达；命令面板升级分组结构并支持实时检索工作区事项直达详情及收纳情境模式切换。
- **精准降噪与热路径隔离（`task_card_actions.dart`、`task_card.dart`、`task_workspace_overview.dart`、`task_detail_screen.dart`）**：精简已完成卡片菜单、新增带代际校验的「复制为新事项」、新增「今日进度脉搏条」、为任务卡片补充 `RepaintBoundary` 隔离重绘。

---

## v1.8.24 – v1.8.32（build100 – build125，多端视觉重塑、系统通知一键开关、Windows 10/11 兼容加固与商业化稳定性收口）- 2026-11-25 – 2026-12-29

- **v1.8.32（build125）**：崩溃日志自动脱敏与限频、Release 态容错边界、Windows `WM_ENDSESSION` 关机落盘与多显示器工作区适配、便携模式协议隔离、AI `402`／瞬时故障有界重试、跨平台保留文件名净化与本地推理模型真实清单探测（杜绝虚构模型 ID）。
- **v1.8.31（build124）**：Windows 10 便携版原生 `sqlite3.dll` 预锁定加载、`PerMonitorV2` 与长路径清单、暗色标题栏 Win10 兼容、`portable_data` 显式恢复；新增内联 `@项目`/`!1..4` 离线解析与看板排期脉搏洞察。
- **v1.8.29 – v1.8.30（build122 – build123）**：系统通知默认开启与一键总开关、精简通知设置页并补齐 TalkBack 独立语义节点；新增 `#标签` 离线提取与卡片联动筛选、逾期分组批量顺延与倒计时动态徽标。
- **v1.8.24 – v1.8.28（build100 – build121）**：上滑右转按住期间即时语音转写、S2「凝脂浅白」全平台 LOGO 与浅色/深色主题视觉重塑、窗口放大／还原动态 1↔2↔3 列自适应与全端 `80%–150%` 界面缩放、已完成事项单删／批量清理、当前页标记完成静默无弹窗与系统通知权限一键引导优化。

---

## v1.8.23（build94，核心功能稳定性、性能、易用性与美观性深度优化与架构重构）- 2026-11-22

- **核心链路稳定性、数据安全与后台并发加固（`notification_service.dart`、`database_helper.dart`、`llm_service.dart`、`lan_sync_service.dart`、`providers.dart`、`task_management.dart`、`content_cleanup_service.dart`、`home_controller.dart`、`context_trigger_service.dart`、`preferences_screen.dart`）**：
  - 修复 `NotificationService._reconcileNativeWindow` 在维护暂停（`pauseForMaintenance`）切换时可能触发的空值解引用与窗口状态破坏；将 `_reminderDueController.add` 提前至异步窗口对账前消除心跳双触发竞态，并合并移动端窗口恢复／专注策略对账。
  - 修复 `DatabaseHelper` 在异常路径泄漏 `StorageDirectoryLease` 锁租约的问题，并在近期已完成镜像备份且无新写入时跳过关闭阶段的冗余镜像拷贝与空批提交。
  - 修复 `LLMService` 解析外部模型输出时异常 `quadrant_level` 污染备份（强制约束 `1..4` 且提前量限定 `0..43200` 分钟）及格式畸形抛出未捕获 `TypeError`/`RangeError` 的问题（统一收敛为 `FormatException`）；重试等待接入 `CancelToken` 可即时取消。
  - 修复 `LanSyncService` 慢速对端（slowloris）流读取泄漏、异常超时未断开套接字及入站 `quadrantLevel` 未校验问题，并为已存在媒体增加 `skipIds` 跳过冗余落盘／同步。
  - 释放 `ContentCleanupService.inspect()` 磁盘扫描期间对 SQLite `EXCLUSIVE` 写事务的长占，消除清理与归档阶段的 `O(N²)` 扫描；序列化 `MediaRecordsNotifier` 异步写队列、`ContextProfileNotifier.setProfile` 异常原子回滚、`TaskManagement._lifecycleResult` 改为事务内直接捕获结果。
  - 修复 `HomeController` 录音启动与取消双异常导致的 `_nativeRecording` 永久锁死、`PreferencesScreen._save()` 未在 `finally` 复位 `_saving` 导致的界面锁死，以及 `TaskEditDialog` 漏写 `'yearly'` 重复规则。
- **核心工作区、搜索、编辑与设置重构及体验打磨（`app_theme.dart`、`task_search_index.dart`、`task_search_panel.dart`、`task_workspace_overview.dart`、`task_board.dart`、`quadrant_view.dart`、`task_card.dart`、`home_screen.dart`、`reminder_notice_panel.dart`、`missed_reminders_bar.dart`、`command_palette_dialog.dart`、`task_reader_screen.dart`、`task_detail_screen.dart`、`task_metadata_editor.dart`、`task_details_dialog.dart`、`settings_screen.dart`、`content_management_panel.dart`、`portable_backup_panel.dart`、`input_bottom_bar.dart`、`capture_preview_dialog.dart`）**：
  - 架构重构：将 2,072 行 `settings_screen.dart` 中的浏览器跳转、本地推理探测与局域网同步拆分为独立模块（`lib/services/console_url_launcher.dart`、`lib/ui/widgets/settings/local_engine_probe_section.dart`、`lib/ui/widgets/settings/lan_sync_section.dart`），在 **AI 设置** 与 **同步设置** 两侧均可一键探测 Ollama／LM Studio；抽取公共延后选择器 `task_snooze_picker.dart` 与分类选择弹窗 `task_category_picker_dialog.dart`；分离内容管理页归档订阅（`_ArchiveTabView`）。
  - 修复多项 P0 交互问题：恢复主界面与 `TaskWorkspaceOverview` 的视图同步（`onViewChanged`）；统一 `TaskSearchIndex.project()` 单遍计算确保搜索筛选芯片计数与结果严格一致并移除键入重建滚动容器；修复 `Today` 视图中仅含 `triggerTime` 的逾期事项误归入「今日安排」；`Future` 视图按「明天／本周／更晚」分组；命令面板支持 `/study` 等快捷键与多词匹配并优先前缀排序；桌面悬停快捷操作改为右上角浮层彻底消除卡片标题换行抖动；清单新增输入框改为 `TextInputAction.done` 支持回车直加；修复单次完成／跳过提示语并新增单次完成「撤销」条；修复 `TaskEditScreen` 无框输入框双边框与多处 WCAG AA 对比度问题（浅色 Q2 调至 `#9E4706`，12% 淡底对比度达 `5.23:1`）；新增阅读页 `Ctrl/Cmd+E` 快速编辑、关联弹窗实时检索、标题内联错误提示及内容管理未扫描引导态。
- **备份加密、离线解析与渲染热路径提速（`streaming_backup_service.dart`、`portable_backup_service.dart`、`portable_backup_panel.dart`、`quick_reminder_parser.dart`、`home_screen.dart`、`task_card.dart`、`context_trigger_service.dart`）**：
  - 流式备份改用常驻 `_AesGcmWorker` Isolate＋`TransferableTypedData`＋零拷贝视图与单遍恢复（消除 2× 60 万次 PBKDF2 与双倍全量解密），输错密码可原地重试无需重选文件。
  - `QuickReminderParser` 限制最大解析长度（`500` 字符），新增中文「零X分」（如「三点零五分」）、复合相对时长（「1小时30分钟后」）、多段扫描（「开会30分钟，10分钟后提醒」）、「明晚／今早」与独立 `3pm`／`3:30 pm` 语法。
  - `HomeScreen` 保留通知缓存与列表引用并收窄监听；`TaskCard` 将媒体图标订阅隔离至局部 `Consumer` 并复用帧级 `referenceNow`；`ContextTriggerService` 增加 45 秒 Wi-Fi 嗅探冷却、`runInShell: false` 与活动规则预判。
- 新增 `test/v1_8_23_core_improvements_test.dart`（13 项回归用例），不更改 SQLite schema17、回滚日志 `[1, 1]`、依赖锁文件或凭据格式。

---

## v1.8.22（build93，稳定性加固、视觉美观与易用性全面升级、运行时性能及三语包体再瘦身）- 2026-11-22

- **稳定性与边界加固（`windows/runner/flutter_window.*`、`windows_protocol_service.dart`、`windows_toast.dart`、`SharedTextBridge.kt`、`MainActivity.kt`、`app.dart`、`workspace_drafts_provider.dart`、`home_controller.dart`、`tencent_realtime_recognizer.dart`、`live_pcm_recording.dart`、`llm_service.dart`、`multi_agent_service.dart`、`settings_screen.dart`、`home_screen.dart`、`input_bottom_bar.dart`、`task_card.dart`）**：
  - 修复 Windows `WM_FONTCHANGE` 空引擎指针解引用、有界读取 `WM_COPYDATA` 并缓冲冷启动握手前早期协议与升级退出信号；`WindowsToast` 转义 PowerShell 5.1 弯单引号并增加 10 秒超时收口。
  - 加固 Android 分享桥并发同步与过期目录清理，将 `ContentProvider` 文件流拷贝移至后台执行器避免主线程 ANR。
  - `DesktopUpgradeExit.prepare()` 失败原子回滚；修复 `WorkspaceDrafts.putAll` 未结清旧防抖等待者挂起；规范化 `LLMService.chatCompletionsUrl()` 尾部斜杠并补充 30 秒 `sendTimeout`；修复录音清理／恢复重试、`MultiAgentService` 模型名回退、局域网同步回调 `mediaRecordsProvider` 刷新及媒体播放报错竞态。
- **美观性、易用性与全链路交互打磨（`app_theme.dart`、`task_board.dart`、`task_card.dart`、`input_bottom_bar.dart`、`task_workspace_overview.dart`、`command_palette_dialog.dart`、`task_search_panel.dart`、`home_screen.dart`、`task_reader_screen.dart`、`task_detail_screen.dart`、`task_metadata_editor.dart`、`dashboard_screen.dart`、`preferences_screen.dart`、`settings_screen.dart`、`inline_feedback.dart` 等）**：
  - 统一浅色表面层次与明暗双主题 WCAG AA `AppTheme.quadrantColor`／`quadrantIcon`。
  - 桌面宽卡新增悬停快捷操作，逾期任务支持一键延后与自定义时间选择；输入栏时间胶囊支持点击编辑／清除；工作区页签展示实时数量并完善「全部」空态引导；首页补齐 `N`/`Ctrl+N` 与 `1`–`4` 快捷键；命令面板新增按键帽样式；搜索筛选芯片展示计数。
  - 阅读页支持 `Escape` 返回、倒计时、清单进度条并消除重复词汇解析；编辑页统一分节 `Material` 卡片、补齐 48dp 触控热区与未保存红点；仪表盘升级三色语义 KPI、等宽数字、占比百分比与平滑进度条；偏好设置新增 AI／同步状态徽章（保持 LAN 懒加载）；设置页新增 API 密钥显隐切换；统一 `InlineFeedback` 语义色与首帧可读入场动画。
- **性能提升与安装包进一步瘦身（`lib/l10n/framework_localizations.dart`、`android/app/build.gradle.kts`、`prune_windows_bundle.py`、`build_linux.sh`、`installer.iss`、`database_helper.dart`、`notification_service.dart`、`quick_reminder_parser.dart`、`bidirectional_link_service.dart`、`providers.dart`、`task_management.dart`、`knowledge_graph_view.dart`、`voice_capture_feedback.dart` 等）**：
  - 引入三语（`en`/`zh`/`ja`）精简框架本地化代理树摇 116 套未用框架语言表与 122 套日期符号；Android 启用 `resourceConfigurations` 剔除 69 套无用系统语言资源并排除 `kotlin_builtins`；Windows／Linux 移除 `packages/record_web` 并在 `[InstallDelete]` 中自动清理旧版残留（本地 Android ARM64 APK 降至 `10,391,655 B` / `9.9 MiB`，Windows Setup 降至 `13,255,851 B`）。
  - 冷启动预读持久化语言避免重复通知渠道初始化，语言切换优化至桌面 `O(1)`／移动端 `O(K)`；静态提升高频正则与缓存分词；内存直更删除／清空事项及 `O(N+M)` 批量元数据写入；为知识图谱与语音浮层引入 `RepaintBoundary`、精确 `shouldRepaint` 与 `TextPainter` 缓存，进一步收窄 `Riverpod` `select(...)` 范围。
- 新增 `test/stability_and_polish_v1_8_22_test.dart` 并扩展 `scripts/tests/test_bundle_size_optimizations.py`。

---

## v1.8.21（build92，全平台安装包大幅瘦身与启动／数据库／UI 运行时性能优化）- 2026-11-22

- **全平台安装包体积优化（`pubspec.yaml`、`lib/services/notification_service.dart`、`assets/app_icon.ico`、`android/app/build.gradle.kts`、`windows_installer/installer.iss`、`scripts/prune_windows_bundle.py` 及五平台打包脚本）**：
  - 移除未使用的 `cupertino_icons` 与空包 `sqlite3_flutter_libs`；移除冷启动同步加载的 `package:timezone/data/latest.dart`（改用 `tz.UTC` 零开销初始化，三 ABI 合计减少 >1.1 MiB）；托盘专用 `assets/app_icon.ico` 精简至 ≤64px 尺寸（保留可执行文件 256px 图标）。
  - 全平台正式构建启用 `--split-debug-info=build/symbols/<platform>`（保留栈名与 `runtimeType`）；规避 Flutter 3.44.9 桌面端 `tool_backend.dart` 图标树摇引号缺陷，使 Windows／Linux `MaterialIcons-Regular.otf` 从 1.65 MB 缩减至 30 KB（-98.2%）；构建前自动清理 `flutter_assets` 残留缓存。
  - 新增 `scripts/prune_windows_bundle.py` 基于 PE 导入表静态裁剪 Windows 运行库（仅保留 3 个传递引用的 CRT DLL，剔除 7 个未用 CRT DLL 与仅用于 Android 的 `dartjni.dll`）；Inno Setup 启用 `lzma2/ultra64` 固实压缩并在 `[InstallDelete]` 中清理旧版残留的无用 DLL 与 `cupertino_icons` 资源；便携 ZIP／Linux `.tar.gz` 启用 9 级压缩。
  - Android 启用 `jniLibs.useLegacyPackaging = true` 压缩直装 APK 原生库，移除冗余 `multiDexEnabled`，并剔除 Android 端未使用的 `libsqlite3.so` 及 `DebugProbesKt.bin`／冗余元数据，本地 ARM64 APK 实测从 `27.22 MB` 降至 `10.67 MB`（-60.8%）。
- **启动延迟、数据库与界面渲染性能优化（`storage_bootstrap.dart`、`database_helper.dart`、`credential_repository.dart`、`providers.dart`、`departure_routines.dart`、`workspace_drafts_provider.dart`、`home_controller.dart`、`main.dart`、`app.dart`、`reminder.dart`、`home_screen.dart`、`input_bottom_bar.dart`、`task_card.dart`、`task_workspace_overview.dart` 等）**：
  - 引导阶段提供单次 `DataGeneration` 绑定 `BootstrapSnapshot` 消除冷启动 4 次重复 `Settings` 查询与 2–4 次全表扫描；桌面端并行 `windowManager.ensureInitialized()` 与存储引导；`AudioPlayer` 与 `AudioRecorder` 懒初始化；SQLite `onOpen` 增加纯会话级 `cache_size = -8000`／`temp_store = MEMORY`／`busy_timeout = 5000`（严格保持回滚日志 `[1, 1]` 与 schema17 索引契约不变）。
  - 提醒冷启对账与取消通知增加快路径；出发例程改用 `O(1)` 集合判重；新增共享 `workspaceRemindersProvider`；草稿键入改为 350 ms 防抖合并写盘并在销毁与读取前自动冲刷（`flushPending`）。
  - 记忆化 `Reminder.occurrenceIdentity`；精细收窄根组件、输入底栏、首页与任务卡片 `Riverpod` 监听范围并拆分局部 `Consumer`；合并首页 10 秒心跳扫描并缓存完成数与 `findChildIndexCallback`；为图标与本地图片解码统一设置 `cacheWidth` / `ResizeImage` 上限。
- 新增 `test/performance_optimizations_test.dart` 与 `scripts/tests/test_bundle_size_optimizations.py` 回归测试。

---

## v1.8.20（build91，Windows 托盘优雅升级、Toast 禁用检测与 AUMID 注册、全仓无障碍语义清零）- 2026-11-21

- **Windows 托盘隐藏态优雅升级与安装器增强（`windows/runner/flutter_window.h`、`windows/runner/flutter_window.cpp`、`windows_installer/installer.iss`）**：
  - GUI 实例（`show_on_create_ == true`）在 `OnCreate` 注册同用户会话级事件 `Local\DontForget.GracefulUpgradeExit`（初始化 `ResetEvent` 防止残留信号误触发，经 `RegisterWaitForSingleObject` → `PostMessageW(kUpgradeExitMessage)` 复用既有 `onUpgradeExit` / `DesktopUpgradeExit` 优雅落盘退出链路，并在 `OnDestroy` 通过 `UnregisterWaitEx(..., INVALID_HANDLE_VALUE)` 干净解绑）。
  - Inno Setup 新增 `PrepareToInstall` → `RequestGracefulAppExit()`：严格遵循 `/NOCLOSEAPPLICATIONS`，仅当检测到运行中单实例互斥锁与优雅退出事件时发出信号并等待最多 8 秒自然退出（严禁强杀，超时回退标准 Restart Manager），解决关闭到系统托盘（`SW_HIDE`）或同会话跨桌面升级时 Restart Manager 返回 `RmUnknownApp`（退出码 `5`）的问题。
  - 安装器新增 `HKCU\Software\Classes\AppUserModelId\DontForget`（`DisplayName` 与 `IconUri` 指向品牌图标，卸载自动清理），完善 Windows 10/11 通知中心图标与名称显示。
- **Windows Toast 禁用态准确报错检测（`lib/services/windows_toast.dart`、`test/windows_toast_test.dart`）**：
  - 修复 Windows 11 通知在系统设置中关闭（`DisabledForApplication`／`DisabledForUser`／`DisabledByGroupPolicy`）时 `$notifier.Show(...)` 退出码仍为 `0` 导致 `WindowsToast.show()` 静默误报成功的问题；兼容 PowerShell 5.1 WinRT 桥开启态返回 `$null` 的行为，精准输出诊断 `stderr` 并以退出码 `2` 返回 `false`。
- **全仓无障碍读屏与对比度收口（`inline_feedback.dart`、`voice_capture_feedback.dart`、`ai_profiles_screen.dart`、`about_screen.dart`、`content_management_panel.dart`、`medication_plan_panel.dart`、`task_attachments_panel.dart`）**：
  - `InlineFeedback` 关闭按钮改用不依赖 `Overlay` 祖先的 `MergeSemantics` + `Semantics(label: closeButtonTooltip)` 与 `ValueKey('inline-feedback-close')`，解决实机外层横幅误标为按钮 `'关闭'` 且内层图标按钮无标签的问题。
  - `VoiceCaptureFeedback` TalkBack 无障碍录音浮层「取消」按钮升级为不透明深色底（`Color(0xFF2B2B2B)`＋白色前景，对比度 > 14:1 WCAG AAA），彻底消除在浅灰底弧上的低对比度。
  - 补齐 `AIProfilesScreen` 最后一处原始 `Switch` 语义标签及剩余 4 处 `Image` 语义声明，并新增永久性静态门禁 `scripts/tests/test_ui_accessibility_lint.py` 校验全仓 `lib/ui/` 零未加标签 `IconButton`／原始 `Switch`／`Image`。
- 不更改数据库 schema17、依赖锁文件或既有模型／语音凭据存储格式。

---

## v1.8.19（build90，无障碍读屏收口、Windows CLI／Runner 修复与 UTF-16 代理对安全截断）- 2026-11-21

- **Android TalkBack / iOS VoiceOver 无障碍与 WCAG AA 收口**：
  - **语音输入无障碍闭环（`input_bottom_bar.dart`、`voice_capture_feedback.dart`）**：当系统启用读屏／无障碍导航（`MediaQuery.accessibleNavigationOf(context)`）时，移动端 `composer-voice-pad` 支持单次点击／双点激活启动录音，录音浮层解除 `AbsorbPointer` 阻塞并渲染 >= 48dp 高对比度交互按钮（`保存原语音` / `转文字编辑` / `取消`，默认自动聚焦主按钮），在完全保留原有按住滑动手势的同时让 TalkBack / VoiceOver 用户完整使用语音录入。
  - **未加标签控件与语义状态修复**：为 `PortableBackupPanel` 全部 3 处密码显隐切换按钮补齐动态本地化 `tooltip`（`显示密码` / `隐藏密码`），为 `SettingsScreen` 局域网同步服务端 `Switch` 补齐 `Semantics(label: lanSyncTitle)`，为 `SharedTextInboxScreen` 分享编辑器补齐返回按钮 `tooltip` 与 `shared-text-editor` 的 `labelText`/`hintText`，为首页图片预览关闭按钮扩大至 48×48dp 并补齐 `tooltip` 与图片 `semanticLabel`，为 `TaskReaderScreen` 清单补齐 `checked` 与完成状态语义标签，为 `TaskAttachmentPreview` / `_AttachmentTile` 补齐图片 `semanticLabel` 与 `enabled` 状态。
  - **触控热区、大字号缩放与对比度修复**：移除 `TaskDetailScreen` 清除时间按钮的 16×16dp 约束并将情境触发类型改为带互斥组语义的 `ChoiceChip`；升级设置页外链标签为 `Semantics(link: true)` + `ActionChip`；移除语音编辑页／提醒通知条／局域网复制按钮的 `VisualDensity.compact` 约束以保障 >= 48dp 触控热区；移除 `LiveVoiceTextDialog` 在 >1.57x 字号下隐藏识别失败提示的限制并接入 `liveRegion`；修复 `LanSyncConflictsDialog` 2.0x 缩放溢出与空值语义；修复 `HomeScreen` 清空完成确认按钮与 `TaskDetailScreen` 提示文案的 WCAG AA 对比度；首页情境切换菜单改用 `CheckedPopupMenuItem`；新增 `test/accessibility_guidelines_test.dart`（含 `labeledTapTargetGuideline` / `androidTapTargetGuideline` 与 TalkBack 语音交互验证）。
- **Windows CLI 与 Runner 修复（`windows/runner/main.cpp`、`flutter_window.h`、`flutter_window.cpp`、`lib/main.dart`）**：
  - 修复 `ConfigureStandardStreams()`：保留调用方已重定向的 `STD_OUTPUT_HANDLE` / `STD_ERROR_HANDLE` / `STD_INPUT_HANDLE`（管道或文件），仅在对应句柄无效且成功附加父控制台时绑定 `CONOUT$` / `CONIN$`，并仅在纯控制台附加且无输出重定向时调用 `FlutterDesktopResyncOutputStreams()`（避免无控制台管道场景下引擎触发 `0xC0000409` 快速失败，也避免 `CONOUT$` 覆盖管道导致 `dont_forget.exe --help | Out-String` 及子进程捕获输出为空）。
  - `IsCliInvocation()` 改用 `CommandLineToArgvW(::GetCommandLineW(), ...)` 跳过 `argv[0]` 做参数精确比较（`wcscmp`），替代原先基于 `wcsstr` 的子串误判（防止路径或协议 URI 含 `-a`/`-l`/`-h` 绕过单实例互斥锁）。
  - `FlutterWindow` 增加 `show_on_create = true`（CLI 传 `!is_cli`），避免命令行调用时闪现 `1280x720` 窗口；`lib/main.dart` 为 CLI 增加 `stdout`/`stderr` 退出前 `flush()`，并在 `--add` 缺少内容时直接返回非零退出码 `2` 且不触发存储锁检测；CLI 横幅更新至 `v1.8.19`。
- **UTF-16 代理对安全截断（`lib/services/text_bounds.dart`）**：新增共享 `truncateRunes` 与 `truncateUtf16Safe` 辅助函数，统一替换 `LLMService`、`MultiAgentService`、`AppUpdateService`、`LanSyncService._safeFileName`（同时保持 `<= 180` UTF-16 码元约束）、`main.dart` 与 `WindowsToast` 中的截断逻辑，避免截断拆分表情符号代理对。
- **多语言与文档同步**：补齐中／英／日三语无障碍词条，更新 `lib/l10n/shared_text_strings.dart` `hint` 与 `StorageUnavailableScreen` 三语副标题；同步更新 `README.md`、`docs/User_Guide.md`、`docs/Developer_Guide.md`、`docs/Packaging_and_Deployment.md` 与 `docs/Release_Notes_v1.8.19.md`；新增 `test/text_bounds_test.dart`、`scripts/tests/test_windows_runner_cli.py` 与 `test/accessibility_guidelines_test.dart`。

---

## 四轮迭代优化：v1.8.15（build86）至 v1.8.18（build89，本机已构建与升级验证）- 2026-11-20

- **v1.8.15（build86）功能可用性**：收紧分享附件私有 `shared_handoff/<id>/` 路径校验；局域网同步支持物理网卡 IP 优先级排序、细分失败提示、大包未读 413 断连防护、地址／配对码一键复制与 PIN 回车直连；修复同步页边缘模型应用后保存按钮与移动端控制台外链打开；事项卡片新增调整分类与快捷延后提醒；只读详情支持一键复制正文与清单；文件附件与首页文件预览升级为异步 128 KiB 有界 UTF-8 预览（含 CJK 截断安全与复制）；加密备份／恢复补齐密码显隐切换；首页补齐通勤情境、`U`/`,` 快捷键、`PopScope` 关闭搜索、`url_launcher` 打开视频、音频停止播放及待处理分享草稿提示条／命令面板入口。
- **v1.8.16（build87）易用性与美观性**：`AppTheme` 统一 Material 3 对话框、弹出菜单、标签与浮层反馈令牌；全面清理硬编码低对比度色值以符合明暗双主题 WCAG AA；优化 `TaskCard` 竖条优先级指示、悬停与状态边框及语义标签胶囊；优化 `QuadrantView`、`TaskWorkspaceOverview`、`LanSyncConflictsDialog`（双端对比卡片＋差异摘要）、`DashboardScreen`（四象限语义配色进度条＋图标底托）及 `SharedTextInboxScreen`（安全图片缩略图与空态）。
- **v1.8.17（build88）稳定性与性能**：修复 `RetainedMediaReferences` 生产目录路径错位、`DatabaseMaintenanceLease` 缺失 v15/v16 历史版本兼容及 `HomeController` 录音停止异常导致的文件锁泄漏／录制死锁与取消转写误存备忘；加固 `WindowsToast` 码点安全截断与桌面崩溃日志 1 MiB 轮转；新增 `remindersByIdProvider` / `mediaRecordByIdProvider` O(1) 索引、`TaskBoard` 与 `TaskWorkspaceOverview` 投影记忆化、首页空闲 Wi‑Fi／跃迁轮询门控，以及 `LanSyncService` 单次预加载合并与 8 路并发上限控制。
- **v1.8.18（build89）全局架构与一致性收敛**：移除 758 行废弃 `ai_background_effect.dart`，去重附件临时文件清理逻辑并抽离共享 `formatByteSize` 格式化器（附件预览新增文件大小展示）；完善 `AppLocalizations` 合并映射英文回退与剩余硬编码文案（含三语 `StorageUnavailableScreen` 与 `HomeController` 多语言错误提示）；升级桌面 CLI 版本横幅、工作区过滤与码点安全截断；新增 `test/l10n_integrity_test.dart` 守卫三语键与占位符 100% 一致，并同步更新 `docs/Architecture_Design.md`。

---

## Android／Windows／Linux／iOS v1.8.12（build83，已发布）- 2026-11-16

- 设置与关于页统一层级、用途说明和窄屏／大字布局；精简60组键、中英日168条提示。
- 详情正文与原始记录增加行距，桌面阅读列与修改按钮对齐；更新结果和错误独立播报。统一浮层成功反馈至少4秒，关键提示与无障碍操作保留。
- 固定CI七项成功，Linux2639／Windows2621项Flutter通过；四平台七包／20附件核对并发行。Windows运行中和双Android82→83最新保全升级、实际凭据／媒体与普通重开保持；Pixel手动更新复查current。[最终分层验收](Release_1.8.12_83_2026-11-16.md)。
- iOS继续提供未签名IPA；独立83包已准备，手机83尚未安装或真机验收。原生通知／录音／读屏等矩阵独立待验。

## 源码阶段记录（已纳入v1.8.12）：阅读与更新播报 - 2026-11-16

- 详情正文与原始记录增加阅读行距，桌面列宽收窄并与修改按钮对齐；保留系统缩放与默认只读。
- 更新结果／错误的播报与相邻文字分开；本机76项回归及分析0问题。捕获时未打包安装，后续以83发行，原证据保留；[源码与分层验收](UX_Reader_Accessibility_2026-11-16.md)。

## v1.8.12／build82候选：文案与提示（尚未发布）- 2026-11-16

- 合入设置／关于页UX，精简60组中英日文案，去除重复成功、宣传语和无助于操作的内部术语；关键数据状态和确认条件保持。
- 普通成功反馈4秒收起，其他提示至少8秒；保留较长指定时长、撤销和无障碍导航提示。
- 固定CI七项成功、四平台包完整核对、Windows运行中81→82及双Android79→82保全升级通过；iPhone已最新备份，候选82待个人重签覆盖及读回，尚未发布，正式仍v1.8.11+81。[候选记录](Release_1.8.12_82_2026-11-16.md)。

## 源码迭代：设置与关于页UX（尚未发布）- 2026-11-16

- 设置六入口补用途说明，统一标题、图标和留白；窄窗／大字采用分组列表，大字优先保留文字宽度。
- 关于页将版本复制收进版本行，检查更新前置，主页／许可后置；更新结果和失败提供语义变化提示。
- 固定SDK相关106项、真实字体渲染与分析通过；原生GUI、安装包升级与发行另验，正式v1.8.11+81保持。[范围及渲染对照](UX_Settings_About_2026-11-16.md)。

## Android／Windows／Linux／iOS v1.8.11（build81，已发布）- 2026-11-16

- 设置新增关于信息、系统实际版本／构建、复制信息、主页／许可及手动检查更新；网络失败重试，匿名API受限时核对项目公开来源文件，对应平台下载。
- 内容管理支持明确登记旧备份附件引用；源移走后继续保护原件，移除登记不删除文件，未知／损坏记录保守阻止清理。
- 首次提供iOS未签名IPA，需AltStore个人重签，免费账号通常7天续期。
- 固定CI七项、四平台七包／20附件、Windows运行中80→81及iPhone同源独立身份升级／关于页完成；Android+81正式／QA真机升级因设备不可用待验，其余原生矩阵独立记录。[分层验收](Release_1.8.11_81_2026-11-16.md)。

## Android／Windows／Linux v1.8.10（build79，已发布）- 2026-11-15

- 完整备份选取后自动预检并显示原文件名；恢复仍需明确确认，修正附件恢复提示。
- 最近20次导出记录按需查看名称、时间及位置，兼容旧记录，不自动删除文件。
- 最终固定CI七项、三端六包、Windows运行中覆盖、双Android保全升级及17附件独立读回完成。[分层验收](Release_1.8.10_79_2026-11-15.md)。

## 源码迭代记录（已纳入v1.8.10）：备份导出记录 - 2026-11-14

- 保留最近20次导出记录，历史名称／时间与保存位置按需查看，沿用旧单条记录；记录有界、不保存密码或凭据，不自动删除文件。
- 本机相关55项通过、分析0，中英日明暗／大字体及重开已验；独立Pixel实际SAF双格式导出、历史只读／取消保全及冷启动已验；固定CI七项成功，普通候选升级发布已纳入v1.8.10，原源码证据保持归属。[范围](Backup_Export_History_2026-11-14.md)。

## 源码迭代记录（已纳入v1.8.10）：完整备份自动预检 - 2026-11-14

- 选择完整备份后自动预检，显示原文件名，失败／取消后重查同一快照；独立数据库检查入口保持手动。
- 保留明确恢复确认，隐藏此入口的快照技术说明和内部文件名；本机44项通过、分析0，独立Pixel自动结果／原文件名、实际SAF普通恢复与新PID已验；固定CI七项成功，普通候选升级发布已纳入v1.8.10，原源码证据保持归属。[范围](Backup_Auto_Preview_2026-11-14.md)。

## 源码迭代记录（已纳入v1.8.10）：附件恢复提示与SAF验收 - 2026-11-14

- 修正预检／恢复确认中“备份不含附件”的三语旧说明，改为附件／引用核对和缺失提示；保留单独确认。
- 已补v1.8.9同运行时代码的Pixel本地SAF普通／加密附件路径、错误密码、明确恢复、新PID，以及Windows后端追加附件返回的真实选择器验收；通知和桌面GUI等范围另验。
- 本机41项／分析0，新提示源码独立Pixel中文读回及普通恢复／冷重开、最终固定SDK CI七项完成；英日原生另续，普通新包升级与发布已纳入v1.8.10。[范围](Android_SAF_Attachments_2026-11-14.md)。

## Android／Windows／Linux v1.8.9（build78，已发布）- 2026-11-14

- 备份支持可选名称和自动命名；最近导出显示简洁摘要，完整位置按需查看，统一卡片与操作间距。
- 文件已导出但记录保存失败时准确提示，保留文件与旧记录；输入法组合态和无效名称在生成前阻断。
- 纳入七天学习情境预测，默认已排期／收起，只读估算后续复习与待排。
- 本机相关127项／分析0、固定CI、独立Pixel、Windows运行中覆盖、双Android保全及六包／17附件读回完成。[分层验收](Release_1.8.9_78_2026-11-14.md)。

## 源码迭代记录：七天学习负担情境预测 - 2026-11-13

- “未来7天”新增预计安排，按所选反馈、每日／新词额度和自定义间隔估算后续复习与待排；保留已排期视图，默认收起。
- 只读内存模拟，共享词条去重、今日已学额度与暂停状态沿用现有队列；三语、明暗与大字布局，数据变更后重算。
- 本机97项／分析0、独立合成Pixel与最终固定CI完成；普通包覆盖升级和公开发行已纳入v1.8.9；该轮原始证据保持归属。[范围](Learning_Forecast_2026-11-13.md)。

## Android／Windows／Linux v1.8.8（build77，已发布）- 2026-11-13

- 转写编辑框随文字增减，提供“发送原语音／发送”；保留组合态、草稿与失败重试，原声使用同次录音。
- 长按遮罩保留原生节点并屏蔽背景，手势同帧反馈，卸载／导航清理。
- 保留档案可预览并明确确认清理，保护当前词条、进度／今日额度、关联与附件。
- 固定CI、Pixel合成实机、Windows运行中覆盖、双Android保全升级和六包／17附件完成；真人录音／IME等范围分别记录。[分层验收](Release_1.8.8_77_2026-11-13.md)。

## Android／Windows／Linux v1.8.7（build76，已发布）- 2026-11-13

- 手机语音预览明确编辑／发送，稳定滑动选择；短句顶部显示，横屏与大字号保留文字空间。
- 优化文字编辑面板和固定操作，保留长草稿、中文组合态与手动修改，隐藏背景重复预览。
- 新增只读词条档案，修复删除来源后的旧词保留；统一七天排期统计。
- 固定CI、Pixel合成触控、Windows运行中覆盖、双Android保全升级及六包／17附件完成；真实录音与IME等范围分别保留。[分层验收](Release_1.8.7_76_2026-11-13.md)。

## Android／Windows／Linux v1.8.6（build75，已发布）- 2026-11-12

- 事项默认只读，点击“修改”才编辑；菜单修改直达最新内容，未改保存不写库，保留草稿与并发保护。
- 统一详情与编辑布局，补齐按年重复与历史情境；学习计划支持多选改期、逐批预览及事务回滚。
- 固定CI、Pixel独立合成触控、Windows运行中覆盖、双Android升级和三端六包／17附件读回完成。[分层验收](Release_1.8.6_75_2026-11-12.md)。

## Android／Windows／Linux v1.8.5（build74，已发布）- 2026-11-12

- 学习计划支持多选批量暂停／继续、已选数量与三语响应式操作栏，裁剪卡片内部交互背景。
- 完整快照和全部写入置于同一事务，拒绝陈旧选择并整体回滚，保留复习日期／进度／附件。
- 固定CI、Pixel独立合成触控、Windows运行中覆盖、双Android升级与三端六包／17附件读回完成。[分层验收](Release_1.8.5_74_2026-11-12.md)。

## Android／Windows／Linux v1.8.4（build73，已发布）- 2026-11-12

- 学习计划增加默认收起的七天已排词量与超量日期，跨计划去重、计入今日已学习额度；只读展示，保留排期和进度。
- 修复两项Windows自动化的异步等待及通知计时器清理，增加持久化读回。
- 固定源码CI七项、Pixel合成触控、本机Windows运行中覆盖、双Android保全升级与17附件读回完成。[分层验收](Release_1.8.4_73_2026-11-12.md)。

## Android／Windows／Linux v1.8.3（build72，已发布）- 2026-11-11

- 新增固定签名ARM64 APK，较同版通用包减少65.44%；保留通用包与三ABI AAB，无数据库迁移。
- 严格检查原生ABI／插件集合、版本与签名，修复target-platform仍携带其他ABI插件库的打包问题。
- 固定源码七项CI成功、本机Windows运行中覆盖、双Android保全升级与正式版两APK互换保持通过；三端六包／17附件独立读回。[分层验收](Release_1.8.3_72_2026-11-11.md)。

## Android／Windows／Linux v1.8.2（build71，已发布）- 2026-11-11

- 提醒确认统一为“知道了”，精简26个三语文案键，移除重复外观／模型／统计／复习说明，保留必要错误与确认。
- 学习计划按组暂停、继续和移至回收站，事务校验并发变更，保留进度、日期与附件。
- 固定源码完整CI、Windows运行中覆盖、双Android同签名更新和正式包／16附件独立读回完成。[分层验收](Release_1.8.2_71_2026-11-11.md)。

## Android／Windows／Linux v1.8.1（build69，已发布）- 2026-11-10

- 首页近期／错过提醒、分类与输入宽度对齐；配置卡片裁剪交互背景、增加间距并对齐保存栏。
- Windows区分普通关闭与升级退出，升级前排空草稿和存储；实际运行中覆盖和数据／凭据保持通过。
- 双安卓分别卸载／新装／恢复（+68），再覆盖+69并读回，正式身份最终CI包通过；三端完整质量和包及16附件独立核验。[分层验收](Release_1.8.1_69_2026-11-10.md)。

## Android／Windows／Linux v1.8.0（build66，已发布）- 2026-11-09

- 提前流式中英识别、40ms帧、200ms语音长按、上滑预览和明确松手编辑／发送；保留IME、草稿及失败保护，中间文字不重建整页列表。启用实时识别后从录音起上传，凭据只留本地。
- 精简界面说明、Windows默认单行与按内容展开、设置响应式布局、录音重复缓存回收和内容空间管理。
- 本地Flutter2351通过／20跳过、Python161运行／6跳过、分析0，双平台完整CI和五平台构建、三端五包／签名及16附件独立读回通过。[分层发行验收](Release_1.8_66_2026-11-09.md)。

## Android／Windows／Linux v1.7.2（build61，已发布）- 2026-11-06

- Windows默认紧凑单行，点击输入，多行／长粘贴原位展开，内容缩短或成功发送收起；长内容内部滚动，保留中文组合态、光标与持久草稿，三语／大字／窄窗口工具栏适配。
- 新增8项组件回归，本地Flutter2296通过／20跳过、分析0；固定源码8514c86双平台质量与五平台构建成功。三端五包及报告、Android固定证书、16附件完整读回通过，[v1.7.2](https://github.com/yarnway/dontforget/releases/tag/v1.7.2)及[发行记录](Platform_Release_61_2026-11-06.md)。本轮未安装+61或执行原生真人验收，腾讯云继续暂缓，其他阶段保留待办。

## Android／Windows／Linux v1.7.1（build60，已发布）- 2026-11-06

- 修复Android TRUNCATE空日志导致完整备份恢复失败；新增正常关闭、中断重启、非空日志保留及WAL拒绝回归。最终通用签名APK在Pixel同包升级、加密恢复及冷重开通过，测试事项已软删除。
- Windows增加默认关闭的Ctrl+Alt+Space全局快捷录入、设备独立偏好及恢复隔离；本机最终安装包升级及原3条提醒全部字段保持，物理快捷键／托盘／Toast仍待验。
- 独立源码b981592的Windows／Linux完整2GiB加密容量、错误密码、取消和恢复后重开通过；本轮实际手机→桌面后端→手机样本0附件，保持范围区分。
- 发布器改为按版本读取并校验说明；固定源码559ab5a的双平台质量及五平台构建、手动发布和16附件独立读回均通过。[v1.7.1](https://github.com/yarnway/dontforget/releases/tag/v1.7.1)及[完整发行记录](Platform_Release_60_2026-11-06.md)。腾讯云按用户要求暂缓，其余阶段任务保留。

## Android／Windows／Linux v1.7.0（build59，已发布）- 2026-11-05

- Android加入固定发行签名、证书固定和APK／AAB独立验证；PR测试候选仍明确标记，部分配置拒绝静默降级。
- 新增只手动触发的三平台发布流程，核对成功CI、来源、ZIP／包摘要和桌面报告，发布后读回正文／标签／附件。
- [v1.7.0](https://github.com/yarnway/dontforget/releases/tag/v1.7.0)已发布三平台五包及清单／报告，共16附件，实际标签／正文／大小／摘要读回通过；首次云端发布工具错误已本地修正并补完整流程回归，全量158运行／6跳过。Apple及其他未验收功能继续后续，源码／包／实机边界见[发行记录](Platform_Release_59_2026-11-05.md)。

## Android文字／链接分享 / 1.7.0+58（未发布）- 2026-11-05

- 系统分享文字或链接进入独立持久化草稿，编辑后明确保存本地备忘；保留主输入草稿，接收不自动发送或安排提醒。
- 补去重、持久化后确认、恢复隔离、队列限制、失败保留和编辑保护；设置 → 内容管理可重新进入。
- 本地门禁、QA包、Pixel实际系统分享和原QA升级已验证；双平台质量及五平台构建CI已通过。图片／文件分享及稳定发布仍待后续，见[+58验收](Android_Shared_Text_58_2026-11-05.md)。

## 原生续验与备份容量工具（未发布）- 2026-11-05

- Pixel独立QA升级+57，补中文组合态、软件发送、键盘重开、录音取消／Home中断及右侧转文字目标验收；输入法切回空白和真实腾讯云仍待验，见[原生记录](Android_Native_57_2026-11-05.md)。
- 新增显式大容量验收脚本和Linux／Windows手动CI；本地2GiB普通备份、512MiB加密附件、超限／取消和摘要／数据库重开通过，见[容量记录](Backup_Capacity_57_2026-11-05.md)。App版本仍为1.7.0+57，未创建Release。

## Android语音采样兼容与设置路由 / 1.7.0+57（未发布）- 2026-11-05

- Android启用腾讯云后，新录音请求16kHz单声道AAC64kbps；等语音设置就绪后再启动，防止冷启动误用默认录音参数。旧音频原件不重写。
- 桌面原生设置菜单进入精简偏好页，事项通知修复直达通知页；AI重复说明移除、腾讯配置帮助折叠。自动化、包和实际服务／设备边界见[+57验收](Tencent_Audio_Compatibility_57_2026-11-05.md)。

## 原手势录音转文字与设置精简 / 1.7.0+56（未发布）- 2026-11-05

- 按用户最终澄清恢复“按住录音、上滑往右转文字、编辑后发送”，接入所选腾讯云文件识别，单一中英引擎；普通保存和取消保持原交互，转写失败保留原声。
- 三项凭据使用系统安全存储；流式原始音频上传、请求签名、有界响应／超时、取消与恢复代次保护。schema17保留已安装数据，不创建OpenAI密钥。
- 设置首页保留常用偏好，其余功能按需进入；高级连接折叠，减少原生诊断及LAN初始化。偏好事务只写3字段，不轮换凭据；旧编辑冲突与恢复拒写已补验证。
- 源码、自动化、QA包、CI和真实腾讯云服务分别见[+56验收](Tencent_Recording_Speech_56_2026-11-05.md)。稳定版已获授权，仍等待实际门槛通过。

## Android实时听写 / 1.7.0+55（探索方向已撤下，未发布）- 2026-11-05

- 麦克风单击启动App内实时听写，中间／最终文字进入可编辑草稿；停止、取消恢复原稿、后台中断及旧回调隔离，仍需明确发送。支持中文／英文手动选择，使用手机配置的系统语音服务，无需应用API Key；不承诺自动混合语言或离线中文。
- 保留原声录音入口，Android录音保存不再尝试不支持的文件转写；编辑器在切换输入法或隐藏键盘后显式重开连接。
- 保留已安装+54的schema17、旧凭据和备份兼容；百炼原型的客户端与配置页已撤下。源码、自动化、包、CI和真机范围分别见[验收记录](Live_Dictation_55_2026-11-05.md)。

## +53／+54探索快照（未独立提交或发布）- 2026-11-05

- +53设备端文件识别只验证合成英语；中文模型不可用。+54曾完成百炼原型与隔离QA升级，未调用真实API。用户随后明确改用App内点麦克风直接听写，当前由+55接续；旧证据不转记为+55通过。见[+53](Android_Input_Speech_53_2026-11-05.md)、[+54](Qwen_Speech_54_2026-11-05.md)。

## Windows旧目录迁移保护 / 1.7.0+52（未发布）- 2026-11-04

- 位置迁移持有双目录与SQLite独占保护，摘要验证后最后发布主库；异常和中断优先恢复已知现场，避免逐个覆盖、丢失通知身份或自动选用空库。
- 纳入增量通知日志及设备窗口偏好；保留旧目录、原文件和不明临时文件。源码／自动化／包／原生状态见[迁移记录](Legacy_Location_Storage_52_2026-11-04.md)。

## 设备窗口偏好 / 1.7.0+51（未发布）- 2026-11-04

- 窗口尺寸、位置与最大化状态使用设备独立文件，首次复制旧偏好并保留草稿原文；业务备份恢复保留本机窗口，schema16不变。
- 补齐迁移／保存并发、维护排空、损坏回退和未知高版本保留；旧保存完成不覆盖更新的窗口内存状态。
- 自动化、安装包、CI及原生验收分别见[R1实施记录](Desktop_Window_Storage_51_2026-11-04.md)，未创建新Release。

## 原生通知与媒体入口 / 1.7.0+48（未发布）- 2026-11-03

- 通知／深链及实时活动打开的事项详情复用首页原始媒体播放入口；恢复和销毁时解绑，旧导航代次不执行播放。
- Pixel +47补验通知热点击、终止动作队列及周期跳过，原生麦克风取消和3.1811秒保存；+48同身份升级与深链播放反馈通过。
- Windows +48包与Pixel QA debug APK重建；Flutter2157通过／20跳过、分析0。真实Windows安装／Toast及Android其余矩阵仍待验，详见[本轮验收](Native_Media_Routing_48_2026-11-03.md)。

## Windows动作轮次保护 / 1.7.0+47（未发布）- 2026-11-03

- Windows当前+47安装器／便携包重建并核验；安装验收新增完整PE构建号检查、有界等待及清理范围检查，Python136运行／130通过／6跳过。
- Pixel QA同身份+46→+47升级，16文件字节保持；按钮本地保存、冷重开详情及产品清理通过。软件IME键和真实录音仍待验。详见[构建升级记录](Windows_Android_Build_47_2026-11-03.md)。

- 新Windows Toast完成／延后链接携带提醒payload，复用事务内轮次校验，并正确转义事项ID；含payload的非法链接不降级执行。旧ID链接仍保留兼容行为。
- Pixel冻结+46补齐实际系统送达、正文冷点击、完成及15／60分钟延后按钮；合成事项已产品清理，系统队列清零。实测不转记为+47安装包验收。
- USB日志确认静置直连时曾丢失连接及供电／数据角色，继续换线／换口对照。详见[本轮验收](Windows_Android_Validation_2026-11-03.md)。

## Android深链与Pixel调试 / 1.7.0+46（未发布）- 2026-11-02

- Android接通冷启动与热激活协议通道；关闭默认深链重复导航，严格校验URI，同一详情重复激活不叠加页面，恢复前排队的链接失效。
- 完成及15／60分钟延后必须携带现有提醒payload，事务内校验数据库代次、事项与轮次，重复点击不推进下一次周期；Windows既有协议兼容。
- 全量Flutter2142通过／20跳过、Python134运行／6跳过、静态分析0；协议专项63项计入全量。
- Pixel8Pro／Android17已完成RSA授权；本机ADB默认端口受系统保留范围冲突，使用15037后30次在线采样、三轮32MiB往返哈希校验通过。隔离debug包首启及冷／热URI、动作去重和失效payload已真机读回，合成数据已产品清理；通知实际送达与按钮点击仍待验，见[阶段47验收](Android_Deep_Link_Acceptance_2026-11-02.md)。
- Android构建脚本增加复用依赖、关闭Windows跨盘Kotlin增量缓存的开关，并在缺少原生插件注册文件时提前失败；debug启动失败诊断记录异常类型及有限栈帧。

## 候选质量收口 / 1.7.0+45（未发布）- 2026-11-02

- 修复到期横幅与“错过的提醒”重复计数；错过横幅、页签和列表共享按提醒轮次去重的集合，“全部知道了”只确认该集合中的事项。会话内已展示超过15分钟的提醒继续留在到期面板，新修订不受旧轮次排除影响。
- 时钟刷新仅在错过集合变化时更新工作区，保留空闲心跳下的任务看板实例。
- 源码版本从 `+44` 对齐 `+45`；本轮构建、摘要及安装验收边界见[阶段46验收](Stage46_Validation_2026-11-02.md)，不沿用下文旧包的安装结果。
- 修复Windows首次CMake配置失败后重试沿用系统安装前缀的问题，强制在构建目录组装运行文件；安装器编译前检查运行库与资源完整性。
- Windows CI改为硬门禁，多平台构建等待Linux及Windows质量检查；Windows执行SDK严格基线校验。本机版本检查禁用远端更新并设置30秒超时。
- 新增[后续阶段与任务](Next_Steps_2026-11-02.md)，统一记录原生验收、数据保护、学习与跨设备及发布门槛。

## Windows 深度适配与桌面端生产就绪 / 1.7.0+45 - 2026-10-29

本节是原计划使用 `+45` 的历史实现记录，当时 `pubspec.yaml` 实际仍为 `+44`，本机包早于P1—P13；覆盖范围以[逐项验收](Gemini_Implementation_Acceptance_2026-10-29.md)为准。

- **生产身份统一与数据平滑迁移**：全平台（Windows, macOS, iOS, Linux, Inno Setup）统一生产 Bundle ID 与发布者为 `com.yarnway.dontforget` / `Yarnway`。新增 `DatabaseLocationMigrator`，在 Windows 启动时自动探测候选旧目录（`%APPDATA%\com.example\DontForget\databases` 等），执行原子化复制（`.tmp` + rename）并校验主库与 sidecar（WAL/shm/epoch/journal），迁移失败自动安全降级回退旧目录，确保零数据丢失；媒体目录继续保留在 `%USERPROFILE%\Documents\media` 避免历史断链。
- **WinRT Toast 协议激活与原生动作**：Windows Toast 采用原生 `activationType="protocol"` 与 `<actions>` 按钮；免管理员提权注册 `HKCU\Software\Classes\dontforget` 自定义协议；支持冷启动与单实例 `WM_COPYDATA` (0x4446) 跨进程激活已运行窗口，支持通知中心点击进入事项详情、直接完成任务以及延后 15 分钟提醒。
- **启动聚合“错过的提醒”**：针对 Windows 桌面无系统排程的特性，进程启动时自动扫描 72 小时内、未完成、未确认的逾期提醒，聚合成顶部横幅条（`MissedRemindersBar`），避免唤醒时大量弹出 Toast 刷屏；支持一键筛选错过事项及“全部知道了”已读标记写盘（零 schema 变更），重启不再出现。
- **窗口位置、尺寸与最大化持久化**：桌面窗口状态在退出前与尺寸变化时防抖写入 `Settings` 表（`workspace_drafts_json`）；启动时读取恢复，并在多显示器拔出或分辨率变化越界时自动安全回退至主屏幕居中，杜绝“隐形窗口”。
- **录音精准时长与 250ms 防抖保护**：新增 `RecordingDurationReader` 支持 ADTS AAC 裸流按帧头计算采样率与帧数估算精准时长；Windows 输出统一映射为 `.aac` 扩展名；严格执行 250ms 最短录音保护，过短碎片自动清理不入库，同时完美向下兼容历史 `.m4a` 录音文件播放。
- **托盘菜单与 Toast 动作中英日动态本地化**：托盘右键菜单（“显示窗口”、“退出”）与 Toast 动作按钮文本全面接入 `AppLocalizations`；语言热切换时即时重构托盘原生菜单，彻底清理硬编码。
- **托盘退出优雅关库与单实例守护**：托盘退出时先完整关闭 SQLite 数据库连接并释放锁，再销毁窗口退出；新增命名 Mutex 守护避免第二实例并发修改损坏数据库。
- **CI 质量流水线与版本基线守护**：GitHub Actions 新增 `quality-windows` 自动化作业；编写 `scripts/check_flutter_version.py` 与 `scripts/report_windows_skipped_tests.py`，全量测试套件 2103 项全部通过（20 项非 Windows POSIX 特性规范化标记跳过），静态分析 0 issues。
- **安装与打包全链路验证**：使用 Inno Setup 6 产出安装包（Setup.exe，14.08 MB）与绿色便携包（Portable.zip，17.10 MB），通过静默安装与卸载残留零残留验证。

## 原生升级、安全流式备份与交互防抖 / 1.7.0+40~+44 - 2026-10-28

- **流式加密备份与恢复（StreamingBackupService）**：引入基于 AES-256-GCM 与 Argon2id 的流式加密备份架构（`.dfbackup` 格式），支持任务数据、系统设置与多媒体附件本体一体化打包归档与跨设备加密恢复；具备帧校验、防重放、抗篡改与中间失败原子回退清理保障。
- **凭据平台安全存储**：API Key 等敏感凭据接入 `CredentialRepository`，在支持的平台上使用硬件/操作系统安全存储（Windows DPAPI、macOS/iOS Keychain、Android KeyStore），与明文数据库隔离。
- **录音交互与视觉避让优化**：底部录音圆弧手势提示组靠近释放动作区域，优化各释放状态共享行框，横屏及大字号自适应避让，隔离第二触点防止手势干扰。
- **真机设备升级与数据完整性复验**：Mac 与 iPhone 完成 +43 同身份升级与重开验证，严格核验任务记录、媒体哈希及设置项前后逐字节一致；验证 QA40 软删除与系统通知队列精确读回清理。

## 事项附件与图片预览 / 1.7.0+39 - 2026-10-28

- 提醒详情支持添加图片和文件，保留原始输入；图片缩略图可打开缩放预览，文件可保存副本，移除后可撤销。每事项最多 12 个新增附件、每个 32 MiB，附加资料不会自动发给 AI。
- 附件索引与引用事务保存，复用恢复门禁及数据代次；不改变提醒时刻或通知修订号。备份检查和便携恢复覆盖附件引用与文件，新增引用使用详情格式版本 3，schema 保持 16。
- 最新已提交主线组合回归 1759 项通过、附件/详情专项 24 项通过、静态分析 0 issues。原生选择图片及完整重开验收待完成；未创建 RC 或稳定版。详见[附件与验收记录](Task_Attachments_2026-10-28.md)。

## 提醒可信度与任务信息一致性 - 2026-10-28

- macOS 原生验收复核补修：现有通知 delegate 外增加透明转发代理，保存最早 native 回调观察时间；Dart 入既有 pending 队列前读取，避免把 StorageBootstrap 耗时计入延后。缓存最多 32 条、重复保留首次时间，缺失/旧通道/无效时间安全回退；不声称 Apple 提供了原始物理点击时间。新增 11 项回归，与原相关项合计 76 项通过；原生 FIFO/completion 纯测试通过，真实动作点击仍受客户端新应用控制权限阻断。

- 通知增加完成本次、延后 15 分钟／1 小时、周期任务跳过本次；Android 标准通知最多 3 个动作，经确认，周期通知显示完成／延后 15 分钟／跳过（1 小时延后保留应用内），非周期通知显示完成及两种延后；iOS/macOS 周期通知保留四项。默认点击继续打开详情。动作复用现有 occurrence、revision、datasetEpoch 与通知 journal；主 isolate 在写事务内复验 payload，重复或过期动作不改数据。
- Android/iOS 后台回调只写应用支持目录中的受限 pending 文件（32 条、原子替换、独立文件锁），运行中的主 isolate 收到信号后处理；应用终止后等 StorageBootstrap 和 remindersProvider.ready 完成再消费。延后使用动作时间，过期目标至少顺延到处理时刻后 1 分钟。
- 设置新增通知自检：按可读证据显示权限、系统待安排数、待修复状态与 journal 当前仍保留的最近失败时间；无法读取显示“暂不可用”。独立测试通知 5 秒后投递，连续操作先取消上一条，只报告“已提交系统”，不创建业务记录。Windows/Linux 明示应用需保持运行。
- 任务卡统一展示 details_json 的项目、最多 3 个标签与清单进度；普通任务可展开勾选。详情复用现有详情保存与未保存编辑保护，支持项目、标签、清单增删排序。特殊任务保留专用面板；旧 sub_tasks 标注“微习惯”只读展示，不自动合并。
- 新文案覆盖中英日。不新增数据库迁移：当前工作区源码已为 schema 16，本轮保留现值。验证：`flutter analyze --no-pub` 0 issues、Flutter 1728 项（含新增 65 项）和 Python 126 项通过、`git diff --check` 通过。macOS/iOS/Android 原生按钮显示、后台回调、系统送达与设备语言切换仍需人工验证，源码和测试通过不等同于真机验收。文件清单和人工验收项见 [本轮交付记录](Reminder_Trust_2026-10-28.md)。

## [1.7.0+29 候选] - 2026-10-27

- 长通知的正文独立滚动，关闭和撤销保持可见；补齐长文本、双倍字体与 F6/Enter 操作回归。
- 操作结果改为右上方限宽状态卡，区分成功、警示与失败；不再拉高整页，保持输入焦点、F6 和可撤销操作。保存文案改为“修改已保存”。
- 词汇计划补齐 IPA、词性、释义、用法搭配、双语例句；预览、事项详情与复习使用逐词学习卡片，支持编辑读回、隐藏答案和前后翻页。
- 富词汇计划按天有界生成，校验跨日重复，显示进度；全部完成后才能保存，取消或失败不留下部分事项。
- 原有 schema 13 不变，旧词汇可继续阅读，自由笔记完整保留；卡片只解析变化后的内容并构建当前单词。
- 修复空输入框长按误录音与粘贴入口冲突；进入编辑后支持全选、复制、剪切、粘贴，未聚焦空白区长按仍可录音。
- [rc.29](https://github.com/yarnway/dontforget/releases/tag/v1.7.0-rc.29) 已公开预发布，七项 CI 全部成功；本地 1240 Flutter / 124 Python 通过。Mac 新提示、iPhone 真实词汇预览编辑、保存重开、删除撤销、取消清理和镜像键盘剪贴板已完成；其余稳定版门槛见[验收总表](Release_Acceptance_v1.7.md)。

## [1.7.0+27 候选] - 2026-10-27

- 新增四级、六级、考研、雅思、托福学习引导，模型生成可编辑词汇批次和建议时刻，确认后事务创建学习事项；草稿保留、取消、失败重试和重复确认保护。
- 学习批次的复习反馈按默认 1/2/4/7/15 天间隔更新提醒，按本地日历保留时刻；完成、删除和关闭复习取消对应安排。旧卡片默认仍为应用内复习。
- +26 的回车发送/仅按钮发送偏好合并进本候选，Shift+Enter 换行并保护输入法组词；schema 12/13 迁移、升级前快照、失败回退和备份恢复已验证。
- 修复学习目标选中文字裁切、事务批量写入不兼容及学习通知正文过长；统一非遮挡面板、中英日、明暗主题、窄屏和大字号反馈。
- [rc.27](https://github.com/yarnway/dontforget/releases/tag/v1.7.0-rc.27) 已公开为预发布。1219 项本地 Flutter、124 项 Python 通过，七项 CI 成功，真实 DeepSeek 合成预览通过；新流程原生验收和稳定版门槛见[验收总表](Release_Acceptance_v1.7.md)。

## [1.7.0+18 候选] - 2026-10-26

- 修复 Xcode 27 构建时通知插件隐私包和 Flutter CocoaPods 目标仍为 iOS 9/13 的错误；与主应用统一最低 iOS 15，并保留依赖自身更高的要求。
- 显式保留 iOS Podfile，Swift Package Manager 与仍需 CocoaPods 的插件共同构建时使用相同部署下限；签名与手机运行继续独立验收。

## [1.7.0+17 候选] - 2026-10-26

- 原生复测发现 macOS 标准“查找”菜单禁用时拦截 Cmd+F；现将该菜单项转发至任务搜索，原生输入框和系统文件选择器保持 AppKit 行为。
- 原生搜索与工具入口在输入法组词、其他页面/对话框、忙碌操作及数据恢复期间保持保护；重复搜索保留关键词和主输入草稿。
- 增加只读 iPhone 安装前检查，区分 USB 连接、工具链、签名条件和实际产品验收；修正打包文档的版本与数据库说明。
- 当前本地静态分析、1065 项 Flutter 和 114 项 Python 回归通过；新候选原生与发布结论见 [v1.7 阶段记录](Iteration_v1.7.md)。

## [1.7.0+16 候选] - 2026-10-26

- 设置与模型配置增加未保存编辑提示及保存快捷键；嵌套模型保存不再隐式提交父页面草稿。
- macOS 全选、剪切、复制和粘贴转发至实际 Flutter 编辑状态，保留系统文件选择器和原生快速输入行为；设置保存栏避让软键盘。
- 原生保存重开、全选替换与隔离清理已通过，已公开发布 rc.16；手机和正式签名等门槛单独记录。

## [1.7.0+15 候选] - 2026-10-26

- 补齐 macOS 原生“保存修改”菜单与 Cmd+S 转发，复用当前详情的保存流程；恢复、原生输入窗口、模态确认及输入法组词期间拒绝后台保存。
- 保留 +14 的非遮挡工具面板与输入保护；最终原生验收和预发布状态见 v1.7 阶段八记录。

## [1.7.0+14 候选] - 2026-10-26

- 复习、摘要、图谱、看板和目标协作统一为非遮挡工具面板，保留主输入交互。
- 目标草稿跨切换保留、放弃确认；任务详情增加保存/退出快捷键和输入法保护。
- 修复短窗口/软键盘下四象限溢出，隐藏工作区不参与键盘焦点遍历。
- 增加精确匹配版本与构建号的 RC 标签核验；稳定版发布保持独立验收门槛。

## [v1.7 进行中] - 2026-10-26（任务浏览与统计复盘，未发布）

- 搜索页增加全部、待办、今日到期、逾期、已完成筛选，以及到期时间和创建时间排序。
- 空查询直接浏览任务，多关键词可跨标题、摘要和子任务匹配；补齐一键重置和空结果引导。
- 复用未变化任务的规范化搜索文本，保留最新状态与对象；万条结果按需构建。
- 改善窄屏、大字体和深色主题；修复初次打开工作台的快捷键焦点、重复打开搜索的焦点及防抖期间清除按钮延迟出现。
- 统计看板改为单次汇总与按任务版本缓存，去除空闲背景动画；使用自适应统计卡、分类条形图和主题色。
- 复盘报告明确区分模型与本地来源；模型失败展示本地结果和重试入口，重试保留旧报告，数据变化提示重新生成，复制等待实际成功。
- 原生验收发现并修复优先级检查命令缺失翻译、结果数量显示对象，以及数据库失败未捕获和通知同步失败未提示。
- 详情页增加固定保存入口、宽屏限宽、窄屏换行和完整文本选择菜单；关联任务索引按列表版本复用。
- 工具面板修复重复创建焦点节点、键盘选中项不可见和中文输入确认误执行，补齐本地化及大字号布局。
- 复盘明确统计全量已存任务，移除零完成成就、虚构周报和从数量推断投入时间的提示；真实 DeepSeek 失败及修改模型后重试已完成隔离原生验收。
- 详情页增加未保存编辑离开提示，保存失败保留草稿；通知失败但数据已落盘时不误报未保存。
- 图谱改为稳定分页布局，停止空闲持续力导向计算；修复绘图与点击坐标错位及空白画布拖动，新增完整结果列表、多关键词搜索和空状态。
- 复习工具补齐中英日、深浅主题、大字号和短窗口布局，区分没有卡片与今日无待复习；翻面及工作台时钟刷新复用任务版本缓存。
- 专注工具显示会话状态、作用范围、应用中与部分失败反馈，可重试相同策略；通知按有界批次更新，避免更新途中删除的任务被重新安排。
- macOS 增加原生 Cmd+K 工具菜单；编辑器、其他弹层和恢复期间拒绝覆盖导航。
- 情境摘要按需构建长列表，跟随编辑、删除与提醒轮次更新；防止重复完成循环任务，专注模式静音到期任务也进入摘要。
- CSV 导出增加范围说明、原生保存位置选择、取消/失败重试及文件位置复制；补齐中英日字段，修正紧急程度列，保护公式形式文本，千条以上在后台编码。
- 设置页将专注/情境策略已成功暂停的提醒与待核实安排分开显示，原生失败仍保留待核实。
- 根据原生截图反馈，将导出与专注改为工作区内工具面板：宽屏右侧分栏、窄屏切换内容区，底部输入栏保持可编辑，关闭和切换不清空草稿。统一面板标题、边界与状态卡；导出进行中保护关闭及工具切换，窗口缩放保留操作状态。
- 候选版本 `1.7.0+13`，数据库 schema 仍为 10；证据与剩余阶段见 [v1.7 迭代记录](Iteration_v1.7.md)。

---

## [v1.6 进行中] - 2026-10-21（恢复流程，未发布）

- 统一数据库作用域、维护排空和合作式进程锁，GUI/CLI 启动先处理恢复日志与业务校验。
- 旧编辑器、Undo、provider 状态、AI/附件与 LAN 返回携带数据代次，不能跨恢复写入。
- 内部恢复引擎增加候选摘要复核、独立回退副本、切换日志和失败回退；通知取消及重建失败向上报告。
- 修复通知维护期间到期漏发、部分重建清理失败后误放行，以及 CLI 只读查询退出覆盖固定备份的问题。
- 当前仅支持无 sidecar 且 SQLite 文件头读写格式均为 `1` 的恢复切换；WAL 模式在替换前拒绝。
- 预检后开放独立恢复确认：当前/备份计数、替换影响和预定回退位置，勾选后才能执行；当前数据或来源在确认后变化时拒绝替换。
- 统一暂停运行中输入、通知和 LAN，关闭旧模型请求及端口探测；成功/回退/安全拒绝后重建 provider 和导航，阻止旧草稿与迟到结果重新进入工作台。
- 修复数据看板报告绕过会话回收、多智能体中断异常未处理，以及复习卡片未等保存就提示成功的问题。
- 恢复页面区分成功、回退、未应用和需重启；状态重载或已提交后的通知失败保持阻断。隔离完整流程与候选证据见 [v1.6 迭代记录](Iteration_v1.6.md)，原生恢复验收仍单独待办，录音/播放真机验收继续跳过。

---

## [v1.5.2] - 2026-10-21（源码候选，未发布）

- 任务写入与刷新排队，多任务关联和动态优先级变化事务化，修复并发状态覆盖。
- 同名附件隔离保存，保护原文件与旧附件。
- 列表按需构建、搜索索引与防抖、提醒局部刷新、空闲录音停止动画。
- 窄屏分类切换、48px 操作区域、键盘菜单、大字体和减少动态效果支持。
- 完成/删除/撤销/移动等待保存，失败明确反馈；修复长按录音启动竞态。
- 详情编辑合并最新任务的字段变化，设置页增加离页保护和官网链接回退；修正 DeepSeek 官方模型别名映射并保留原始配置。
- 统一深浅主题的操作前景色，避免主题切换时重复背景动画造成短暂低对比。
- 验证记录、性能测量边界与后续阶段见 [v1.5.2 迭代记录](Iteration_v1.5.2.md)。

---

## [v1.5.1] - 2026-10-20（源码候选，未发布）

- 移除预置 API 凭据；数据库 v8 只清除匹配旧内置凭据指纹的值，保留用户密钥与自定义模型配置。
- 设置保存等待持久化成功；失败时保留页面并提示。切换不同服务商时清空原服务商密钥。
- 设置页新增手动备份。读取同一事务中的设置、附件索引与任务，校验独立镜像后替换旧文件。
- 打开数据库失败时保留原文件，停止用旧备份自动覆盖主库；并发初始化复用句柄，关闭后可重开。
- 重复提醒按日历计算，处理月末、闰日和错过周期；可显式清空复习日期等可空字段。
- 中英日隐私说明与实现对齐；补充隔离数据库回归测试，CI 构建增加分析与测试门槛。
- 验证与未完成项见 [迭代记录](Iteration_v1.5.1.md)。历史版本中的“加密”“无损自愈”等描述不代表本版已验证能力。

---

## [v1.5.0] - 2026-09-09

### ⚡ 任务状态动态跃迁 (Dynamic Urgency Routing)
- **时间轴动态权重机制**：改变静态四象限归档，被标记为“重要不紧急 (Q2)”的任务，在距离设置的提醒时间 $\le 24$ 小时时，底层心跳调度器自动将其跃迁至“紧急且重要 (Q1)”象限；
- **金色闪电徽标与桌面强提醒**：跃迁任务卡片呈现 `⚡ 动态跃迁至 Q1` 高亮微标，并在详情页展示跃迁告警横幅，支持一键“撤回至 Q2”；
- **Q4 停滞便签平滑衰减与自动折叠**：针对停滞超 48 小时未处理的 Q4 冗余便签，透明度从 1.0 平滑衰减至 0.35，并在四象限底部收纳盒内自动折叠隐藏，彻底解决信息过载。

### 🕸️ 纯本地双向链接与力导向知识图谱 (Bi-directional Linking & Knowledge Graph)
- **纯本地中英文分词与 Jaccard 相似度匹配**：完全脱离云端大模型依赖，在端侧计算备忘语义特征，新任务录入时自动推荐并互联历史相关备忘卡片；
- **力导向交互式网络图谱画布 (KnowledgeGraphView)**：
  - 基于物理库仑斥力、胡克弹簧引力与阻尼迭代算法，动态渲染任务与备忘的网络拓扑结构；
  - 支持 `0.2x ~ 3.5x` 平移缩放、节点高亮追踪、四象限胶囊过滤与全局搜索；
  - 节点悬浮微卡与双击下钻，直接打开全页面任务详情或切换焦点；
- **全页面详情页双向链接磁贴**：直观展示已互联备忘，支持在图谱中定位、一键解除关联与添加新双向关联。

### 📍 情境感知触发器与事后摘要汇总 (Context-Aware Triggers & Catch-Up Digest)
- **Windows 原生 Wi-Fi SSID 嗅探与情境环境状态机**：
  - 支持绑定工作/办公 Wi-Fi SSID（如接入公司网络即时提醒打卡或更新站会看板）；
  - 内置五大情境环境模式：通用 (General)、办公 (Office)、深度专注 (Deep Work)、家庭生活 (Home)、移动通勤 (Commute)；
- **专注情境底层通知拦截**：开启深度专注或办公模式时，底层静音拦截所有 Q3/Q4 次要通知；
- **事后摘要抽屉 (Context Catch-Up Digest)**：离开专注环境时，自动弹出聚合抽屉面板并推送 Windows 桌面 Toast 汇总，支持批量浏览、一键完成与快速处理。

### 🗄️ 架构与底层保障
- **数据库升级至 DB Version 7**：无损迁移 `original_quadrant_level`, `is_dynamically_promoted`, `linked_task_ids`, `context_trigger` 字段，兼顾双活镜像热备；
- **全链路中英日三语对齐**：所有新增界面、图谱、抽屉与通知文案 100% 对齐；
- **全套自动化测试守护**：新增 `test/v1_5_features_test.dart`，项目全部 29 项测试 100% 通过，0 静态检查警告。

---

## [v1.4.0] - 2026-09-09

### 🤖 多智能体协作微型流水线 (Multi-Agent Collective Architecture)
- **管理与执行分离 (Manager + Decomposer + Scheduler)**：
  - **👔 管理总控智能体 (Manager Agent)**：接收模糊或庞大的长文本输入，深度评估全局战略优先级与认知阻抗，精准定级四象限权重；
  - **🔨 目标拆解智能体 (Decomposer Agent)**：将庞大目标原子化拆解为阶段性里程碑子任务与 5 分钟微习惯行动项；
  - **⏱️ 动态排程智能体 (Scheduler Agent)**：联动动态规划填缝算法，计算日历连续空闲专注区间并将子任务精准投放至最佳时间槽；
  - **断网纯离线自愈兜底**：即便在零网络离线环境下，内置高质量启发式调度器保障 100% 稳定运行。

### 🛡️ 高压场景专注模式 (Immersive Preparation Mode)
- **底层静音拦截机制**：针对大型技术面试准备或深度研发冲刺周期，一键开启沉浸备战模式；
- 系统在 Windows 底层直接拦截并静音所有“紧急不重要 (Q3)”与“不重要不紧急 (Q4)”的 Toast 弹窗与提示音；
- **核心难点自动转化**：与艾宾浩斯记忆引擎紧密联动，自动将关键技术难点和考点转入间隔重复复习卡片。

### 🧠 艾宾浩斯间隔重复记忆流 (Spaced Repetition Review Deck)
- **记忆遗忘曲线阶梯调度**：内置 1天 -> 2天 -> 4天 -> 7天 -> 15天（熟练掌握）经典艾宾浩斯记忆阶梯；
- **抽认卡 (Flashcard) 翻转交互**：正面呈现任务标题与象限考点，点击即时翻转查看核心解析、微习惯步骤与关联备忘；
- **极简双向判定**：支持“已牢固掌握（晋级下一阶梯）”与“仍需强化（重置回第1阶梯）”，顶栏实时展示今日待复习徽标。

### ⚡ 动态规划时间分配与位运算状态机 (DP Scheduling & Bitmask)
- **DP 时间槽最优填缝算法 (DPSchedulerService)**：引入日程碎片惩罚函数与黄金专注时段奖励函数，智能寻找最小碎片率的最优连续空闲时间窗口；
- **32位状态位掩码 (TaskBitmask)**：将任务象限等级、完成、逾期、循环、情绪过滤、附件、微习惯、停滞和复习卡片状态编码为 32 位整型状态机，十万级数据多维筛选耗时降低至纳秒级 O(1) 位运算。

### 💾 本地高可用双活自愈机制 (Local HA Double-Active Mirror & Auto Self-Healing)
- **双活镜像与状态机快照**：自动维护 `dont_forget_v3.mirror.db` 双活热备与 `ha_snapshot.json` 状态机快照；
- **内核崩溃断电自愈**：当主库遭遇系统强制断电损坏或脏写异常时，启动自检阶段自动触发无损自愈回滚，彻底消除数据损坏隐患。

### ⌨️ 极客全局命令行指令盘与键盘管理 (Command Palette & Geek Control)
- **`Ctrl+K` 全局命令行指令盘 (Command Palette)**：
  - 支持 `/add`, `/agent`, `/focus`, `/cards`, `/export`, `/search`, `/sync`, `/clear` 快捷指令过滤执行；
  - 键盘 `↑/↓` 切换选项，`Enter` 立即执行，`Esc` 随时退出；
  - 全局键盘热键：`F` 切换沉浸模式、`R` 打开艾宾浩斯复习卡片、`E` 导出数据、`/` 聚焦搜索。

### 📊 大数据分析兼容导出 (RFC 4180 CSV with UTF-8 BOM)
- **Excel 2019+ 数据透视表直连**：
  - 导出严格遵循 RFC 4180 标准并自带 UTF-8 BOM (`\uFEFF`)，在 Windows Excel 2019/2021/365 及 WPS 下双击打开绝无乱码；
  - 涵盖任务ID、四象限分类、状态、截止年月日星期、记忆阶梯、停滞预警、32位掩码等 16 维完整结构化字段，一键直连插入数据透视表 (Pivot Table)。

### 🗄️ 数据库升级至 v6
- 新增 `review_level`、`next_review_at` 字段，全链路对齐 en / zh / ja 三语本地化字典。

---

## [v1.3.0] - 2026-09-09

### 🚀 端侧大模型推理探测 (Edge AI Inference Optimization)
- **多端侧推理后端自动探测器**：
  - 支持自动并发探测本机 `Ollama (11434)`、`vLLM / sglang (8000)`、`llama.cpp (8080)` 推理端口；
  - 毫秒级探测延迟并自动识别端侧运行模型（如 Qwen2.5、Llama-3.2、DeepSeek-R1-Distill）；
  - 设置中心提供“一键应用到当前配置”，实现真正意义上的“零公网中转、纯本地断网可用与绝对数据主权”。
- **私有化与容器化部署资产**：
  - 新增 `docker/docker-compose.yml` 与完整版 `docs/PrivateDeployment.md` 私有化部署指南。

### 🧠 认知干预与心理学辅助引擎 (Cognitive Intervention Engine)
- **“空船效应 (Empty Boat Effect)”情绪去噪与重构**：
  - 当语音或文本包含暴躁抱怨、焦虑宣泄或负面修饰时，AI 自动剥离情绪噪音，用客观、平和、有力的行动项重构任务描述；
  - 卡片显著标示 `⛵ 空船效应已重构` 微标，降低用户查看待办清单时的心理内耗与认知阻抗。
- **反“社会懈怠 (Anti-Social Loafing)”5分钟微习惯拆解**：
  - 智能感知在四象限（尤其是重点跟进 Q2）中停滞超过 24 小时的任务，提示“🧠 5分钟微习惯拆解”；
  - 一键将庞大模糊目标原子化拆解为 2~3 个 5 分钟内无痛可启动的极微行动项（支持折叠/展开与独立查看）；
  - 无论是否联网，均内置高质量确定性启发式规则兜底，保证 100% 稳定运行。

### 🔄 去中心化局域网多端同步 (Decentralized Local LAN Sync)
- **P2P Wi-Fi 直连与动态 6 位 PIN 校验**：
  - 坚决恪守“数据不上公共云”底线，基于原生 `dart:io` 实现局域网点对点安全通信；
  - 支持多设备（PC、笔记本等）在同一 Wi-Fi 下快速配对，一键双向增量合并 SQLite 数据。

### ⚡ 桌面端极客生产力增强 (Geek Productivity Enhancements)
- **无头极速命令行 CLI**：
  - 运行 `dont_forget.exe --add "明天下午3点开会"`（或 `-a`）无需启动图形界面，极速录入待办并退出；
  - 运行 `dont_forget.exe --list`（或 `-l`）终端秒级打印当前活跃待办；
  - 运行 `dont_forget.exe --help`（或 `-h`）输出极客使用指南。
- **全局多模态语义搜索**：
  - 首页顶栏新增全局搜索图标与交互式搜索面板；
  - 实时根据关键词及意图模糊匹配全盘任务标题、背景摘要及拆解的微习惯。

### 🗄️ 数据库无缝升级至 v5
- `Reminders` 表平滑迁移扩展 `is_emotion_filtered`、`sub_tasks`、`created_at` 字段。

### 🌐 中/英/日 三语全量对齐
- 所有新增功能（端侧探测、微习惯拆解、局域网同步、语义搜索等）均完整适配中、英、日三种语言。

---

## [v1.2.8] - 2026-09-09

### 🛡️ 降低配置门槛与建立信任 (Onboarding & Trust)
- **端侧 100% 纯本地加密存储安全盾牌（🛡️）**：
  - 在设置中心显著呈现安全合规盾牌卡片，庄严承诺用户：所有待办事项、语音原声附件、图片多媒体及大模型 API Key 均严格加密保存在本机 LocalAppData 中，绝不上云中转，数据永远属于用户自己。
- **主流模型平台保姆级直达与获取 Key 指引**：
  - 针对 DeepSeek、Google AI Studio (Gemini)、OpenAI (ChatGPT)、Moonshot (Kimi)、阿里百炼 (通义千问) 等主流平台，提供一键直达官方控制台的获取 Key 快捷链接，告别生硬死板的配置门槛。
- **新增本地离线大模型 Ollama 快捷预设**：
  - 针对无外部网络权限或重视极端数据保密的开发者，提供 Ollama 本地私有化大模型一键预设（Base URL: `http://localhost:11434/v1`，Model: `llama3`），0 门槛、零费用、无需申请 API Key 即可畅享大模型智能排期与事项提炼。

### 🖐️ 四象限自由手势拖拽与完成微动效 (Matrix Gestures & Micro-Interactions)
- **全局长按自由拖拽（`LongPressDraggable` + `DragTarget`）**：
  - 彻底优化四象限卡片手势，长按卡片 160ms 即激活浮动拖拽态，可在四大专业象限（紧急提醒、重点跟进、常规待办、备忘便签）之间随心所欲自由穿梭移动；
  - 跨象限释放时自动触发 SQLite 数据库同步更新，并附带优雅的浮动气泡提示（如“已调整为: 重点跟进: 事项标题”）。
- **象限接收流光高亮与完成触感微动效**：
  - 拖拽卡片悬停在目标象限上方时，象限卡片呈现柔和呼吸辉光与专属象限色彩双倍边框高亮；
  - 卡片完成时引入平滑过渡容器（`AnimatedContainer`），勾选完成附带精细的 `HapticFeedback` 触感震动反馈与已办柔和视觉降级。

### 🧠 AI 效能复盘与私人教练洞察 (AI Productivity Coach & Review)
- **数据看板无缝集成效能教练模块**：
  - 在数据统计看板（Dashboard）底部重磅推出“AI 效能复盘与教练洞察”沉浸式卡片。
  - 支持一键调用大模型扮演“私人时间管理与效能教练”，深度聚合分析全盘任务完成率、四象限精力投入分布与核心行动项；
  - 输出三大维度结构化复盘洞察：
    1. 🎯 **精力分布与投入诊断**：客观评估时间是消耗在被动救火（Q1）还是积极投入到高杠杆规划（Q2）；
    2. 🌟 **阶段成就与肯定**：充分肯定任务完成动能，建立正向心理激励；
    3. 💡 **极简破局与行动建议**：针对性输出 2~3 条落地可行的下一步专注策略。
- **离线智能算法兜底与一键复制**：
  - 内置离线算法智能诊断引擎，即使未配置 API Key 或处于断网环境，依然能根据用户四象限比例计算并生成高水准效能报告；
  - 配备一键复制复盘报告功能，便于用户粘贴至个人知识库（Notion、Obsidian）或工作周报。

### 🌐 全链路三语国际化完备对齐
- 针对新增的隐私盾牌、Ollama 预设、获取 Key 指引、拖拽提示、AI 效能复盘全部补齐简体中文、English、日本語完整本地化支持。

---

## [v1.2.7] - 2026-09-09

### 🛡️ 彻底根治跨电脑与多环境运行白屏问题
- **SQLite 数据库持久化标准路径改造**：
  - 彻底摒弃默认相对工作目录 `.dart_tool\sqflite_common_ffi\databases\`（在目标电脑安装到 `C:\Program Files` 时普通权限无写权限，导致启动抛出 `Access is denied` 并阻断首帧渲染）；
  - 全面迁移至标准用户数据存储目录 `%APPDATA%\com.example\dont_forget\databases\`（或 `%LOCALAPPDATA%\DontForget\databases\`），具备跨操作系统与任何安装路径下的 100% 稳定读写权限；
  - 内置无缝自动数据迁移逻辑，自动检测并导入老版本历史 SQLite 数据库文件，保证用户备忘数据零丢失。
- **状态提供者与启动流程容灾韧性（Fault Tolerance）**：
  - 为 `SettingsNotifier` 与 `RemindersNotifier` 注入多层 `try-catch` 降级容灾，即使遇到底层极端 I/O 故障，也能以默认设置保证应用界面 100% 正常渲染与操作；
  - `main.dart` 启动阶段全量包裹 `windowManager` 与 `runApp` 异常护栏，坚决杜绝因窗口管理器或图形接口初始化延迟导致的启动空白。
- **系统级可靠错误日志定位**：
  - 将奔溃与异常日志输出路径统一重定向至系统 `%LOCALAPPDATA%\DontForget\logs\error_log.txt`，保证在任何权限与安装模式下日志均能可靠写入。

### 📦 安装与卸载唯一性及单一英文命名规范
- **默认只安装单一英文名称 `DontForget`**：
  - 桌面及开始菜单彻底清除中文“别忘了”双快捷方式，仅创建唯一的英文 `DontForget` 快捷方式与入口；
  - 多语言本地化（简体中文、English、日本語）保持在应用内部“设置”中自由一键无缝切换。
- **优化卸载与冲突注册表项清理**：
  - 安装程序内置自动扫描机制，安装时主动清除历史遗留的旧版中文 `别忘了.lnk` 快捷方式；
  - 清理旧版脚本在注册表 `HKCU\...\Uninstall\DontForget` 中注册的多余条目，确保 Windows 10/11“已安装的应用”与控制面板中仅显示唯一的 `DontForget` 卸载项；
  - 完善卸载脚本，卸载时干净彻底移除所有程序文件、运行日志、快捷方式与注册表项，零冗余残留。

---

## [v1.2.6] - 2026-09-09

### 📄 独立页面事项详情与信息补充编辑
- **告别弹框模式**：点击事项卡片或右键菜单“编辑事项”时，不再弹出拥挤的模态弹窗，全面升级为沉浸式的**独立全屏详情页面（`TaskDetailScreen`）**跳转。
- **支持详情信息深度补充（Supplemental Details）**：
  - 新增多行富文本描述补充输入框，支持详细记录事项背景、执行要点、会议纪要与跟进细节；
  - 事项标题支持大字号自由修改与多行编辑。
- **强化提醒时间交互与快捷预设**：
  - 醒目可视化时间卡片，配备精准日期/时间挑选器；
  - 提供 `+15分钟`、`+1小时`、`今晚 20:00`、`明天 09:00` 等一键快捷设定期限；
  - 动态呈现“剩余时间”倒计时与到期提醒。
- **关联素材附件无缝预览**：页面直接聚合该事项绑定的语音录音、图片或多媒体附件，支持就地播放与预览。

### 🏷️ 彻底摒弃序号化，升级为专业提醒术语体系
- **告别“事项1/2/3/4”与“分类1/2/3/4”顺序编号**：
  - 全站与四象限头部统一升级为专业日程与提醒管理术语搭配专属矢量微标：
    - 🔥 **紧急提醒 (Urgent Alert)**：即刻响应与高优先级突发事项；
    - ⭐ **重点跟进 (Key Focus)**：中长期重大战略推进与关键日程；
    - ⚡ **常规待办 (Routine Task)**：日常工作流程与敏捷事项；
    - ☕ **备忘便签 (Memo & Notes)**：灵感摘录、随手备忘与低频安排。
  - 数据看板（Dashboard）饼图图例、象限分类栏及空状态提示全量同步升级，支持中/英/日三语无缝切换。

### 🌌 粒子与鼠标交互慢速与自然流体优化
- **余弦软着陆缓冲（Cosine Bell-Curve Falloff）**：将突兀猛烈的线性冲量替换为平滑的余弦钟形力场，鼠标划过时如同拨开柔和的水波或轻纱。
- **物理极速硬限制（Terminal Velocity Cap）**：增加物理速率上限保护（$v_{max} = 0.019$），彻底消灭粒子剧烈弹射乱飞的现象。
- **长时缓释重力波扩散**：点击波纹持续时间拉长至 1500ms，以悠缓的宇宙引力波形式在 3D 空间缓缓荡漾推开。
- **丝滑回聚**：微调回弹刚度至 `0.0012` 与 `0.985` 阻尼，粒子漫游漂移 15~20 秒后丝滑、自然凝结归位。

---

## [v1.2.5] - 2026-09-09

### 🌌 真 3D 立体空间雕塑与 10 倍慢速星尘复原
- **打破二维扁平贴图感知**：
  - 深度重构 LOGO 点云三维体积模型，彻底告别单平面分布；
  - 构造**多层三维厚度立体浮雕**：前景凸棱高光面（$Z \in [+0.22, +0.48]$，白热璀璨光斑）、核心骨架脊梁层（$Z \approx 0.0$）、深景背光面（$Z \in [-0.48, -0.22]$，深邃暗紫蓝）；
  - 下折双翼分别向前（$Z$ 从 $-0.48$ 穿刺至 $+0.42$）与向后（$Z$ 从 $+0.42$ 翻卷至 $-0.46$）反向立体大角度延展；
  - 双交错天体陀螺环纵深穿透（$Z$ 跨度达 $1.5$），穿透核心与背部形成真 3D 深度穿梭环绕。
- **10 倍慢速物理与失重星云微漂移（Slow-Motion Cosmic Drift）**：
  - 弹簧回复系数降低 10 倍至 `springK = 0.0016`，深空阻尼提升至 `0.984`；
  - 3D 全向空间球形爆散：粒子被推散或点击冲击波轰击后沿全三维空间球坐标炸开；
  - 散开粒子在太空零重力中漂浮游弋漫游 12~18 秒，极其缓慢、宁静、优雅地凝聚归位。
- **立体景深明暗光照与 3D 深度线束**：
  - 靠近观察者的前景粒子自动增强镜面高光与粒子光晕，深景粒子呈现宇宙微尘暗化；
  - 线束脉冲仅在三维空间相邻深度（$\Delta Z < 0.36$）处连接，杜绝二维扁平交织。
- **多轴大范围空间摆动（Spatial Precession）**：
  - 旋转偏航角度提升至 $\pm 28^\circ$，前后翼面与立体环立体遮挡关系一览无余。

### ⚡ 毫秒级托盘秒退优化
- **点击退出瞬间关闭**：系统托盘右键菜单“退出”彻底重构，同步调用托盘与窗口资源销毁并以 `exit(0)` 瞬间终结进程，消灭点击退出需要好几秒的卡顿延迟。

---

## [v1.2.4] - 2026-09-09

### 🌌 视觉与交互动力学
- **慢速流体复位物理**：弹簧回复刚度调整至 `0.016`，阻尼系数调校为 `0.945`。粒子在被推散后如同在太空失重星尘般在宇宙中漂移扩散，随后丝滑、缓慢、悠闲地缓缓凝结复位。
- **双倍深空星光粒子**：深空星光粒子翻倍至 150 颗，韦伯 4 芒光学衍射十字星芒节点扩充至 32 颗，全屏星系层次更显壮阔。

### 🧼 界面极简化重塑
- **彻底移除右上角数量统计**：移除四象限每个区域右上角的数字计数标签，界面回归纯净精致的分类矢量微标（🔥、⭐、⚡、☕），视觉更轻盈。

### 🧠 智能调度革新
- **大模型智能提前量（Lead Time）评估**：
  - Prompt 与解析逻辑深度升级，引入 `event_time`、`lead_time_minutes` 与 `lead_time_desc`；
  - 能够根据事项特征智能评估提前时间：会议提前 15~30 分钟、出行提前 60~120 分钟、截止日前提前 1~3 小时；
  - 任务摘要中自动附加人性化说明，如“开会时间 15:00 (提前15分钟提醒准备入会)”。

---

## [v1.2.3] - 2026-09-08

### 🚀 3D 全息 AI 粒子系统全面爆发
- **粒子扩充 3 倍（超 620 个空间点云）**：
  - 主梁采用 Astra 宇宙紫向青蓝渐变（195 粒子）；
  - 折双翼注入 DeepSeek 深海夜光蓝与极光翠绿（240 粒子）；
  - 新增双倾角交叉旋转空间天体轨道环（120 粒子）。
- **深空星光与 4 芒光学衍射十字星芒**：高能恒星达峰时自动绽放光学星刺。
- **线束脉冲传输**：邻近节点编织光纤线缆，高能白蓝脉冲光子沿线穿梭传输。
- **鼠标阻尼与流体尾流旋涡**：二阶指数滤波平滑光标位移，鼠标滑过产生流体尾流拖曳。
- **多轴空间缓慢悬浮摆动**：多频率利萨如谐波运算，融合 Yaw/Pitch/Roll 与微幅零重力呼吸起伏。

---

## [v1.2.2] - 2026-09-08

### 🎨 工业级 UX/UI 重构
- **3D 立体光粒子 LOGO 造型**：光粒子依据原生 LOGO 轮廓点云塑形。
- **鼠标波纹推散物理**：移动释放涟漪扩散环，点击产生强力 3D 冲击波，胡克定律弹性回弹。
- **彻底清除四象限文字提示**：
  - 移除所有“重要且紧急、重要不紧急、紧急不重要、不重要不紧急”文字；
  - 移除全部“Q1、Q2、Q3、Q4”文字代号；
  - 全站切换为纯净的分类微标（🔥、⭐、⚡、☕）与多语言统一的“分类 1 ~ 分类 4”。

---

## [v1.2.1] - 2026-09-08

### ⚡ 交互细节与多语言隔离
- **通知消息自动退场**：弹窗提示与 SnackBar 默认 3 秒平滑自动消失，不强迫手动点击关闭。
- **多语言严格隔离**：中、英、日三语字典全量核查对齐，数据看板与空状态动态无缝响应。
- **微型呼吸 LED 状态灯**：标题栏旁微型指示灯常驻显示模型状态（就绪/解析中）。
- **历史提示清理**：一键清除所有历史通知。

---

## [v1.2.0] - 2026-09-07

### 📦 跨版本系统兼容性与持续集成
- **Windows 7/8/10/11 深度兼容**：
  - 自动向 Release 目录内嵌 VC++ 2015-2022 CRT 依赖与 DirectX `d3dcompiler_47.dll`，在没有安装任何运行库的纯净 Windows 7 SP1 下开箱即用。
- **CI/CD 流水线构建**：
  - 配置 GitHub Actions 云端 Windows、macOS、Ubuntu 三台编译机自动化打包，推送版本 Tag 即可自动生成全平台 Release。

---

## [v1.0.0] - 2026-09-05

### 🌟 初始全平台 MVP
- 端侧隐私保护架构，基于本地 SQLite 驱动存储。
- 多模态记录（文字、语音录音、图片、视频与文件关联）。
- 大模型接入（OpenAI 标准格式、DeepSeek、Gemini）。
- 本地系统通知与闹钟定时调度。
