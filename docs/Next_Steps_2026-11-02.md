# 后续阶段与任务（2026-11-02）

## 当前执行顺序（2026-12-29）

### 12 月 29 日 · 独立主线迭代 · 本地推理模型探测（不替换阶段 53 的已验制品）

- **源码**　基于 `76008e3`：本地模型探测只推荐 Ollama、vLLM / SGLang 或 llama.cpp 的模型清单中首个非空字符串 ID；跳过无效项。清单为空时显示「可连接，未发现模型」，不可一键应用；无法获取兼容清单时另行提示。设置页防护不写入虚构模型名，保留人工填写路径及中／英／日文案，不把探测清单成功等同于实际推理成功。
- **自动化**　独立 Windows 源码检出；旧行为 4 项回归分别复现，修复后 50 项相关测试全部通过（新增 [本地模型探测测试](../test/local_endpoint_prober_test.dart)，补充设置页探测前后草稿状态）；全量 Flutter **2,853 通过、20 跳过、0 失败**，静态分析 **0 问题**；Python 工具门禁 **197 项，191 通过、6 跳过、0 失败**。本地使用隔离 Flutter `3.47.2` / Dart `3.13.2`，原 Windows SDK 缓存缺少 Windows Dart；未修改共享 SDK。离线依赖解析有 SDK 内部包差异，仅用于本地验证，提交保留原 `pubspec.lock`，CI 仍须用固定 `3.44.9` 严格锁文件复核。
- **安装包与实机**　仅源码优化，未提高版本、未构建或安装本次修复的发行包、未调用真实推理模型；阶段 53 的 CI #341（`1bfb8f5`）及 Windows 回执只证明原候选，不证明新提交。新提交的多平台 CI、制品与适用实机验收待独立核对；正式发布／生产部署另行确认。阶段 53 原有 Pixel 同签名覆盖及 Windows 真实提醒触发待办保持不变。

### 12 月 27 日 · 阶段 53 · 主线候选 `1.8.32+125`（提交 `1bfb8f5`，五平台 CI 7/7 通过 + Windows 双轮运行中覆盖已验，待 Pixel 实机验收与正式发版）

- **源码**　主线提交 `1bfb8f5`（在 `154f464` 基础上纳入 12 月 24 日 Windows 存储显式选择／失败关闭与多 `@项目` 检索修复 `dcedb9f` 及口语模糊时刻拦截 `061aea3`，[发行说明](Release_Notes_v1.8.32.md)，保持 SQLite `schema 17`、回滚日志 `[1, 1]`、`pubspec.lock`、DPAPI／Keystore 凭据格式不变，中／英／日三语对齐）：
  - **崩溃日志隐私脱敏与发布态界面容错边界**：新增 [crash_log_sanitizer.dart](../lib/services/crash_log_sanitizer.dart)，[main.dart](../lib/main.dart) 全部异常日志落盘前自动脱敏 `Bearer`/`Basic` 令牌、`sk-`/`AIza` 密钥、URL 凭据与查询参数及 Windows/macOS/Linux 用户目录名，限制堆栈 20 行并引入滑动窗口限频（60 秒 20 条）；Release 模式注册中／英／日三语 `ErrorWidget` 降级卡片避免灰块与错误泄漏；同步 CLI 帮助版本至 `v1.8.32`。
  - **Windows 关机优雅落盘、多显示器工作区适配、单实例唤起与便携隔离**：[flutter_window.cpp](../windows/runner/flutter_window.cpp) 保留 Restart Manager（`ENDSESSION_CLOSEAPP` → `onUpgradeExit`），新增常规 Windows 关机／注销 `WM_ENDSESSION` → `onSessionEnd` 联动 [app.dart](../lib/app.dart) 触发草稿与 SQLite 优雅关闭，并新增 `getDisplayWorkAreas`（`EnumDisplayMonitors` + `GetMonitorInfoW`）；[desktop_window_service.dart](../lib/services/desktop_window_service.dart) 优先采用原生工作区（主屏排首位，支持负坐标副屏、按标题栏所在屏幕尺寸夹紧及避让顶部任务栏）；[win32_window.cpp](../windows/runner/win32_window.cpp) 初始建窗按工作区夹紧；[main.cpp](../windows/runner/main.cpp) 二次唤起调用 `AllowSetForegroundWindow` 并以 3 秒 `SendMessageTimeoutW` 替代阻塞式 `SendMessageW`，便携模式（`portable_data`／`DONTFORGET_PORTABLE=1`）不覆盖已装版的 `HKCU` `dontforget://` 协议注册；[desktop_shutdown.dart](../lib/services/desktop_shutdown.dart) 为退出各阶段增加 4 秒超时上限；[windows_toast.dart](../lib/services/windows_toast.dart) 过滤 XML 1.0 非法控制字符并优先经 `%SystemRoot%` 绝对路径调用 `powershell.exe`；[home_screen.dart](../lib/ui/screens/home_screen.dart) 补齐切回前台与点击顶栏空白后 `_shortcutFocus` 自动恢复。
  - **AI 稳定性、协议兼容与跨平台文件卫生**：[local_endpoint_prober.dart](../lib/services/ai/local_endpoint_prober.dart) 改为并发探测 Ollama/vLLM/llama.cpp；[openai_chat_client.dart](../lib/services/ai/openai_chat_client.dart) 兼容结构化 `message.content` 分段数组；[priority_router.dart](../lib/services/ai/priority_router.dart) 与 [llm_service.dart](../lib/services/llm_service.dart) 新增 HTTP `402`（`quotaExceeded`）分类及单模型瞬时故障（`429`/`502`/`503`/`504`/断连）有界重试（上限遵守 `Retry-After` 且可取消）；[llm_error_formatter.dart](../lib/services/ai/llm_error_formatter.dart) 对单一明确根因的 `AiRouteFailure` 呈现精准三语提示；[local_media_store.dart](../lib/services/local_media_store.dart) 与 [lan_sync_service.dart](../lib/services/lan_sync_service.dart) 净化 Windows 非法字符（`<>:"|?*`）、尾随空格／句点及保留设备名（`CON`/`NUL`/`COM1` 等）；[storage_hygiene_service.dart](../lib/services/storage_hygiene_service.dart) 保守回收过期写入探针与偏好临时文件。
- **自动化**　固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁（`C:\Python310\python.exe` + `tzdata`，新增 2 项原生 C++ 契约测试）**197 项运行，191 通过、6 跳过、0 失败**；全量 Flutter 回归 **`2,849` 通过、`20` 跳过、`0` 失败**（新增 [test/v1_8_32_stability_and_compat_test.dart](../test/v1_8_32_stability_and_compat_test.dart) 与 [test/v1_8_32_focus_and_parser_test.dart](../test/v1_8_32_focus_and_parser_test.dart)）。[主线 CI 52116069904](https://github.com/yarnway/dontforget/actions/runs/52116069904)（`1bfb8f5`）**7/7 全部通过**（注：attempt 1 Ubuntu 通过、Windows 遇 1 项既有 `medication_calendar_widgets_test` 在 VM 负载下 `pumpAndSettle` 偶发超时且本地 16/16 全过；attempt 2 Windows 质量与 Windows/Android/Linux/macOS 四平台通过、iOS 在 `macos-15` 队列超时取消；attempt 3 单独重试 iOS 一次通过）。
- **安装包（本地与五平台 CI 8 份候选包均已独立下载核验）**　本地 Windows 双包与 CI 五平台全部 8 份候选制品均通过 `verify_artifacts.py` 逐包校验（Android 三包匹配固定发行证书 `3db49656...`，`aapt2` 证实两份 APK 均保留 `drawable/ic_stat_dontforget`；macOS 通用 `arm64`/`x86_64`；iOS 主应用及 `ReminderActivity.appex`/`ShareExtension.appex` 均为 `1.8.32 (125)`）：Windows CI 安装器 `13,525,647 B`、便携包 `15,912,991 B`；Android ARM64 APK `10,690,147 B`、通用 APK `29,618,054 B`、AAB `63,436,247 B`；Linux tar.gz `12,821,149 B`；macOS ZIP `25,690,348 B`；iOS IPA `11,050,160 B`。[制品核验回执](benchmarks/github-candidate-125-2026-12-27.json)
- **实机（Windows 本地与 CI 候选运行中覆盖均已通过；Pixel 8 Pro 未连接）**
  - **Windows 本地运行中覆盖升级（`1.8.31+124 PID 27748 → 本地 1.8.32+125 PID 34636`）**：升级前在 `%LOCALAPPDATA%\DontForgetRecovery\upgrade-125-local-2026-12-27` 完成受限 ACL 备份与在线 SQLite／DPAPI 校验；可见运行态下常规静默升级（零强杀），Inno 日志证实 `Local\DontForget.GracefulUpgradeExit` 触发后 `623 ms` 优雅释放单实例互斥锁、退出码 `0`、`27/27` 载荷逐字节一致、版本 `1.8.32+125`；开始菜单普通重开正常（`PID 34636`，窗口 `DontForget` 可见）；安装后及重开后 `schema 17`、`DELETE`、`integrity_check = ok`、`freelist = 0`、`34` 事项／`10` 媒体／`1` 设置／`10` 份外置录音／`1` 份 DPAPI 凭据 100% 一致、`0` 报错日志；实机验证点击顶栏空白非可聚焦区域后直接按左 `Ctrl+F` 即展开并聚焦搜索栏、`Esc` 恢复工作区；验证便携包在含 `#/%/中文/空格` 目录＋精简 `System32` `PATH` 下 CLI `--help` 正常且不覆盖已装版 `HKCU` 协议注册。[Windows 125 本地覆盖回执](benchmarks/windows-upgrade-125-local-2026-12-27.json)
  - **Windows CI 候选运行中覆盖升级（可见运行态 `PID 17356 → CI 1.8.32+125 PID 32248`）**：升级前在 `%LOCALAPPDATA%\DontForgetRecovery\upgrade-125-ci-2026-12-27` 完成受限 ACL 备份；经 Windows Shell 启动并在主窗可见运行态（`HWND 3606254`、`PID 17356`）下静默覆盖 CI 安装器（零强杀），Inno 日志证实 `416 ms` 优雅释放单实例互斥锁、退出码 `0`、`27/27` 文件逐字节匹配 CI 便携包、经开始菜单 Shell 重开（`PID 32248`，可见主窗持续存活），安装后及重开后 `34/10/1` 业务记录、`10` 份外置录音、`1` 份 DPAPI 凭据、`schema 17` 与 `integrity_check = ok` 100% 一致、`0` 报错日志。[Windows 125 CI 覆盖回执](benchmarks/windows-upgrade-125-ci-2026-12-27.json)
  - **Windows CI 便携兼容性、`WM_ENDSESSION` 关机落盘、存储保护页与单实例唤起实测（2026-12-28，完全隔离在 `%TEMP%` 执行、零触碰真实 `%APPDATA%`）**：基于 CI `DontForget_Windows_Portable_v1.8.32.zip`（`b11082d3...`）实测通过：① PE 头 `dont_forget.exe` 与 `sqlite3.dll` 均为 `OS=6.0`、内嵌清单含 `PerMonitorV2` 与 `longPathAware`、`MaterialIcons-Regular.otf` `32,976 B`；② 在含 `#100% 中文` 特殊目录、小写盘符、`Zone.Identifier=3` 网络下载标记及精简 `System32` `PATH` 下连续两次冷启动，经真实 Win32 `WM_QUERYENDSESSION`（返回 `TRUE`）+ `WM_ENDSESSION(TRUE, 0)` 验证新增 `onSessionEnd` 在 **`281 ms`／`282 ms`** 内优雅退出（退出码 `0`），同时落盘 `dont_forget_v3.db`（`schema 17`、`DELETE`、`integrity_check = ok`）、`dont_forget_v3.mirror.db`（`schema 17`、`ok`）与 `ha_snapshot.json`，隔离 `%LOCALAPPDATA%` `0` 孤立副文件，且便携模式完整保留已装版 `HKCU\Software\Classes\dontforget` 协议注册未覆盖；③ 在隔离便携库植入 `recovery.pending.json` 后正常展示 `StorageUnavailableScreen`（`诊断码 / Diagnostic code: RECOVERY_RESTARTREQUIRED`），`portable_data\logs\error_log.txt` 仅记录脱敏诊断码且 `0` 用户名／路径泄漏；④ 窗口隐藏模拟托盘态后二次启动仅 `94 ms` 即以退出码 `0` 唤回原主窗并恢复可见；⑤ 实测结束后重开本机已装 CI `1.8.32+125`（`PID 32184`）并复核真实数据 `34/10/1` 与 DPAPI 凭据 100% 未受影响。[Windows 125 CI 兼容与稳定性回执](benchmarks/windows-compat-125-ci-2026-12-28.json)
- **剩余待执行阶段与具体任务**　① 连接 Pixel 8 Pro 后安装已核验的 CI 固定签名 ARM64 包（`DontForget_Android_arm64_v1.8.32.apk`，SHA-256 `b73d5133...`）执行 `1.8.31 (124) → 1.8.32 (125)` 同签名覆盖升级、`DFBK2` 前后明文保全比对与真机交互抽验；② Pixel 验收通过后（或经用户确认直接发版后）基于 Run `52116069904` 触发 `publish_platform_release.yml` 正式发布 `v1.8.32`、独立读回全部 20 个附件、刷新 `README.md` 下载入口并复验公开 Windows 正式包运行中覆盖升级；③ 如需在无既有数据库的受限只读 `%APPDATA%` 独立虚拟机上进一步复验「改用便携目录启动」按钮交互，可按需安排（存储保护页与脱敏日志及 `canOfferWindowsPortableFallback` 单元测试均已验证）；④ 按既有约定，iPhone 与 macOS 不执行实机测试（仅维持 CI 构建与结构校验），原生 Windows 7 如需支持需另立 Flutter 3.22 以下独立分支。

### 12 月 24 日 · 阶段 48 · 源码审查修复（主线 `dcedb9f`，已纳入 `1.8.32+125` 候选）

- **源码**　① Windows 不再自动创建 `<exe>\portable_data`：此前全部系统目录不可写时会静默建立该目录，崩溃日志在 `%LOCALAPPDATA%` 写入失败时也会建立它，下次启动即自动切入空的便携库，表现为“数据丢失”。现在仅在目录已存在时使用，否则仍由存储保护页显式确认。② 已存在但无法列出的数据库目录改为失败关闭，不再改用其他位置新建空库造成数据分叉；判断目录是否已有数据时忽略残留写入探测文件。③ Windows 无可写目录时显示存储保护页，不再回退到随工作目录变化的 sqflite 默认路径。④ 搜索 `@项目` 会检查所有出现位置，`mail@team @team` 能命中独立的 `@team`。此前审查已修复的局域网 PIN 限速、请求体上限、开发目录保留来源识别均已在主线。
- **自动化**　固定 Flutter `3.44.9`，变更文件 `flutter analyze` 0 问题；搜索、v1.8.31 产品兼容、旧目录迁移、内容清理、局域网同步共 108 项通过、0 失败（新增 [test/task_search_mention_test.dart](../test/task_search_mention_test.dart)）。全量回归与 CI 待下次发版执行。
- **安装包／实机**　本次未构建安装包、未执行 Windows 覆盖安装或真机验收；随下一版本按 AGENTS.md 门禁完成。
- **剩余待执行阶段与具体任务**　① 工作区内另有未提交的 v1.8.32 候选改动（快捷键焦点恢复、版本号、发行说明与测试），需由其作者完成并提交；② 下一版发版前执行全量回归、CI、四平台包核对、Windows 运行中覆盖升级与 Android 同签名升级；③ 存储目录失败关闭路径需在受限 `%APPDATA%` 的 Windows 10 环境实测存储保护页与显式便携切换。

### 12 月 22 日 · 阶段 52 · [v1.8.31（build 124）](https://github.com/yarnway/dontforget/releases/tag/v1.8.31) 已正式发布并设为 Latest

- **源码**　主线提交 `2e34f1b`。[发行说明](Release_Notes_v1.8.31.md) · 已刷新 [README.md](../README.md) 下载链接。保持 SQLite `schema 17`、回滚日志 `[1, 1]`、`pubspec.lock`、DPAPI／Keystore 凭据格式不变，中／英／日三语对齐：
  - **Windows 10 便携版启动修复与跨系统兼容性加固：**① `windows/runner/main.cpp` 在 `wWinMain` 首行调用 `PinBundledNativeLibraries()`（动态缓冲 `GetExecutablePath()` 突破 `MAX_PATH` 260 字符截断，`SetDllDirectoryW(exe_dir)` 并以完整绝对路径预加载内置 64 位 `sqlite3.dll`，阻断 Windows 10 第三方输入法或外壳钩子 DLL 预注入同名旧版 `sqlite3.dll` 引发的 Dart FFI 符号失败），`SetCurrentProcessExplicitAppUserModelID` 改为动态 `GetProcAddress`；② `windows/runner/win32_window.cpp` 为暗色标题栏补充 `DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1 (19)` 回退以兼容 Windows 10 1809–1909；③ `windows/runner/runner.exe.manifest` 补齐 `<dpiAware>true/pm</dpiAware>`、`<dpiAwareness>PerMonitorV2, PerMonitor</dpiAwareness>` 与 `<longPathAware>true</longPathAware>`；④ `StorageDirectoryLease`／`NotificationJournal`／`NotificationEpochStore`／`DatabaseRecovery`／`DatabaseLocationMigrator` 统一规范化 Windows `\\?\`、`\\?\UNC\`、盘符大小写及虚拟盘（RAMDisk）`resolveSymbolicLinks` 异常，同时继续拦截叶节点与祖先符号链接／Junction，并保护 `Directory.current.path` 异常；⑤ `DatabaseHelper` 防御超长路径下 `PathProviderWindows` 截断、探测空漫游目录可写性、去重 `candidateLegacyDirs` 防止回退自迁移冲突，并支持 `portable_data`（或 `DONTFORGET_PORTABLE=1`）便携独立存储；⑥ `StorageUnavailableScreen` 与 `main.dart` 新增脱敏错误码显示、Release 模式脱敏日志落盘（`error_log.txt`）及免安装可写目录下保留 `%APPDATA%` 原恢复证据的「改用便携目录启动」显式恢复入口。
  - **产品功能迭代：**① 输入栏在 `#标签` 基础上新增内联 `@项目` 与 `!1`～`!4`（含全角 `！1`～`！4`）优先级离线识别，且在移动端竖屏软键盘展开态下独立展示实时元数据预览条；② 搜索索引新增 `@项目`（自动忽略邮箱域名如 `support@domain.com`）与 `!1`～`!4` 语法，任务卡片、四象限／看板、搜索面板及只读阅读页的 `@项目` 与 `#标签` 徽标全部支持一键点击联动筛选；③ 任务编辑页在已有缓存数据时自动提供高频项目与标签建议胶囊一键点选；④ 「批量顺延」扩展至今日「紧急」「已置顶」「已逾期」及「错过提醒」视图，新增「30分钟后」与「自选时间」，并修复 320px @ 2.0x 大字号窄屏弹窗排版；⑤ 数据看板新增单遍聚合的「排期脉搏与分类洞察」（已逾期／今日到期／近 7 天／待排期及高频项目与标签一键下钻）。
- **自动化**　固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁（`C:\Python310\python.exe` + `tzdata`）**195 项运行，189 通过、6 跳过、0 失败**；全量 Flutter 回归 **`2,814` 既有 + `13` 新增 = `2,827` 通过、`20` 跳过、`0` 失败**（[test/v1_8_31_product_and_compat_test.dart](../test/v1_8_31_product_and_compat_test.dart)）。[主线 CI 50847486860](https://github.com/yarnway/dontforget/actions/runs/50847486860) 7/7 全部通过（注：首次运行 `Windows analyze and test` 仅 1 项既有备份导出测试遇并发磁盘竞争偶发超时，重试 `run_attempt = 2` 后 Ubuntu/Windows 质量检查与五平台构建全部通过）；[制品核验](benchmarks/github-candidate-124-2026-12-21.json)。`aapt2` 确认两份 Android APK 均保留 `drawable/ic_stat_dontforget`（`0x7f06001e`）。本地、CI 与公开正式版 `DontForget_Windows_Portable_v1.8.31.zip` 均通过 5 场景 Windows 10 便携兼容性烟雾矩阵（嵌入清单 DPI/LongPath、精简 `System32` PATH + 含 `#`/`%`/中文/空格目录连续两次冷启动、小写盘符、`Zone.Identifier=3` 网络下载标记、`portable_data` 隔离且不触碰 `%LOCALAPPDATA%` 孤立副文件）。
- **安装包**　[发布工作流 50949219165](https://github.com/yarnway/dontforget/actions/runs/50949219165) 成功。全部 20 个附件（四平台七包 + 清单／报告／`SHA256SUMS.txt`／`release-provenance.json`）已独立下载核对标签、正文、来源、大小与 SHA-256。[发布读回](benchmarks/github-release-v1.8.31-2026-12-21.json)。**Windows 系统兼容性边界如实记录：** `dont_forget.exe` 与内置 `sqlite3.dll` 自身 PE 头为 `OS=6.0` 且高版本 Win32 API 均经动态加载，原生兼容 Windows 11 与 Windows 10 全系（1809–22H2+）；但项目固定的上游引擎 Flutter `3.44.9`（`flutter_windows.dll`）与打包器 Inno Setup `6.7.3` PE 最低系统头为 `OS=10.0` 并依赖 `api-ms-win-core-path-l1-1-0.dll`／`WaitOnAddress` 等 Win8+ 系统符号，因此在原生未打扩展内核补丁的 Windows 7 上无法由 Flutter 3.44.9 引擎直接加载（不可虚报为 Windows 7 原生通过）。
- **实机（仅 Windows 与 Android，iPhone／macOS 按用户要求不做实机测试）**
  - **Windows 升级验收**：本地 `123 → 124`（`PID 9488 → 23544`，[本地覆盖](benchmarks/windows-upgrade-124-local-2026-12-21.json)）、可见运行态 `124 → CI 124`（`PID 23544 → 1780`，[CI 覆盖](benchmarks/windows-upgrade-124-ci-2026-12-21.json)）及可见运行态 `CI 124 → 公开正式包 124`（`PID 1780 → 27748`，[正式包覆盖](benchmarks/windows-upgrade-124-release-2026-12-21.json)）均在最新受限 ACL 备份后零强杀优雅退出并校验 `27/27` 载荷、`schema 17`、`[1, 1]`、`34/10/1` 业务记录、10 份外置录音及 1 份 DPAPI 凭据 100% 一致，开始菜单普通重开正常。
  - **阶段 47／48 Windows 快捷键与系统中文输入法复验（2026-12-22，实机可见窗 `PID 27748`）**：使用 PerMonitorV2 DPI 感知的 Win32 `SendInput` 硬件扫描码（区分左右 `VK_LCONTROL`/`VK_RCONTROL` + `KEYEVENTF_EXTENDEDKEY`）叠加本机真实中文输入法（`HKL 0x08040804`）配合逐帧物理像素截图与只读库校验完成复测（注：属 Win32 扫描码＋真实系统输入法复验，仍不同于人工物理敲击手感）：① 工作区获焦状态下，左／右 `Ctrl+F` 均正常展开并聚焦搜索栏且 `Esc` 恢复工作区焦点；② 左／右 `Ctrl+K` 均正常展开命令面板且 `Esc` 关闭；③ 单键 `1`～`4` 正常切换「今天／未来／全部／分类」视图；④ 单键 `N` 聚焦底部输入框且不泄漏 `'n'` 字符；⑤ 真实拼音组词 `ceshi` 展示光标下候选条且「发送」置灰，按 `1` 上屏「测试」保持输入焦点且**不误触发全局 `1` 快捷键**；继续输入 `renwu` 组词态按 `Enter` 仅上屏 `测试renwu` 并保留焦点、**未误提交事项**（`Reminders` 全程恒为 `34`，`0` 新增报错日志）。**同步实测发现 1 项低优先级焦点边界**：激活窗口后若仅点击顶栏空白非可聚焦区域，`FocusManager.primaryFocus` 未落入 `_shortcutFocus`，快捷键需先点击工作区任一控件（如筛选胶囊）才生效，已记入回执供后续版本微调。[阶段 47/48 Windows 复验回执](benchmarks/stage47-windows-keyboard-ime-124-2026-12-22.json)
  - **Pixel 8 Pro 升级验收**：同签名覆盖 `1.8.30 (123) → CI 1.8.31 (124)`（APK 摘要 `6bc37b3e...` 与公开正式包一致，`logcat` 0 错误）。真机 UI 树确认：关于页显示 `当前版本 1.8.31 (124)`；竖屏**软键盘展开态**下录入 `100 @p1 #t1 ！1` 时，输入框上方实时渲染独立语义预览节点 `未设提醒 · Q1 重要紧急 · @p1 · #t1`（`[282,1940][726,1981]`），随后清空草稿未落库；经「更多功能 → 数据看板」正常打开看板；实测 Android `ACTION_SEND` 系统分享入箱（识别网页链接 `在浏览器中打开` 并干净删除草稿不污染任务库）；**升级前后 `DFBK2` 加密备份已成功解密并完成明文逐行比对**：`schema 17`、30 条提醒、8 条媒体记录、1 条设置、8 份附件 SHA-256 全部一致，敏感密钥已排除，临时口令已删除。[Pixel 124 回执](benchmarks/pixel-upgrade-124-ci-2026-12-21.json)
  - **阶段 49 Windows ↔ Pixel 8 Pro 实机配对双向写同步（2026-12-22，已完整通过）**：同步前双端均完成独立备份并验证（Windows 在线 SQLite＋外置录音＋DPAPI 备份；Pixel 导出明文 `DFBK2` 备份 `dontforget-2026-12-22-101713924.dfbackup`，`30` 提醒／`8` 媒体／`8` 附件 SHA-256 通过且无敏感密钥泄漏）。开启 Pixel 局域网同步（`192.168.50.159:42888`，直连真实 Wi-Fi、无 `adb forward`，`/status` 返回 `HTTP 200`）后，在 Windows 实机「设置 → 设备与同步」界面输入对端地址与 6 位动态配对码执行双向同步：① **Pixel → Windows 写入**：`5` 条同 ID 已完成事项状态成功合并至 Windows（Windows 活动事项 `7 → 2`、已完成 `6 → 11`、回收站 `21` 不变）；② **Windows → Pixel 写入**：同步后 Pixel 导出 `DFBK2`（`dontforget-2026-12-22-102054208.dfbackup`，`schema 17`）证实新增写入 `4` 条事项（`30 → 34`）、`2` 条媒体记录（`8 → 10`）及 `2` 份二进制附件（`8 → 10`，全部 SHA-256 校验通过）；③ **收敛与非破坏性冲突保护**：双端事项 ID 集合（`34 == 34`）与媒体 ID 集合（`10 == 10`）100% 对齐，双端 `9` 处回收站状态差异通过「同步差异 (9)」横幅与 `LanSyncConflictsDialog` 非阻塞呈现，未静默覆盖任一端回收站状态；④ 同步后已关闭 Pixel 局域网服务并核验不可达，Windows `schema 17` / `integrity_check = ok` / `freelist = 0` / `1` 份 DPAPI 凭据及 Pixel Keystore / 设置摘要全部保全，双端 `0` 运行报错。[阶段 49 实机写同步回执](benchmarks/stage49-windows-pixel-sync-124-2026-12-22.json)
- **剩余待执行阶段与具体任务**　① 阶段 47／48 人工手感与低优先级焦点体验（非阻塞）：如需亲自确认实体物理键盘手感可由用户实敲复核；后续版本可顺带修复「点击顶栏空白非可聚焦区域后 `_shortcutFocus` 未获焦」的小边界。② 平台与旧系统范围约定：iPhone 与 macOS 按用户既有约定不执行实机验收（仅维持 CI 构建与包结构校验）；原生未打扩展补丁的 Windows 7 若未来确有直接运行需求，需单独规划基于旧版引擎（Flutter 3.22 以下 + Inno Setup 6.3）的独立兼容分支，主线维持固定 Flutter `3.44.9` 安全基线（原生支持 Windows 10／11）。

## 前序执行顺序（2026-12-21）

### 12 月 21 日 · 阶段 51 · [v1.8.30（build 123）](https://github.com/yarnway/dontforget/releases/tag/v1.8.30) 已正式发布并设为 Latest

- **源码**　主线提交 `8848cd9`（含先前文档提交 `2a1bc17`）。[发行说明](Release_Notes_v1.8.30.md) · 已刷新 [README.md](../README.md) 下载链接。完成：① 智能 `#标签` 离线提取与实时预览（`QuickReminderParser.extractTags` + `HomeController.processText` 写入 `TaskDetails.tags`、不改动 `sourceText`）；② 任务卡片 `#标签` 一键点击直达 `#标签` 搜索视图；③ 快捷时间菜单新增「30分钟后」「1小时后」「下周一09:00」；④ 今日「已逾期」分组（≥2 项可顺延事项）新增「批量顺延」弹窗（自动跳过用药／出发计划／暂停任务，`Wrap` 适配窄屏大字）；⑤ 逾期与 24h 内到期事项展示动态相对时长／倒计时徽标（`tabularFigures` 防抖）；⑥ 为「系统通知」总开关 `Semantics` 增加 `container: true`，彻底修复 Android TalkBack 节点合并问题。保持 SQLite `schema 17`、回滚日志 `[1, 1]`、`pubspec.lock`、凭据格式不变，中／英／日三语对齐。
- **自动化**　固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁（`C:\Python310\python.exe` + `tzdata`）**195 项运行，189 通过、6 跳过、0 失败**；全量 Flutter 回归 **`2,813` 既有 + `9` 新增 = `2,822` 通过、`20` 跳过、`0` 失败**。[主线 CI 50740872728](https://github.com/yarnway/dontforget/actions/runs/50740872728) 7/7 全部一次通过（Ubuntu/Windows 质量检查 + 五平台构建）；[制品核验](benchmarks/github-candidate-123-2026-12-21.json)。`aapt2` 确认两份 Android APK 均保留 `drawable/ic_stat_dontforget`（`0x7f06001e`）。
- **安装包**　[发布工作流 50745353047](https://github.com/yarnway/dontforget/actions/runs/50745353047) 成功。全部 20 个附件（四平台七包 + 清单／报告／`SHA256SUMS.txt`／`release-provenance.json`）已独立下载核对标签、正文、来源、大小与 SHA-256。[发布读回](benchmarks/github-release-v1.8.30-2026-12-21.json)
- **实机（仅 Windows 与 Android，iPhone／macOS 按用户要求不做实机测试）**
  - **Windows**：本地 `122 → 123`（`PID 25260 → 4556`，[本地覆盖](benchmarks/windows-upgrade-123-local-2026-12-21.json)）、可见运行态 `123 → CI 123`（`PID 4556 → 12068`，[CI 覆盖](benchmarks/windows-upgrade-123-ci-2026-12-21.json)）及可见运行态 `CI 123 → 公开正式包 123`（`PID 12068 → 9488`，[正式包覆盖](benchmarks/windows-upgrade-123-release-2026-12-21.json)）均零强杀优雅退出并校验 `27/27` 载荷、`schema 17`、`[1, 1]`、`34/10/1` 业务记录、10 份外置录音及 1 份 DPAPI 凭据 100% 一致。
  - **Pixel 8 Pro**：同签名覆盖 `1.8.29 (122) → CI 1.8.30 (123)`（APK 摘要 `ecf934f8...`，`logcat` 0 错误）。真机 UI 树确认：关于页显示 `当前版本 1.8.30 (123)`；**系统通知总开关已独立为干净的语义节点**（`Switch [801,302][936,410] '系统通知'`），直接点击该节点完成关闭并恢复开启（`'已允许'` / `'已开启，按时推送提醒'`）；快捷时间菜单 8 项预设全部就绪（含 `30分钟后`、`1小时后`、`下周一09:00`）。**升级前后 `DFBK2` 加密备份已成功解密并完成明文逐行比对**：`schema 17`、30 条提醒、8 条媒体记录、1 条设置、8 份附件二进制摘要全部一致，敏感密钥已排除，临时口令已删除。[Pixel 123 回执](benchmarks/pixel-upgrade-123-ci-2026-12-21.json)
- **剩余待执行／可选后续事项**　① 阶段 49：按需在 Windows 与 Pixel 8 Pro 间复验系统分享草稿与局域网双向同步。② 可选产品迭代：`v1.8.31` 可评估「今日紧急」与「错过提醒」页的批量顺延入口、移动端输入框 `#tag` 预览独立展示（键盘弹出时亦可感知），以及任务详情页内标签快捷编辑／跳转。③ iPhone 与 macOS 按用户要求不执行实机验收。

### 12 月 21 日 · 阶段 50 · [v1.8.29（build 122）](https://github.com/yarnway/dontforget/releases/tag/v1.8.29) 已正式发布并设为 Latest

- **源码**　主线提交 `18385e3`。[发行说明](Release_Notes_v1.8.29.md) · 已刷新 [README.md](../README.md) 下载链接。完成系统通知总开关（默认开启、一键开关、持久化至 `device-notification-policy.json` `'off'`/`'always'`）、移除「通知与提醒」页「通知自检」面板、折叠「更多状态」及精简中／英／日三语文案。
- **自动化**　[主线 CI 50721844724](https://github.com/yarnway/dontforget/actions/runs/50721844724) 7/7 全部一次通过（Ubuntu/Windows 质量检查 + 五平台构建）；[制品核验](benchmarks/github-candidate-122-2026-12-21.json)。`aapt2` 确认两份 Android APK 均保留 `drawable/ic_stat_dontforget`（`0x7f06001e`）。
- **安装包**　[发布工作流 50725484013](https://github.com/yarnway/dontforget/actions/runs/50725484013) 成功。全部 20 个附件（四平台七包 + 清单／报告／`SHA256SUMS.txt`／`release-provenance.json`）已独立下载核对标签、正文、来源、大小与 SHA-256。[发布读回](benchmarks/github-release-v1.8.29-2026-12-21.json)
- **实机（仅 Windows 与 Android，iPhone／macOS 按用户要求不做实机测试）**
  - **Windows**：本地 `121 → 122`（`PID 28844 → 29112`，[本地覆盖](benchmarks/windows-upgrade-122-local-2026-12-21.json)）、可见运行态 `122 → CI 122`（`PID 29112 → 12992`，[CI 覆盖](benchmarks/windows-upgrade-122-ci-2026-12-21.json)）及可见运行态 `CI 122 → 公开正式包 122`（`PID 12992 → 25260`，[正式包覆盖](benchmarks/windows-upgrade-122-release-2026-12-21.json)）均零强杀优雅退出并校验 `27/27` 载荷、`schema 17`、`[1, 1]`、`34/10/1` 业务记录、10 份外置录音及 1 份 DPAPI 凭据 100% 一致。
  - **Pixel 8 Pro**：同签名覆盖 `1.8.28 (121) → CI 1.8.29 (122)`（APK 摘要 `9cf48cb8...`，冷重开 `273 ms`，0 运行报错）。真机确认「通知自检」已移除、「更多状态」默认折叠、关于页显示 `当前版本 1.8.29 (122)`、开关一键关闭后显示「已关闭」与简洁静音提示且设置列表切为「已关闭」、再次点击开关滑块 `(868, 356)` 恢复「已允许 / 已开启，按时推送提醒」且设置列表切回「已开启」。前后已导出 `DFBK2` 加密备份（头信息与附件数 `8` 一致；注：辅助脚本笔误导致首次编译未通过且 `finally` 已自动销毁临时口令，前后明文逐行比对未执行，已在回执如实标注）。[Pixel 122 回执](benchmarks/pixel-upgrade-122-ci-2026-12-21.json)
- **后续可选打磨（非阻塞）**　① 关闭态下 Android TalkBack 将外层说明文字并入了 `Switch` 语义节点（可在后续版本给 `Switch.adaptive` 的 `Semantics` 增补 `container: true` 拆分独立焦点）。② 阶段 49：按需在 Windows 与 Pixel 8 Pro 间复验系统分享草稿与局域网同步；如有需要可补做一次带保留口令的 Pixel `DFBK2` 前后明文逐行比对。

### 12 月 21 日 · 前序记录 · 本地候选 1.8.29+122（通知总开关、移除通知自检与提示文案精简）

- **源码**　基于 `05484b7` 迭代至 `1.8.29+122`（保持 SQLite schema 17、回滚日志 `[1, 1]`、`pubspec.lock` 与凭据格式不变）：
  - **一键开启／关闭系统通知（默认开启）：** [device_window_preferences_store.dart](../lib/services/device_window_preferences_store.dart) 兼容扩展 `device-notification-policy.json` 支持 `'off'`；[notification_service.dart](../lib/services/notification_service.dart) 新增 `NotificationDeliveryScope.off`（关闭时取消后台原生调度并静音 Windows 桌面弹窗）；[notification_permission_policy_provider.dart](../lib/providers/notification_permission_policy_provider.dart) 新增 `userEnabled`（默认 `true`）与 `setEnabled(bool)`（开启时自动请求系统权限并在需要时跳转系统设置，关闭时零打扰且持久化至本地策略文件）。
  - **移除「通知自检」与精简页面：** [settings_screen.dart](../lib/ui/screens/settings_screen.dart) 移除 `NotificationDiagnosticsPanel`；[notification_permission_panel.dart](../lib/ui/widgets/notification_permission_panel.dart) 顶部改为清晰的系统通知总开关（含无障碍标签与窄屏自适应 `Wrap` 排版），将调度数量、系统通知计数与重新安排收进默认折叠的「更多状态」，[notification_repair_screen.dart](../lib/ui/screens/notification_repair_screen.dart) 默认展开详情便于排障。
  - **三语文案精简与状态徽章联动：** [notification_permission_prompt_strings.dart](../lib/l10n/notification_permission_prompt_strings.dart) 与 [preferences_strings.dart](../lib/l10n/preferences_strings.dart) 全面精简中／英／日提示与指引，[preferences_screen.dart](../lib/ui/screens/preferences_screen.dart) 在用户主动关闭时显示中性「已关闭」徽章。
- **自动化**　固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁（Python 3.10 + `tzdata`，含无障碍静态检查）**195 项运行，189 通过、6 跳过、0 失败**；更新并新增通知开关与简洁面板测试后，Windows 全量 Flutter 回归 **`2,805` 通过、`20` 跳过、`0` 失败**。
- **安装包**　本地已构建 Windows `1.8.29+122` 安装器（`DontForget_Setup_v1.8.29.exe`，`13,520,778 B`，SHA-256 `a3c0902cf72f8169e99557c92f7265883a3fd5013141468dbb1cc419e0a59c0e`，未签名）与便携包（`DontForget_Windows_Portable_v1.8.29.zip`，`15,900,813 B`，SHA-256 `cdbdbdc849b0e237c687e6e48dd114ccca318145d1b659f0146666c93ec45319`），`MaterialIcons-Regular.otf` 裁剪至 `32,720 B`（-98.0%）。Android／Linux／iOS／macOS 远端 CI 制品待推送构建。
- **实机（Windows 本地运行中覆盖已通过，Android 待 CI 包升级）**　在可见运行态 `1.8.28+121`（`PID 28844`）上完成最新 ACL 备份后静默覆盖升级（零强杀），Inno 日志确认 `DontForget released single-instance mutex gracefully.`、退出码 `0`、`27/27` 载荷逐字节匹配、版本 `1.8.29+122`，开始菜单重开（`PID 29112`，窗口 `DontForget`）；安装前、后及重开后 `schema 17`、日志头 `[1, 1]`、`integrity_check: ok`、34 条事项、10 条媒体、1 条设置、10 份外置录音及 1 份 DPAPI 凭据 100% 一致。[Windows 122 本地覆盖回执](benchmarks/windows-upgrade-122-local-2026-12-21.json)
- **剩余待执行阶段**　① 监控刚推送的 `1.8.29+122` 五平台 CI（`build_and_release.yml`），下载核验制品后执行 Windows CI 包运行中覆盖。② 在 Pixel 8 Pro 上同签名覆盖 `1.8.29+122` ARM64 包，实测精简后的「通知与提醒」总开关一键开/关、已移除「通知自检」及保留完整 `DFBK2` 前后明文比对。③ 验收完成后发布 `v1.8.29`，读回 20 个附件并复验公开 Windows 正式包运行中升级。按用户要求，iPhone 与 macOS 不做实机测试。

### 12 月 21 日 · 阶段 50 · [v1.8.28（build 121）](https://github.com/yarnway/dontforget/releases/tag/v1.8.28) 已正式发布并设为 Latest

- **源码**　主线提交 `b0526cb`＋发行说明 `05484b7`。[发行说明](Release_Notes_v1.8.28.md) · 已刷新 [README.md](../README.md) 下载链接。
- **自动化**　[主线 CI 50714839950](https://github.com/yarnway/dontforget/actions/runs/50714839950) 7/7 全部一次通过（Ubuntu/Windows 质量检查 + 五平台构建）。[制品核验](benchmarks/github-candidate-121-2026-12-21.json) · `aapt2` 独立确认两份 Android APK 均保留 `drawable/ic_stat_dontforget`（`0x7f06001e`）。
- **安装包**　[发布工作流 50719517293](https://github.com/yarnway/dontforget/actions/runs/50719517293) 成功。全部 20 个附件（四平台七包 + 清单／报告／`SHA256SUMS.txt`／`release-provenance.json`）已独立下载核对标签、正文、来源、大小和 SHA-256。[发布读回](benchmarks/github-release-v1.8.28-2026-12-21.json)
- **实机（仅 Windows 与 Android，iPhone／macOS 按用户要求不实机测试）**
  - **Windows**：本地 `120 → 121`（[本地覆盖](benchmarks/windows-upgrade-121-local-2026-12-20.json)）、托盘运行态 `121 → CI 121`（[CI 覆盖](benchmarks/windows-upgrade-121-ci-2026-12-21.json)）及可见运行态 `CI 121 → 公开正式包 121`（[正式包覆盖](benchmarks/windows-upgrade-121-release-2026-12-21.json)）全部零强杀通过，27/27 载荷、`34/10/1` 业务记录、10 份外置录音与 DPAPI 凭据一致。
  - **Pixel 8 Pro**：同签名覆盖 `1.8.27 (120) → CI 1.8.28 (121)`（APK 摘要 `89370f35...`，冷重开 `247 ms`，0 运行报错），真机确认搜索「优先级优先」排序与重置联动、`AI 服务 · 已配置模型`、`通知与提醒 · 已开启`、`精确提醒 · 已允许`、`当前版本 1.8.28 (121)` 及真实通知送达（`notification_diagnostics`，图标 `0x7f06001e`，`numPostedByApp=1`）。前后均已导出 `DFBK2` 加密备份（头信息与附件数 8 校验一致；因首次 `dart run` 遇 `dart:ui` 导入限制且 `finally` 已清理临时口令，前后明文逐行比对未执行，已在回执如实标注）。[Pixel 121 回执](benchmarks/pixel-upgrade-121-ci-2026-12-21.json)

---

## 前序执行顺序（2026-12-20）

### 12 月 20 日 · 阶段 47／48 · 本地候选 1.8.28+121（搜索增强、筛选稳定性、重复逻辑收敛与长驻内存卫生）

- **源码**　基于 `27f9564` 迭代至 `1.8.28+121`（保持 SQLite schema 17、回滚日志 `[1, 1]`、`pubspec.lock` 与凭据格式不变）：
  - **搜索能力与高亮精度：** [task_search_index.dart](../lib/services/task_search_index.dart) 新增 `#tag` 前缀标签直搜（独立 `#` 仍按字面量匹配，匹配提示精确归类至标签字段）与 `TaskSearchSort.priority` 优先级排序（未完成优先 → 象限 1–4 → 提醒时间 → 原始顺序），[app_localizations.dart](../lib/l10n/app_localizations.dart) 中／英／日三语同步补齐 `searchSortPriority`；[task_card_sections.dart](../lib/ui/widgets/task_card_sections.dart) 重写命中区间排序与合并（`start ASC, end DESC`），消除重叠关键词切分高亮碎片。
  - **横向筛选条稳定性修复：** [task_filter_bar.dart](../lib/ui/widgets/task_filter_bar.dart) 仅在选中状态真正切换时触发自动居中（避免后台计数刷新打断用户横向浏览），并补齐 `renderObject.attached` 与 `hasContentDimensions` 空安全保护，消除 Force-unwrap 风险。
  - **已完成批量操作重构去重：** 在 [completed_tasks_toolbar.dart](../lib/ui/widgets/completed_tasks_toolbar.dart) 抽离 `CompletedTaskSelectionMixin`，收敛 [task_workspace_overview.dart](../lib/ui/widgets/task_workspace_overview.dart) 与 [task_search_panel.dart](../lib/ui/widgets/task_search_panel.dart) 中约 180 行重复的多选、全选、批量删除、批量重开与忙态保护逻辑。
  - **长驻内存与细节打磨：** [home_screen_notices.dart](../lib/ui/screens/home_screen_notices.dart) 按 15 分钟窗口裁剪 `_promptedReminderIds`，防止桌面托盘长时运行集合持续膨胀；[task_reader_screen.dart](../lib/ui/screens/task_reader_screen.dart) 复制事项内容时一并包含微习惯步骤并改用 `InlineFeedback.maybeOf`；[context_trigger_service.dart](../lib/services/context_trigger_service.dart) 清除残留 Emoji 调试日志。
- **自动化**　固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁（Python 3.10 + `tzdata`）**195 项运行，189 通过、6 跳过、0 失败**（含无障碍静态检查与包体守卫）；新增 4 项单元／组件测试（`#tag` 搜索、优先级排序、重叠高亮合并、筛选条滚动保持），Windows 全量 Flutter 回归 **`2,804` 通过、`20` 跳过、`0` 失败**。
- **安装包**　本地已构建 Windows `1.8.28+121` 安装器（`DontForget_Setup_v1.8.28.exe`，`13,522,799 B`，SHA-256 `75a1dbe8af9730507f2eec5ee5362be208f4bd5a7478d6163095a450a3e3ae04`，未签名）与便携包（`DontForget_Windows_Portable_v1.8.28.zip`，`15,904,062 B`，SHA-256 `63fb4c171ef1d5df92afac5eeb89d424e5fd3b91087a9a1ab6138ef0ee165703`），`MaterialIcons-Regular.otf` 裁剪至 `32,856 B`（-98.0%）。Android、Linux、iOS、macOS 远端 CI 制品尚未构建。
- **实机（Windows 本地运行中覆盖已通过，移动端未执行）**　升级前在 `%LOCALAPPDATA%\DontForgetRecovery` 建立受限 ACL 备份并校验一致性。在可见运行态 `1.8.27+120`（`PID 28956`）上执行静默安装（严禁强杀），Inno 日志确认 `DontForget released single-instance mutex gracefully.`、退出码 `0`、`27/27` 载荷逐字节一致、产品版本 `1.8.28+121`；经开始菜单普通重开（`PID 21124`，窗口标题 `DontForget`）。安装前、安装后及重开后核对 `schema 17`、回滚日志头 `[1, 1]`、`integrity_check: ok`、`34` 条事项、`10` 条媒体、`1` 条设置、`10` 份外置录音及 `1` 份 DPAPI 凭据 100% 一致。[Windows 121 本地覆盖回执](benchmarks/windows-upgrade-121-local-2026-12-20.json)
- **剩余待执行阶段（未执行）**　① 阶段 47／48：推送 `main` 触发五平台 CI 质量检查与制品构建、核验远端候选包并执行 Windows CI 包运行中覆盖；复验 Windows 实体键盘快捷键与中文输入法、有效／错误提醒时间录入与通知送达；在 Pixel 8 Pro 和 iPhone 上完成 `1.8.28+121` 同身份保全升级与交互实测（`#tag` 搜索、优先级排序、复制含微习惯事项、筛选条横滑）。② 阶段 49：复验系统分享草稿与跨设备局域网同步。③ 阶段 50：验收完成后发布 `v1.8.28`，独立读回附件并复验公开 Windows 正式包运行中升级与更新检查。

---

## 前序执行记录（2026-12-15）

### 12 月 15 日 · 阶段 50 · [v1.8.27（build 120）](https://github.com/yarnway/dontforget/releases/tag/v1.8.27) 已正式发布并设为 Latest

- **源码**　正式标签指向主线提交 [`6a5be6d`](https://github.com/yarnway/dontforget/commit/6a5be6dcd9ba3548498daac8afdb0c16d207dfda)。本版优化搜索、筛选与通知体验，修复输入法提交、桌面焦点和提醒时间解析。[发行说明](Release_Notes_v1.8.27.md)
- **自动化**　[主线 CI](https://github.com/yarnway/dontforget/actions/runs/49253044013) 的 Windows、Linux 质量检查及五个平台构建均通过。iOS 首轮因 GitHub 托管机容量不足未获分配，单独重试成功。macOS 通用包仅作构建验证。[制品核验](benchmarks/github-candidate-120-2026-12-15.json)
- **安装包**　[发布工作流](https://github.com/yarnway/dontforget/actions/runs/49443432082) 成功。Windows、Android、Linux 和 iOS 共 7 个包，含校验文件共 20 个附件，已逐个下载，核对标签、正文、来源、大小和 SHA-256。应用更新检查确认 build 112 可发现新版，build 120 识别为当前版本。Windows 安装器未签名，iOS IPA 需个人重签。[发布读回](benchmarks/github-release-v1.8.27-2026-12-15.json)
- **实机**　Windows 本地候选 → [主线 CI 包](benchmarks/windows-upgrade-120-ci-2026-12-14.json) → [公开正式包](benchmarks/windows-upgrade-120-release-2026-12-15.json) 均为同一构建号。两次均在最新备份后从运行中覆盖，旧进程正常退出，重开后 27 个文件、34 条事项、10 条媒体、10 份录音、设置和凭据均核对一致。[Pixel 8 Pro](benchmarks/pixel-upgrade-120-ci-2026-12-14.json) 同签名覆盖主线 ARM64 包并冷重开，升级前后加密备份中的业务数据、附件及排除导出历史的设置一致。公开 ARM64 包与已装包摘要相同。
- **后续阶段**　47／48 待复验 Windows 实体键盘及中文输入、有效与错误时间录入和通知送达、iPhone 同身份升级与数据保全。49 待复验系统分享草稿和跨设备继续处理。50 本次发行及读回完成。

**上一正式版 · build 112。** [v1.8.26](https://github.com/yarnway/dontforget/releases/tag/v1.8.26) 已发布，来源 `23386ef`。Windows、Pixel 8 Pro 和 iPhone 已完成候选覆盖并通过空密钥提示实机验证。Windows 正式安装器已单独下载并完成运行中覆盖与普通重开，应用更新服务识别 build 112 为当前版本。[正式发布读回](benchmarks/github-release-v1.8.26-2026-12-01.json) · [Windows 正式包覆盖](benchmarks/windows-upgrade-112-release-2026-12-01.json)

### 12 月 14 日 · 阶段 47／48 · 本地候选 1.8.27+120

**源码**　基于 `d269270` 的工作区，含 12 月 5 日的提醒时间解析修复。首页与搜索共用带计数的状态筛选，短窗口支持横滑并显示选中项。标题、摘要标出关键词，其他命中提示所在字段，不在列表中展开原始记录。当前状态无结果时可保留关键词和排序查看全部匹配，也可重置所有条件。修复输入法只结束组词时漏搜、提交后仍等防抖及桌面悬停按钮遮挡长标题。中、英、日文同步，数据库仍为 schema 17。

**自动化**
- build 119 在 Windows 全量运行 Flutter 测试，2,799 项通过、20 项跳过。修正跳过报告，区分 15 处声明与参数化后实际跳过的用例数。使用一万条合成事项比对检索结果，索引查询中位数为 10.65 毫秒，仅代表本机 Dart 检索耗时。
- build 119 实机发现鼠标筛选后 Esc 失效，组件测试复现了焦点移出工作区。build 120 通过工作区焦点作用域修复。Flutter 3.44.9 静态分析无问题，24 个相关测试文件共 345 项通过，含左右 Ctrl+F、鼠标筛选后按 Esc、输入法、弹窗、恢复流程、搜索和布局。另通过 390、412、1100 三种宽度的合成数据预览。随后在 Windows 重跑 build 120 全量 Flutter 测试，2,800 项通过、20 项跳过、0 项失败，已包含上述专项用例。
- 使用隔离的 `tzdata==2024.2` 补齐 Windows 时区数据。签名测试改用环境副本，避免清空进程环境时丢失 Git 空配置值。Python 共运行 195 项，189 项通过、6 项因平台跳过。

**安装包**　build 119 首轮 Windows 打包时测试占用 `sqlite3.dll`，结束测试后独立重打通过。两版本均已核验本地 Windows 安装器与便携包、Android 发行签名通用 APK、ARM64 APK 与 AAB。build 120 已取代 119，Windows 包未签名。清单中的提交号为工作区基线，回执另记源码摘要。尚未构建本轮远端 CI 制品。

**实机**
- Windows 两次安装前均备份最新数据并核对版本与文件。118 → 119 → 120 均在旧版窗口可见时覆盖，安装器记录正常释放互斥锁，未强杀。各 27 个文件匹配，开始菜单重开及交互后复核 34 条事项、10 条媒体、10 份录音、设置、数据库完整性及 DPAPI 凭据均一致。120 实测搜索 13 → 5，筛选「今天」为 0，恢复 5 条后关键词仍在，按 Esc 返回首页。斜杠可用。自动化发送左 Ctrl+F 和重开后首次右 Ctrl+F 曾进入专注模式，窗口聚焦后右 Ctrl+F 通过，实体键盘仍待复测。[119 回执](benchmarks/windows-upgrade-119-local-2026-12-14.json) · [120 回执](benchmarks/windows-upgrade-120-local-2026-12-14.json)
- Pixel 8 Pro 同签名覆盖 118 → 119 → 120，均核对已安装 APK 摘要并冷重开。升级前后 DFBK2 加密备份认证及附件摘要通过，30 条事项、8 条媒体、8 个附件、扣除备份导出历史的设置一致。系统安全存储状态正常，未读取凭据明文。120 使用微信输入法，拼音组合中不刷新，选择「项目」或回车原样提交拼音均触发搜索。已验数字查询、逾期筛选、提醒时间优先排序、重置与返回。该机事项均在回收站，有结果的搜索由桌面实机和合成数据覆盖。[119 回执](benchmarks/pixel-upgrade-119-local-2026-12-14.json) · [120 回执](benchmarks/pixel-upgrade-120-local-2026-12-14.json)

**12 月 14 日候选阶段待办（后续结果见上方正式发布记录）**　阶段 47／48 需复验 Windows 实体键盘与中文输入、有效和错误提醒时间及通知，完成 Windows／Linux 全量门禁、五平台 CI 制品核验及 CI 包 Windows 运行中覆盖、Pixel 和 iPhone 同身份保全升级。iPhone 本轮未连接。阶段 49 复验系统分享草稿和跨设备继续处理。阶段 50 待验收完成后发布 `v1.8.27`，读回制品，复验 Windows 正式包运行中升级与更新检查。

### 12 月 5 日 · 阶段 47 提醒时间解析复核

- **源码。** 复现并修复 Dot 报告的两类问题。明确日期及星期提醒按目标日期解析当地钟面时间，避免跨夏令时切换时偏移。夏令时切换中不存在或重复的时间可在事项中手动指定。错误格式（如 `09:300`）和钟面时间与时长单位混写的输入保留为事项文本，不自动排程。
- **自动化。** Windows 全量回归 2,795 项通过、20 项跳过。最终解析边界调整后重跑 Windows 专项，87 项通过、4 项因需要 POSIX 时区切换而跳过。纽约、柏林、豪勋爵岛和上海的时区用例通过 WSL 独立复验，最终改动文件静态分析通过。
- **安装包与实机。** 本次为源码迭代。包含此次修复的下一安装候选需独立核对制品、完成 Windows 最新备份及运行中覆盖（含文件、数据、凭据与重开），并在 Pixel 和 iPhone 实测有效时间与错误时间两类录入。下方 build 118 的验收记录对应原候选。

**前序 CI 候选 · build 118（已通过五平台 CI 及 Windows／Pixel 8 Pro 实机验收，待 iPhone 验收与发版）。** `85f8baa` 版本为 `1.8.27+118`，聚焦产品专业度打磨与文案规范化：① 将「上传素材给大模型」修改为「上传素材」、「大模型将自动解析内容并为您创建智能待办与日程提醒」修改为「将自动解析内容并为您创建智能待办与日程提醒」（中／英／日三语同步规范），并清除用户界面全部业余内联 Emoji（消除与 Material 矢量图标叠加的双重图标）；② 重构「上传素材」弹窗视觉层级、修正视频入口配色并增补「支持图片、文档、PDF 与视频」能力提示；③ 将首页顶栏静止小圆点升级为带微动效的「解析中」状态胶囊；④ 修复命令面板 3 处误导性副标题与重复图标、优化高频日常排序并改为自然左对齐搜索框；⑤ 增强工作区分组标题分隔线、两级空状态层级与全局 `AppTheme`（圆角滚动条、圆润进度环、统一按钮与列表圆角）。五平台 CI（Run `#46827066474`）7/7 一次全绿；Windows 本地与 CI 候选运行中零强杀覆盖升级，以及 Pixel 8 Pro 同签名覆盖升级与新版「上传素材」弹窗、命令面板、空状态和 DFBK2 业务保全验收均已通过，iPhone 同身份覆盖验收及 `v1.8.27` 正式发版待执行。[制品核验回执](benchmarks/github-candidate-118-2026-12-02.json) · [Windows CI 覆盖](benchmarks/windows-upgrade-118-ci-2026-12-02.json) · [Pixel CI 覆盖](benchmarks/pixel-upgrade-118-ci-2026-12-02.json)

**前序主线候选 · build 117（已被 build 118 取代）。** `c24465b`（合入 `65c2800` build 116 体验增强与 `c24465b` build 117 Android 发布包通知图标修复）版本为 `1.8.27+117`，完成了 Windows 细粒度 WinRT Toast 诊断、消除误拒死按钮、顶栏静音快捷入口、设置页状态徽章，以及修复 Android R8 裁剪 `ic_stat_dontforget` 并通过 Pixel 8 Pro 真实测试通知送达验证。[制品核验回执](benchmarks/github-candidate-117-2026-12-02.json) · [Windows CI 覆盖](benchmarks/windows-upgrade-117-ci-2026-12-02.json) · [Pixel CI 覆盖](benchmarks/pixel-upgrade-117-ci-2026-12-02.json)

**前序主线候选 · build 115（已被 build 117 取代）。** `f1b416e` 版本为 `1.8.27+115`，曾移除三选按钮并引入默认需开＋一键允许＋误拒分步指引，已在 build 116/117 进一步完善细粒度诊断、顶栏静音入口、二次拒绝自动跳设置及修复 Android R8 图标裁剪。[制品核验回执](benchmarks/github-candidate-115-2026-12-02.json) · [Windows CI 覆盖](benchmarks/windows-upgrade-115-ci-2026-12-02.json) · [Pixel CI 覆盖](benchmarks/pixel-upgrade-115-ci-2026-12-02.json)

**前序主线候选 · build 114（已被 build 115 取代）。** `dfb63bd` 版本为 `1.8.27+114`，曾实现通知权限三选交互并完成五平台 CI 与双端验收，已按 12 月 2 日反馈在 build 115 简化为默认需开＋一键允许＋误拒分步指引。[制品核验回执](benchmarks/github-candidate-114-2026-12-02.json) · [Windows CI 覆盖](benchmarks/windows-upgrade-114-ci-2026-12-02.json) · [Pixel CI 覆盖](benchmarks/pixel-upgrade-114-ci-2026-12-02.json)

**前序主线候选 · build 113（已被 build 114 取代）。** `18c3e2e` 版本为 `1.8.27+113`，完成源码规范化、架构模块化重构、热路径性能优化、页内标记完成静默化（取消当前页面应用内弹窗通知）、数据库压缩与存储空间卫生清理，以及五平台安装包体积优化。五平台 CI 及 Windows／Pixel 8 Pro 实机验收均已通过。[制品核验回执](benchmarks/github-candidate-113-2026-12-01.json) · [Windows CI 覆盖](benchmarks/windows-upgrade-113-ci-2026-12-01.json) · [Pixel CI 覆盖](benchmarks/pixel-upgrade-113-ci-2026-12-01.json)

**上一正式版 · build 110。** [v1.8.25](https://github.com/yarnway/dontforget/releases/tag/v1.8.25) 来源为 `f716d61`。四平台七包及配套报告共 20 个附件已核对，Windows 安装器和便携包已独立下载并与候选包比对。Windows 正式安装包运行中覆盖和重开通过，应用更新服务在当时的公开端点识别 build 110 为当前版本。[发布读回](benchmarks/github-release-v1.8.25-2026-11-30.json) · [Windows 正式包覆盖](benchmarks/windows-upgrade-110-release-2026-11-30.json)

**已验收的本地候选 · build 108。** 已实现窗口放大与还原时的动态多列布局、分类页简化及 S2 图标。Flutter 全量回归 2,761 项通过、20 项跳过，Python 187 项通过、6 项跳过，两者均无失败。Windows 本地包完成三轮运行中覆盖，Pixel 8 Pro 固定发行证书包完成同签名覆盖及横竖屏重排、图标和更新检查实机验证。两端已核对业务记录、附件与原凭据。iPhone 最近一次覆盖验收记录是 build 107。[Windows 108 升级回执](benchmarks/windows-upgrade-108-local-2026-11-27.json) · [Pixel 108 实机回执](benchmarks/pixel-upgrade-108-local-2026-11-30.json) · [iPhone 107 升级回执](benchmarks/iphone-upgrade-107-2026-11-26.json)

**已验收的本地候选 · build 110。** 工作区版本为 `1.8.25+110`，已完成顶级审美视觉层级（浅色「凝脂雾白」／深色「丝绒玄青」）、无内框悬浮胶囊录入栏、单行高辨识度胶囊筛选、紧凑分类内容贴合、横屏单行四等宽栏及 `80%–150%` 设备本地界面缩放（`device-ui-scale.json` 隔离存储、移动端完全隐藏副标题并保持单行左右对称对齐、桌面端保留 `支持 Ctrl + 滚轮 或 Ctrl + +/-/0` 提示与顶栏一键重置）。固定 Flutter `3.44.9` 下静态分析零问题，Python 门禁 `187` 通过／`6` 跳过，全量 Flutter 回归 `2,765` 通过／`20` 跳过（均 `0` 失败）。本地已构建 Windows 与固定发行证书 Android `1.8.25+110` 候选包，并完成 Windows 运行中零强杀覆盖升级（`109 → 110`，`PID 32964 → 32896`）与 Pixel 8 Pro 同签名保全覆盖及实机截图验收。[Windows 110 升级回执](benchmarks/windows-upgrade-110-local-2026-11-30.json) · [Pixel 110 实机回执](benchmarks/pixel-upgrade-110-local-2026-11-30.json) · [Windows 109 升级回执](benchmarks/windows-upgrade-109-local-2026-11-30.json) · [Pixel 109 实机回执](benchmarks/pixel-upgrade-109-local-2026-11-30.json)。GitHub 五平台制品和 iPhone USB 验收按下表追踪。[最近一次主线 CI](https://github.com/yarnway/dontforget/actions/runs/45842604856) · [build 107 发版来源 CI](https://github.com/yarnway/dontforget/actions/runs/45785650633)

| 顺序 | 阶段 | 当前状态与后续按需事项 |
| --- | --- | --- |
| 1 | 47／48 · build 110 自动化与本地双端实机 | 已复跑静态分析及全量回归，Flutter 2,765 项通过、20 项跳过，Python 187 项通过、6 项跳过，均无失败。Windows 已安装 build 110，27 个文件均匹配便携包，运行中覆盖和业务保全见本地回执。Pixel USB 读回 build 110 及固定证书候选包相同的 APK 摘要，实测「全部」竖屏单列、横屏双列、回到竖屏恢复原布局，原系统旋转设置已恢复。[Windows 110 回执](benchmarks/windows-upgrade-110-local-2026-11-30.json) · [Pixel 110 回执](benchmarks/pixel-upgrade-110-local-2026-11-30.json) |
| 2 | 47／48 · GitHub 候选制品与 Windows／Pixel | 主线 `f716d61` 两组质量检查和五平台构建通过，已独立下载校验 8 份制品。Windows 旧进程在后台无主窗口，备份后正常退出，卸载重装 GitHub build 110 后从开始菜单打开。随后单独验证可见运行态正常覆盖、27 个文件及业务数据、录音、DPAPI 凭据和重开。最大化、还原、Ctrl+加号和 Ctrl+0 由用户实测通过。Pixel 同签名覆盖、冷重开、备份比对、云服务配置和横竖屏重排通过。[主线 CI](https://github.com/yarnway/dontforget/actions/runs/46405010026) · [Windows 重装](benchmarks/windows-reinstall-110-ci-2026-11-30.json) · [Windows 运行中覆盖](benchmarks/windows-upgrade-110-ci-2026-11-30.json) · [Pixel 覆盖](benchmarks/pixel-upgrade-110-ci-2026-11-30.json) |
| 3 | 47／48 · iPhone 候选实机 | USB 已确认同签名身份从 build 107 覆盖到 build 110，升级前后事项、媒体、设置、11 份文档和 4 份分享附件均一致。用户已实测网页草稿跳转、旧图片直开、PDF 翻页和中文候选防误发送。[iPhone 覆盖回执](benchmarks/iphone-upgrade-110-2026-11-30.json) |
| 4 | 49 · 分享与跨设备回归 | 分享草稿、附件与局域网同步专项自动化 63 项通过，iPhone 分享交互已由用户实测。Windows 到 iPhone 的同步服务只读探测返回 HTTP 200，隔离双库双向同步验证了重复冲突保留、显式采用和最终收敛。建联复验保留两台设备的实际任务。[Build 110 同步回执](benchmarks/windows-iphone-sync-110-2026-11-30.json) |
| 5 | 50 · 发布 v1.8.25（已完成） | 四平台七包发布，全部附件摘要与清单一致。独立下载 Windows 双包，实测运行中覆盖及普通重开，并独立运行应用更新服务校验公开结果。[发布工作流](https://github.com/yarnway/dontforget/actions/runs/46445054900) |

**后续候选 · `v1.8.26+111`。** 「模型配置」增加 DeepSeek 和 Gemini 预设入口，允许用户分别填写和修改 API Key，沿用系统安全存储。「界面缩放」移到偏好页底部并默认折叠。运行产物源码 `5e9d7be` 的本地 Flutter 全量回归 2,766 项通过、20 项跳过，Python 187 项通过、6 项跳过。

- **Windows 本地候选。** 正式 build 110 可见运行态正常覆盖至 111。27 个安装文件、业务数据、录音、DPAPI 凭据和开始菜单重开通过。Windows 图形自动化尚无法访问 DontForget，待补设置交互验收。[Windows 111 回执](benchmarks/windows-upgrade-111-local-2026-11-30.json)
- **Pixel 本地候选。** 固定证书的两份 APK 和 AAB 均通过核验，ARM64 包从 build 110 同签名覆盖至 111。升级前后事项、附件和已有云服务配置一致。实机确认缩放默认折叠、展开调整及恢复 100%，两种预设均可见，Gemini 可创建编辑草稿。测试草稿已退出且未保存。[Pixel 111 回执](benchmarks/pixel-upgrade-111-local-2026-11-30.json)
- **GitHub 候选。** 第一轮 Windows CI 的 Whisper 渐进转写测试未在固定 60 毫秒内收到预览。测试改为等待真实预览事件，语音专项 12 项通过。仅测试变动的 `858f97a` 复跑已通过，实机验收见下方记录。[首次 CI](https://github.com/yarnway/dontforget/actions/runs/46447065367) · [复跑 CI](https://github.com/yarnway/dontforget/actions/runs/46453084638)

### 12 月 1 日 · build 111 GitHub 候选实机验收

- **源码与自动化。** `858f97a` 通过 Windows／Linux 质量检查和五平台构建。独立核对 8 份制品、Android 固定发行签名，以及未签名 iOS IPA 的主应用、两个扩展和共享组。[候选 CI](https://github.com/yarnway/dontforget/actions/runs/46453084638) · [制品核验回执](benchmarks/github-candidate-111-2026-12-01.json)
- **Windows。** 最新备份后，从 build 111 可见运行态正常覆盖至 GitHub 同版候选并从开始菜单重开。27 个安装文件、21 条事项、4 条媒体记录、4 份原始录音、设置和 DPAPI 凭据一致。折叠与恢复 100% 由用户实测通过。[运行中覆盖回执](benchmarks/windows-upgrade-111-ci-2026-12-01.json)
- **Pixel 8 Pro。** 固定证书 ARM64 包从本地 build 111 同签名覆盖至 GitHub build 111。冷重开后，前后备份中的 9 条事项、4 条媒体记录、4 份附件和设置一致，导出历史为本次验证产生。腾讯云和 DeepSeek 配置保留。GitHub 候选实测缩放默认折叠、调节及复位，两种预设可见，Gemini 可打开编辑草稿。[同签名覆盖回执](benchmarks/pixel-upgrade-111-ci-2026-12-01.json)
- **iPhone。** 同身份 IPA 首次 Xcode 归档失败，在同一源码重试后通过。用户通过 AltStore 覆盖并打开 build 111。USB 读回核对 21 条事项、4 条媒体记录、设置、10 份文档和 4 份分享附件一致，通知日志仅重试元数据变化。用户确认缩放和两个预设均可用，并指出模型缺项需要在对应行提示。[iPhone 同身份候选 CI](https://github.com/yarnway/dontforget/actions/runs/46553082932) · [iPhone 覆盖回执](benchmarks/iphone-upgrade-111-2026-12-01.json)
- **主线。** `cb7cbb0` 已合入 GitHub `main`。主线两组质量检查通过，Windows 打包时 Flutter 的原生资产构建失败，失败记录保留。模型缺项提示随 build 112 修复后重新构建候选。[Build 111 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46553719542)

### 12 月 1 日 · build 112 模型字段提示

- **源码。** 保存配置时，已启用模型按名称、地址、模型标识和 API Key 的顺序在对应字段下标红。页面滚动至首个错误。补齐一项即清除对应提示，空地址和格式无效的地址使用不同文案。
- **自动化。** `9e6ac43` 静态分析无问题。Flutter 全量回归 2,767 项通过、20 项跳过，Python 187 项通过、6 项跳过，均无失败。
- **Windows 本地候选。** 用已核对的 build 112 安装器从运行中的 GitHub build 111 正常覆盖后，经开始菜单重开。27 个安装文件、21 条事项、4 条媒体记录、设置、4 份录音和 DPAPI 凭据一致。用户实测保存启用的空密钥 Gemini 草稿时仅密钥行标红，随后放弃草稿。[覆盖回执](benchmarks/windows-upgrade-112-local-2026-12-01.json)
- **Pixel 本地候选。** 从 GitHub build 111 同签名覆盖至 ARM64 build 112，正常冷重开。9 条事项、4 条媒体记录、4 份附件、设置及已有腾讯云和 DeepSeek 配置一致。通过 USB 实际操作验证页面定位到缺失的 API Key、其余字段无错误，测试草稿已放弃。[覆盖及交互回执](benchmarks/pixel-upgrade-112-local-2026-12-01.json)
- **AI 模型预设。** 依据 12 月 1 日的需求调整，服务端代理及共享访问授权已移出计划。DeepSeek、Gemini 预设填写服务地址和模型名，首次使用各自填写一次 API Key，之后可在设置中更换。普通账户密钥公开随包分发受到服务商凭据规则限制，两种云模型的首次零配置调用暂未实现。[DeepSeek 平台条款第 2.2 节](https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html) · [Gemini API 密钥管理](https://aistudio.google.com/docs/api-key#security)
- **AI 专项复验。** 预设编辑、字段校验和安全存储专项 31 项通过。用本机已有的凭据直连服务商，只发送合成测试输入。Gemini 的 `gemini-3.6-flash` 返回 HTTP 200 及预期 JSON。DeepSeek 的 `deepseek-flash` 返回 HTTP 402，账户余额不足，待余额恢复后复验生成。[DeepSeek API 错误说明](https://api-docs.deepseek.com/quick_start/error_codes/)
- **GitHub 制品。** 主线双系统质量检查和五平台构建全部通过。独立下载并核对 8 份候选制品。四平台七份预定发布包通过预检，包含 Android 发行签名和 iOS 未签名 IPA 的主应用、两个扩展及共享组。[Build 112 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46559051315) · [制品核对回执](benchmarks/github-candidate-112-2026-12-01.json)
- **Windows GitHub 候选。** 备份最新数据后，从运行中的本地 build 112 正常覆盖到 GitHub build 112。27 个文件、业务字段、4 份录音和 DPAPI 凭据一致，开始菜单重开通过。[Windows 覆盖回执](benchmarks/windows-upgrade-112-ci-2026-12-01.json)
- **Pixel GitHub 候选。** 两份 APK 和 AAB 的发行证书校验通过。Pixel 8 Pro 从本地 build 112 同签名覆盖到 GitHub ARM64 build 112，正常冷重开。9 条事项、4 条媒体记录、4 份附件、设置和已有服务配置核对一致，应用日志无异常。GitHub 包实测页面定位到空 API Key、仅该行提示，测试草稿已放弃。USB 授权连接 47 秒内 23 次采样均稳定，本次采样未复现断连。[Pixel 覆盖及交互回执](benchmarks/pixel-upgrade-112-ci-2026-12-01.json)
- **iPhone GitHub 候选。** 通过 USB 确认同身份 build 111，备份 18 份文件。用户通过 AltStore 覆盖并打开 build 112。USB 核对 21 条事项、4 条媒体记录、12 份可比文档、设置和 4 份分享附件一致。实测启用空密钥的 Gemini 草稿后会定位到密钥行，仅该行标红，随后已放弃草稿。[iPhone 同身份候选 CI](https://github.com/yarnway/dontforget/actions/runs/46563395828) · [覆盖回执](benchmarks/iphone-upgrade-112-2026-12-01.json)
- **正式发布。** 发布工作流通过。读回确认 `v1.8.26` 为 GitHub 最新版，全部 20 个附件摘要与发布清单一致，四平台七包均与独立核对的候选包匹配。另行下载 Windows 正式安装器和便携包并逐个核对摘要。[发布工作流](https://github.com/yarnway/dontforget/actions/runs/46595121668) · [发布读回](benchmarks/github-release-v1.8.26-2026-12-01.json)
- **Windows 正式包。** 先备份最新数据，再从可见运行态的 GitHub 候选执行正式安装器覆盖。旧进程正常退出，27 个安装文件、21 条事项、4 条媒体记录、4 份录音、设置及 DPAPI 凭据保持一致，从开始菜单重开通过。应用更新服务直连公开端点识别 Windows build 112 为当前版本，并列出两份 Windows 下载。[正式包覆盖回执](benchmarks/windows-upgrade-112-release-2026-12-01.json)
- **结项。** 阶段 49 的 Windows／Pixel 实机同步复验和 DeepSeek 事项提取已通过。按用户要求结束本轮验收，iPhone 独立版同步和原验收版的测试事项清理保留为未验证记录。本轮无继续执行项。

### 12 月 2 日 · build 118 产品专业度提升与「上传素材」文案规范化

- **源码与设计优化（已合入 `main` · `85f8baa`）。**
  - **素材上传文案与全量去 Emoji：** 按要求在 [app_localizations.dart](../lib/l10n/app_localizations.dart) 将「上传素材给大模型」改为「上传素材」、将「大模型将自动解析内容并为您创建智能待办与日程提醒」改为「将自动解析内容并为您创建智能待办与日程提醒」，中／英／日三语同步去技术行话；清除全部 UI 文案中的业余内联 Emoji（`⛵`/`⚡`/`📍`/`👔`/`🔨`/`⏱️`），消除与 Material 矢量图标叠加的双重图标现象。
  - **「上传素材」面板与顶栏状态胶囊：** 重构 [composer_media_sheet.dart](../lib/ui/widgets/composer_media_sheet.dart)，修正视频入口原使用 `colors.error` 报错红的问题，优化标题／描述／16px 卡片层次并新增「支持图片、文档、PDF 与视频」格式提示行；将 [home_screen.dart](../lib/ui/screens/home_screen.dart) 顶栏静止 7px 小点升级为带微动效的「解析中」状态胶囊（支持系统减少动效降级与 `liveRegion` 无障碍播报）。
  - **命令面板、工作区层次与全局主题：** 修复 [home_screen_tools.dart](../lib/ui/screens/home_screen_tools.dart) 中 `settings`／`clear_notices`／`quick_capture` 3 处误导性副标题及重复图标，按高频日常顺序重排命令；[command_palette_dialog.dart](../lib/ui/widgets/command_palette_dialog.dart) 搜索框改为自然左对齐并精修键帽等宽数字；[task_workspace_overview.dart](../lib/ui/widgets/task_workspace_overview.dart) 增加分组标题延伸发丝分隔线与两级空状态（主标题＋副说明）；[app_theme.dart](../lib/ui/theme/app_theme.dart) 补齐 `textButtonTheme`、`listTileTheme`、`progressIndicatorTheme`（圆润端点）与桌面端细圆角 `scrollbarTheme`。
- **自动化测试（本地与 CI 均通过）。** 固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁 `188` 通过、`6` 跳过、`0` 失败；新增 [product_professionalism_test.dart](../test/product_professionalism_test.dart) 并更新 [widget_test.dart](../test/widget_test.dart)，Flutter 全量回归 **`2,793` 通过、`20` 项 Windows 跳过、`0` 失败**；GitHub Ubuntu 与 Windows 双端全量测试均一次通过。
- **GitHub 五平台候选制品（已构建并全量核验）。** 主线 `85f8baa` 的 [Build 118 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46827066474) 全部 7 个作业一次全绿。独立核对 5 平台 8 份包：Windows 安装器 `13,489,968 B`、便携包 `15,863,440 B`；Android ARM64 APK `10,656,607 B`、通用 APK `29,512,462 B`、AAB `63,217,441 B`（双 APK 验证固定发行证书 `3db49656...` 且 `drawable/ic_stat_dontforget` 5 档分辨率保留）；Linux tar.gz `12,784,632 B`；iOS unsigned IPA `11,016,410 B`；macOS unnotarized ZIP `25,613,425 B`。[制品核验回执](benchmarks/github-candidate-118-2026-12-02.json)
- **Windows 本地与 GitHub CI 候选验收（均已通过）。** 本地候选完成从后台运行中 `1.8.27+117`（`PID 32824`）到 `1.8.27+118` 零强杀运行中覆盖升级；GitHub CI 候选包从可见运行态（`PID 32288`）零强杀覆盖升级，Inno 日志确认优雅释放单实例锁、退出码 `0`、`27/27` 载荷一致、PE 版本 `1.8.27.118`，开始菜单重开（`PID 36812`）可见主窗且零错误日志，34 条事项、10 条媒体记录、10 份外置录音、1 条设置及 1 份 DPAPI 凭据 100% 一致。[Windows CI 覆盖回执](benchmarks/windows-upgrade-118-ci-2026-12-02.json)
- **Pixel 8 Pro GitHub CI 候选验收（已通过）。** 固定证书 ARM64 `1.8.27+118` 从 `1.8.27+117` 同签名覆盖升级并冷重开（`scoped_runtime_errors: 0`）。升级前后 DFBK2（`dontforget-2026-12-02-141342229.dfbackup` → `dontforget-2026-12-02-152258566.dfbackup`）核对 30 条事项、8 条媒体记录、8 份附件与设置 100% 一致，Keystore 密钥保留。真机确认底部按钮「上传素材」、上传面板标题「上传素材」与说明「将自动解析内容并为您创建智能待办与日程提醒」及格式提示「支持图片、文档、PDF 与视频」、未来视图两级空状态「暂无未来日程」、命令面板首项「快速记录 · 聚焦下方输入框，立即记录新事项」及「关于与更新」`1.8.27 (118)`。[Pixel CI 覆盖回执](benchmarks/pixel-upgrade-118-ci-2026-12-02.json)
- **剩余待执行阶段（未执行）。**
  - **iPhone 同身份实机覆盖验收：** 待连接 USB iPhone 后通过 `ios_device_candidate.yml`（或 AltStore 使用已核验的 `DontForget_iOS_unsigned_v1.8.27.ipa`）执行覆盖升级、USB 数据回读与新 UI／通知实测。
  - **Windows 真实桌面交互目视确认：** 请用户在本地打开已安装的 `1.8.27+118`，目视确认新版「上传素材」弹窗、命令面板左对齐搜索与排序、圆角滚动条、工作区分组分隔线及 Windows 系统通知诊断体验。
  - **正式发布 `v1.8.27` 与正式包复验：** 上述确认后基于 Run `#46827066474` 触发 `publish_platform_release.yml` 发布 `v1.8.27`，并独立下载公开发布的 Windows 正式安装器复验运行中覆盖升级与更新检查。

### 12 月 2 日 · build 116 / 117 系统通知体验深度优化与 Android R8 图标修复

- **源码与架构优化（已合入 `main` · `65c2800` + `c24465b`）。**
  - **Windows 细粒度 WinRT Toast 诊断与面板统一：** `WindowsToast` 新增 `WindowsToastSetting` 枚举（`enabled`／`disabledForApplication`／`disabledForUser`／`disabledByGroupPolicy`／`disabledByManifest`／`unknown`），为不同禁用原因提供中／英／日三语精准恢复指引；`NotificationPermissionPanel` 修正 Windows 状态卡片，去除与下方桌面通知状态相冲突的「此平台暂不支持」文案，并统一为语义着色状态徽章（绿／红／琥珀），且在显式授权后联动刷新策略状态。
  - **消除误拒死按钮与快捷恢复体验：** `NotificationPermissionPolicyNotifier` 在 iOS／macOS 误拒后切换次按钮为「重新检测」（避免点击不再弹窗的系统授权死按钮），在 Android 第二次被拒后自动拉起原生系统通知设置并给出 SnackBar 提示；首页关闭未授权横幅后，顶栏自动显示红点静音铃铛（`home-notification-off-indicator`），一键即可召回横幅；设置中心「通知与提醒」行采用惰性安全读数（`ref.exists`）实时呈现 `已开启`/`未开启`/`需优化` 徽章；事项编辑页支持 Android 精确闹钟与 Apple 静默／横幅／声音降级优化引导卡片及一键申请精确闹钟。
  - **修复真机实测暴露的 Android R8 通知图标裁剪缺陷（build 117）：** 在 Pixel 8 Pro 真机实测 `1.8.27+116` 时通过 `logcat` 发现，自 `1.8.25+110` 启用 `ic_stat_dontforget` 以来因缺少 `keep.xml`，Release 包的 R8 资源压缩将其从 `resources.arsc` 裁剪导致 `PlatformException(invalid_icon)`；`c24465b` 新增 `android/app/src/main/res/raw/keep.xml` 保留 `@drawable/ic_stat_dontforget` 全部 5 档分辨率，在 `NotificationService._initializeNativePlugin` 增加 `invalid_icon → @mipmap/ic_launcher` 兜底，并在 `scripts/android_apk_variants.py` 与 Python 单元测试加入 `resources.arsc` 强拦截校验。
- **自动化测试（本地与 CI 均通过）。** 固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁（含新 `keep.xml` 与 `resources.arsc` 校验）`188` 通过、`6` 项 macOS 跳过、`0` 失败；Flutter 全量回归本地 `2,789`（build 116）及新增 `invalid_icon` 兜底单测与 103 项通知核心回归全通，GitHub Ubuntu 与 Windows 双端全量测试均一次通过。
- **GitHub 五平台候选制品（已构建并全量核验）。** 主线 `c24465b` 的 [Build 117 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46804136380) 全部 7 个作业一次全绿。独立核对 5 平台 8 份包：Windows 安装器 `13,487,574 B`、便携包 `15,859,015 B`；Android ARM64 APK `10,654,131 B`、通用 APK `29,503,990 B`、AAB `63,200,357 B`（双 APK 均验证固定发行证书 `3db49656...`，`aapt2` 证实 `drawable/ic_stat_dontforget` 5 档分辨率全部保留）；Linux tar.gz `12,781,513 B`；iOS unsigned IPA `11,010,403 B`；macOS unnotarized ZIP `25,608,587 B`。[制品核验回执](benchmarks/github-candidate-117-2026-12-02.json)
- **Windows 本地与 GitHub CI 候选验收（均已通过）。** 本地候选完成从运行中 `1.8.27+116`（`PID 16372`）到 `1.8.27+117` 零强杀运行中覆盖升级；GitHub CI 候选包从可见运行态（`PID 28772`）零强杀覆盖升级，Inno 日志确认优雅释放单实例锁退出、退出码 `0`、`27/27` 载荷逐字节一致，开始菜单重开（`PID 22632`）可见主窗且零错误日志，安装前后与重开后 34 条事项、10 条媒体记录、10 份外置录音、1 条设置及 1 份 DPAPI 凭据 100% 一致。[Windows CI 覆盖回执](benchmarks/windows-upgrade-117-ci-2026-12-02.json)
- **Pixel 8 Pro GitHub CI 候选验收、全交互闭环与真实通知投递实测（已通过）。** 导出升级前明文 DFBK2 备份（`dontforget-2026-12-02-111556170.dfbackup`）后，使用固定证书 ARM64 `1.8.27+117` 同签名覆盖升级并冷重开（`scoped_runtime_errors: 0`，彻底消除 `invalid_icon` 与 `Notification init error`）。升级前后 DFBK2（升级后 `dontforget-2026-12-02-141342229.dfbackup`）核对 30 条事项、8 条媒体记录、8 份附件与设置 100% 一致，Keystore 密钥保留。真机实测全部新体验与真实送达：① 「设置 → 通知与提醒」实时显示 `已开启` 徽章，详情页 `待修复` 自动归零、`已允许` 语义徽章清晰呈现；② 点击「发送测试通知」后 `dumpsys notification` 实证 `com.yarnway.dontforget` 经 `notification_diagnostics` 通道、使用 `id=0x7f06001e (drawable/ic_stat_dontforget)` 成功投递 `【测试】DontForget 通知`（`numPostedByApp=1, numBlocked=0`）；③ 撤销 `POST_NOTIFICATIONS` 并关闭首页横幅后，顶栏出现静音铃铛「系统通知未开启，点击开启」，设置页徽章同步切为 `未开启`，点击顶栏铃铛一键恢复横幅；④ 首次误拒呈现分步恢复指引，第二次点击「再次请求权限」再拒后自动跳转 `com.android.settings/.Settings$AppNotificationSettingsActivity` 并提示「已打开系统通知设置，开启通知开关后返回即可自动生效。」；⑤ 恢复授权返回应用后横幅自动消失、设置页徽章切回 `已开启`；⑥ 「关于与更新」显示 `1.8.27 (117)`。[Pixel CI 覆盖回执](benchmarks/pixel-upgrade-117-ci-2026-12-02.json)
- **剩余待执行阶段（未执行）。**
  - **iPhone 同身份实机覆盖验收：** 当前 Windows 宿主机未枚举到 USB iPhone；待连接 iPhone 后通过 `ios_device_candidate.yml`（或 AltStore 使用已核验的 `DontForget_iOS_unsigned_v1.8.27.ipa`）执行覆盖与 USB 数据回读验收，并实测 iOS 一键允许、误拒分步指引（「重新检测」）、`app-settings:` 跳转及真机通知送达。
  - **Windows 真实桌面交互目视确认：** 由用户在真实桌面上打开已安装的 `1.8.27+117`，目视确认系统通知已开启时首页零打扰、关闭 Windows 通知时的细分原因提示（应用级／全局／组策略）、一键跳转 `ms-settings:notifications`、设置页 `已开启`/`未开启` 徽章及无矛盾的桌面通知面板。
  - **正式发布 `v1.8.27`：** 上述确认后触发 `publish_platform_release.yml`（`run_id: 46804136380`），并在正式发布后独立下载 Windows 正式安装器复验运行中覆盖升级与更新检查。

### 12 月 2 日 · build 115 系统通知权限简化（默认需开、一键允许、误拒分步恢复指引）

- **源码与交互优化（已合入 `main` · `f1b416e`）。**
  - **移除三选复杂度、默认全量系统通知：** 删除 `NotificationAccessChoice` 及移动端／桌面端全部「始终允许／使用时允许／本次允许」按钮，启动期无条件确保 `NotificationDeliveryScope.always`（兼容清理 build 114 遗留状态）；当系统通知已开启时首页与编辑页零横幅打扰。
  - **一键允许与误点拒绝分步指引：** `NotificationPermissionPolicyNotifier.enableNotifications()` 在 Android／iOS／macOS 一键呼起系统原生授权弹窗；若用户误点拒绝或系统不再弹窗，自动置位 `deniedAfterAttempt` 并就地切换为醒目恢复卡片，清晰呈现对应平台分步路径（Android `系统设置 → 应用 → 别忘了（DontForget）→ 通知 → 开启「所有通知」开关`、iOS／macOS `系统设置 → 通知 → 别忘了（DontForget）→ 开启「允许通知」`、Windows `Windows 设置 → 系统 → 通知 → 开启顶部「通知」总开关并允许 DontForget`）及一键「前往系统通知设置」与「再次请求权限」入口；在 Windows 上当系统 Toast 关闭时一键直达 `ms-settings:notifications` 并支持「重新检测」；从系统设置返回应用时自动刷新并重试待发提醒。
  - **设置页与修复页同步精简：** `NotificationPermissionPanel` 移除三选模式芯片，改为展示 Windows 桌面通知实时状态、未授权／误拒时的平台分步指引卡片及「前往系统通知设置」快捷按钮，且点击「刷新状态」联动刷新策略状态。
- **自动化测试（本地与 CI 均通过）。** 固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 工程门禁（含无障碍静态检查）`187` 通过、`6` 项 macOS 跳过、`0` 失败；Flutter 全量回归 **`2,786` 通过、`20` 项 Windows 平台跳过、`0` 失败**（其中 `test/notification_permission_policy_test.dart` 12 项覆盖默认放行、一键允许、误拒指引、Windows 探测、三语与 `320px + 2.0x` 无溢出）；GitHub Ubuntu 与 Windows 双端质量检查均一次通过。
- **GitHub 五平台候选制品（已构建并全量核验）。** 主线 `f1b416e` 的 [Build 115 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46775125385) 全部 7 个作业通过（初次 Android 作业因 runner 下载 Gradle 网络瞬时失败，同提交 `rerun-failed-jobs` 一次通过）。独立核对 5 平台 8 份包：Windows 安装器 `13,480,361 B`、便携包 `15,852,732 B`；Android ARM64 APK `10,636,935 B`、通用 APK `29,470,482 B`、AAB `63,143,884 B`（三包均验证固定发行证书 `3db49656...`）；Linux tar.gz `12,774,153 B`；iOS unsigned IPA `11,006,842 B`（主应用与两个扩展均为 `1.8.27 (115)`）；macOS unnotarized ZIP `25,596,886 B`（通用 `arm64`/`x86_64`）。[制品核验回执](benchmarks/github-candidate-115-2026-12-02.json)
- **Windows 本地与 GitHub CI 候选验收（均已通过）。** 本地候选完成从运行中 `1.8.27+114`（`PID 38052`）到 `1.8.27+115`（`PID 11844`）零强杀运行中覆盖升级；GitHub CI 候选包已从可见运行态（`PID 39832`）零强杀覆盖升级，Inno 日志确认经 `Local\DontForget.GracefulUpgradeExit` 优雅释放单实例锁退出、退出码 `0`、`27/27` 载荷哈希一致，开始菜单重开（`PID 6100`）可见主窗且零错误日志，安装前后与重开后 34 条事项、10 条媒体记录、10 份外部录音、1 条设置及 1 项 DPAPI 凭据 100% 一致。[Windows CI 覆盖回执](benchmarks/windows-upgrade-115-ci-2026-12-02.json)
- **Pixel 8 Pro GitHub CI 候选验收与误拒恢复闭环实测（已通过）。** 导出升级前 DFBK2 备份后，以固定证书 ARM64 `1.8.27+115` 从 `1.8.27+114` 同签名覆盖升级并冷重开（`scoped_runtime_errors: 0`）。升级前后 DFBK2 核对 30 条事项、8 条媒体记录、8 份附件与设置完全一致，Keystore 密钥保留。真机实测完整闭环：① 已授权状态首页零横幅、设置页无任何三选按钮；② 撤销 `POST_NOTIFICATIONS` 重开后，首页立即出现单按钮「一键允许通知」；③ 点击后成功拉起 Android 原生权限弹窗；④ 模拟误点「不允许」后，横幅即时切换为「系统通知权限未开启」及 Android 精确路径指引与「前往系统通知设置」「再次请求权限」；⑤ 点击「前往系统通知设置」直达 `com.android.settings/.Settings$AppNotificationSettingsActivity`；⑥ 恢复权限并返回应用后，横幅自动刷新消失；⑦ 「关于与更新」显示 `1.8.27 (115)`。[Pixel CI 覆盖回执](benchmarks/pixel-upgrade-115-ci-2026-12-02.json)
- **剩余待执行阶段（未执行）。**
  - **iPhone 同身份实机覆盖验收：** 当前 Windows 宿主机未枚举到 USB iPhone；待连接 iPhone 后通过 `ios_device_candidate.yml`（或 AltStore 使用已核验的 `DontForget_iOS_unsigned_v1.8.27.ipa`）执行覆盖与 USB 数据回读验收，并实测 iOS 一键允许、误拒分步指引与 `app-settings:` 跳转。
  - **Windows 真实桌面交互目视确认：** 由用户在真实桌面上打开已安装的 `1.8.27+115`，目视确认系统通知已开启时首页零打扰、关闭 Windows 通知时的分步提示与一键跳转 `ms-settings:notifications`、页内标记完成静默化及「内容管理」数据库压缩界面。
  - **正式发布 `v1.8.27`：** 上述确认后触发 `publish_platform_release.yml`（`run_id: 46775125385`），并在正式发布后独立下载 Windows 正式安装器复验运行中覆盖升级与更新检查。

### 12 月 2 日 · build 114 移动端与桌面端使用期系统通知权限三选流程

- **源码与架构（已合入 `main` · `b74d689` + `dfb63bd`）。**
  - **设备级通知策略隔离存储：** `DeviceWindowPreferencesStore` 新增 `device-notification-policy.json` 原子读写与校验（仅持久化 `'always'`／`'whileUsing'`；选择「本次允许」时落盘 `null`，仅在当前启动会话内生效并在下次启动重新询问），不修改 SQLite schema 17、不进入 DFBK2 业务备份，并在 `DatabaseLocationMigrator` 中纳入数据目录迁移清单。
  - **投递作用域与桌面／移动端生命周期联动：** `NotificationService` 新增 `NotificationDeliveryScope`（`always`／`whileUsing`）与 `setAppActive`；`whileUsing` 取消后台原生系统通知调度、仅保留应用内到期流并在 Windows 隐藏至托盘时抑制系统 Toast；`app.dart` 与 `app_desktop_lifecycle.dart` 联动前后台与托盘显隐状态并在恢复前台时刷新系统通知授权快照。
  - **跨平台系统通知设置桥接与 Windows Toast 探测：** Android `MainActivity.kt` 新增 `com.yarnway.dontforget/system_settings` 通道（`Settings.ACTION_APP_NOTIFICATION_SETTINGS` 及应用详情页降级）；`SystemNotificationSettings` 覆盖 Android、iOS（`app-settings:`）、macOS（`x-apple.systempreferences:com.apple.Notifications-Settings.extension`）与 Windows（`ms-settings:notifications` 及 WinRT `ToastNotificationManager.Setting` 状态探测）。
  - **使用期三选引导 UI 与多语言：** 新增中／英／日三语 `notification_permission_prompt_strings.dart` 与 `NotificationPermissionPromptBanner`／`NotificationAccessModeSection`，提供「始终允许」「使用时允许」「本次允许」及阻塞时一键「系统通知设置」，接入首页顶部非阻塞引导条（键盘收起／非工具态显示，新增定时提醒时自动重新唤出）、事项编辑页定时区以及设置页／修复页的「系统通知」面板。
- **自动化测试（本地与 CI 均通过）。** 固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 工程门禁（含无障碍静态检查）`187` 通过、`6` 项 macOS 跳过、`0` 失败；新增 `test/notification_permission_policy_test.dart` 16 项单元与组件测试；全量 Flutter 回归在本地及 GitHub Ubuntu／Windows 双端质量检查均全部通过（初次 CI `#46684560598` 捕获 Windows runner 8.3 短路径 `RUNNER~1` 导致 3 项租约测试路径未规范化，`dfb63bd` 修复后全量零失败）。
- **GitHub 五平台候选制品（已构建并全量核验）。** 主线 `dfb63bd` 的 [Build 114 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46689505081) 全部 7 个作业一次通过。独立下载并核对 5 平台 8 份包：Windows 安装器 `13,482,780 B`、Windows 便携包 `15,854,326 B`、Android ARM64 APK `10,640,431 B`、Android 通用 APK `29,479,738 B`、Android AAB `63,161,577 B`（三包均验证固定发行证书 `3db49656...`）、Linux tar.gz `12,776,029 B`、iOS unsigned IPA `11,003,979 B`（主应用与两个扩展均为 `1.8.27 (114)`）、macOS unnotarized ZIP `25,596,708 B`（通用 `arm64`/`x86_64`）。[制品核验回执](benchmarks/github-candidate-114-2026-12-02.json)
- **Windows 本地与 GitHub CI 候选验收（均已通过）。** 本地候选完成从运行中 `1.8.27+113`（`PID 26308`）到 `1.8.27+114` 的零强杀运行中覆盖升级；GitHub CI 候选包已从可见运行态（`PID 34520`）零强杀覆盖升级，Inno 日志确认经 `Local\DontForget.GracefulUpgradeExit` 优雅释放单实例锁退出，安装退出码 `0`、`27/27` 载荷逐字节一致，开始菜单重开（`PID 38048`）确认可见主窗 `FLUTTER_RUNNER_WIN32_WINDOW`（标题 `DontForget`）、零崩溃日志，重开前后 34 条事项、10 条媒体记录、10 份外部录音、1 条设置、受保护快照与 1 项 DPAPI 凭据 100% 一致。[Windows CI 覆盖回执](benchmarks/windows-upgrade-114-ci-2026-12-02.json)
- **Pixel 8 Pro GitHub CI 候选验收与通知三选实机测试（已通过）。** 导出升级前 DFBK2 备份后，使用固定证书 ARM64 `1.8.27+114` 从 `1.8.27+113` 同签名覆盖安装并正常冷重开（`scoped_runtime_errors: 0`）。升级前后 DFBK2 核对 30 条事项、8 条媒体记录、8 份附件与设置完全一致，系统安全存储模型密钥保留。实机验证：首页顶部单行清晰呈现「始终允许」「使用时允许」「本次允许」三选引导条；点击「始终允许」后引导条即时收起并持久化；进入「设置 → 通知与提醒」确认显示 `本设备授权方式: 始终允许（后台与锁屏也会提醒）` 与三选模式切换区；点击「系统通知设置」成功跳转 Android 原生应用通知设置页（`com.android.settings/.Settings$AppNotificationSettingsActivity`）；「关于与更新」确认 `1.8.27 (114)`。[Pixel CI 覆盖回执](benchmarks/pixel-upgrade-114-ci-2026-12-02.json)
- **剩余待执行阶段（未执行）。**
  - **iPhone 同身份实机覆盖验收：** 当前 Windows 宿主机未枚举到 USB iPhone；待连接 iPhone 后通过 `ios_device_candidate.yml`（或 AltStore 使用已核验的 `DontForget_iOS_unsigned_v1.8.27.ipa`）执行覆盖与 USB 数据回读验收，并实测 iOS 通知三选引导与 `app-settings:` 跳转。
  - **Windows 桌面交互目视确认：** 由用户在真实桌面上打开已安装的 `1.8.27+114`，目视确认首页通知三选引导条、设置页「系统通知设置」（`ms-settings:notifications`）跳转、当前页面标记完成静默化及数据库压缩界面。
  - **正式发布 `v1.8.27`：** 上述确认后触发 `publish_platform_release.yml`（`run_id: 46689505081`），并在正式发布后独立下载 Windows 正式安装器复验运行中覆盖升级与更新检查。

### 12 月 1 日 · build 113 源码重构、性能优化、页内完成静默化与体积／存储治理

- **源码与架构模块化（已合入 `main` · `18c3e2e`）。**
  - **模型与热路径服务：** 优化 `StoredJson`、`TaskDetails`（含修复泛型空列表 `const []` 推断为 `List<Never>` 的回归缺陷）、`Reminder`（跨 `copyWith` 保留缓存 `details`、新增零分配 `samePersistedState`）、`DynamicUrgencyService`（无变更心跳零分配）、`TaskSearchIndex`（复用 `subTasksView`）与 `BackupInspector`（流式 SHA-256、单次解码）。将 `lan_sync_service.dart` 拆分为 `lan_sync/{lan_sync_models,lan_sync_network,lan_sync_merge}.dart`，并修复用药完成同步将 `dose_taken_at` 误写至 `TaskDetails` 顶层而非 `data` 字段的缺陷。
  - **AI 与状态层解耦：** 将 `llm_service.dart` 拆分为 `services/ai/{openai_chat_client,llm_error_formatter,local_endpoint_prober,llm_task_parser}.dart`，使 `multi_agent_service.dart` 与 `study_plan_service.dart` 复用统一协议层；拆分 `providers.dart`（独立 `database_provider`/`settings_provider`/`media_records_provider`/`focus_context_providers` 及三个 `RemindersNotifier` mixin）、`home_controller.dart`（语音／媒体捕获 mixin、O(1) 索引查询、大图 `Isolate.run` Base64 编码）与 `app.dart`（桌面生命周期与平台路由拆分，并将 `DatabaseHelper.instance` 硬编码改为 Riverpod DI）。
  - **大体积 UI 拆分、重建收敛与页内完成静默化：** 提取纯 Dart 投影模块 `task_workspace_projection.dart`；拆分 `task_card.dart`、`home_screen.dart`、`input_bottom_bar.dart`、`task_detail_screen.dart`；将 `task_detail_screen.dart` 与 `task_reader_screen.dart` 中关联任务标签的整表监听收窄为按 ID 粒度的 `.select((m) => m[id])`；移除当前页面标记完成时的应用内弹窗通知（任务卡片、情境摘要页、页内到期提醒条），保留异常／同步失败告警与系统外部通知动作反馈。
  - **数据库压缩与运行期存储治理：** 在严格保持 SQLite schema 17、回滚日志模式（`DELETE`）且不创建 `sqlite_stat1` 的前提下，新增 `DatabaseHelper.inspectStorageStats` / `compactDatabase`（空闲页 > 0 时执行 `VACUUM`）；新增 `StorageHygieneService` 启动期保守清理过期临时录音、备份检查／导出缓存（严格豁免 `recovery-*`/`schema-upgrade-*`/`pre-migration-*`/镜像库/`ha_snapshot.json` 与活跃导出目录）；清理已完成事项后自动触发压缩，并在内容管理面板提供数据库占用统计与一键压缩入口（中／英／日三语）。
  - **跨平台安装包与仓库体积优化：** 五平台发布脚本统一启用 `--obfuscate --split-debug-info`；Windows Release 启用 MSVC `/Gy /Gw /OPT:REF /OPT:ICF /INCREMENTAL:NO`；Android 20 张 `mipmap-*` 图标转为无损 WebP（`-87,441 B`）；Android／macOS／iOS 构建剔除未使用的 Windows `app_icon.ico` 与 `packages/record_web`（macOS 剔除后保留完整重签与 `codesign --verify --deep --strict`）；删除仓库中 7.32 MB 废弃 `windows_redist/` 2015 UCRT 目录。
  - **静态分析规范化：** `analysis_options.yaml` 增补 `cancel_subscriptions`、`prefer_const_declarations`、`use_super_parameters`、`unawaited_futures` 并清零全仓告警。
- **自动化测试（本地与 CI 均通过）。** 固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 门禁 `187` 通过、`6` 项 macOS 跳过、`0` 失败；Flutter 全量回归 **`2,774` 通过、`20` 项 Windows 平台跳过、`0` 失败**；GitHub Ubuntu 与 Windows 双端质量检查均通过。
- **GitHub 五平台候选制品（已构建并全量核验）。** 主线 `18c3e2e` 的 [Build 113 主线 CI](https://github.com/yarnway/dontforget/actions/runs/46640246231) 全部通过（初次 Android 作业因上游 `libsqlite3.x64.android.so` 瞬时下载哈希不一致失败，同一提交 `rerun-failed-jobs` 后一次通过）。独立下载并核对 5 平台 8 份包，Android 三包均匹配固定发行证书，iOS 主应用与两个扩展均为 `1.8.27 (113)` 且已剔除 `app_icon.ico`／`record_web`，macOS 保留有效签名且已剔除冗余资源。全部平台均较 `v1.8.26+112` CI 包净减重：Windows 安装器 `-35,063 B`（`13,471,519 B`）、Windows 便携包 `-67,445 B`（`15,837,737 B`）、Android ARM64 APK `-128,856 B`（`10,618,331 B`）、Android 通用 APK `-226,000 B`（`29,419,554 B`）、Android AAB `-358,677 B`（`63,036,932 B`）、Linux tar.gz `-54,928 B`（`12,759,644 B`）、iOS IPA `-83,302 B`（`10,991,191 B`）。[制品核验回执](benchmarks/github-candidate-113-2026-12-01.json)
- **Windows 本地与 GitHub CI 候选验收（均已通过）。** 本地候选已完成两轮运行中覆盖（`1.8.26+112 PID 34440 → 1.8.27+113` 及加入页内完成静默化后的 `PID 35656 → 11704`）；GitHub CI 候选包已从可见运行态（`PID 30044`）零强杀覆盖升级，Inno 日志确认经 `Local\DontForget.GracefulUpgradeExit` 正常释放单实例锁退出，安装退出码 `0`、`27/27` 载荷逐字节一致，开始菜单重开（`PID 28604`）确认可见主窗 `FLUTTER_RUNNER_WIN32_WINDOW`（标题 `DontForget`）、零崩溃日志，重开前后 34 条事项、10 条媒体记录、10 份外部录音、1 条设置、受保护迁移快照与 1 项 DPAPI 凭据 100% 一致。[本地回执](benchmarks/windows-upgrade-113-local-2026-12-01.json) · [CI 覆盖回执](benchmarks/windows-upgrade-113-ci-2026-12-01.json)
- **Pixel 8 Pro GitHub CI 候选验收（已通过）。** 从 `1.8.26+112` 导出升级前 DFBK2 备份后，使用固定证书 ARM64 `1.8.27+113` 同签名覆盖安装并正常冷重开（`scoped_runtime_errors: 0`）。升级前后 DFBK2 核对 30 条事项、8 条媒体记录、8 份附件与设置（仅排除本次验证产生的 `lastPortableBackup`）完全一致，腾讯云语音识别与系统安全存储模型配置均保留；实机确认「关于与更新」显示 `1.8.27 (113)`、「内容管理」扫描后正常呈现 `数据库占用 64.00 KiB，可回收约 0 B` 与「压缩数据库」按钮。[Pixel CI 覆盖回执](benchmarks/pixel-upgrade-113-ci-2026-12-01.json)
- **剩余待执行阶段（未执行）。**
  - **iPhone 同身份实机覆盖验收：** 当前 Windows 宿主机未枚举到 USB iPhone；待连接 iPhone 后通过 `ios_device_candidate.yml`（或 AltStore 使用已核验的 `DontForget_iOS_unsigned_v1.8.27.ipa`）执行覆盖与 USB 数据回读验收。
  - **Windows／Pixel 桌面与移动交互目视确认：** 由用户确认当前页面标记完成无应用内弹窗通知的手感及数据库压缩界面。
  - **正式发布 `v1.8.27`：** 上述确认后触发 `publish_platform_release.yml`（`run_id: 46640246231`），并在正式发布后独立下载 Windows 正式安装器复验运行中覆盖升级与更新检查。

### 12 月 1 日 · README 更新与阶段 49 同步复验

- **项目说明。** README 补充开发初衷，更新至当前正式版下载入口。用 build 112 对应的 Flutter 界面和隔离的合成数据重新渲染 5 张截图，包含桌面浅色和深色、移动端事项详情、转写编辑和学习计划。截图为控件渲染，发行包沿用已验收的 build 112。[README](../README.md)
- **自动化。** 局域网同步、分享草稿和附件相关测试 63 项通过。另在同一版本的两份独立临时数据库验证双向传输附件、重复同步保留冲突、显式采用后收敛为零差异。
- **实机。** Windows 到开启局域网共享的 iPhone 验收版读到 HTTP 200；探测只查询服务状态。后续使用隔离数据复验真实设备的配对、附件和差异处理，分别记录 Windows、Pixel 和 iPhone 的结果。

### 12 月 1 日 · 阶段 49 真机同步与旧测试目录清理

- **Windows／Pixel 8 Pro。** 用 build 112 的局域网服务和独立 Windows SQLite 库，与 Pixel 新装的独立验收身份在同一 Wi-Fi 上配对。双向同步两条合成事项和两份附件，附件逐字节校验通过。重复同步保留标题和备注冲突，在 Pixel 界面确认采用对端内容后，下一次同步为零差异。ADB 仅用于页面操作和读回。[实机回执](benchmarks/stage49-device-sync-112-2026-12-01.json)
- **iPhone。** 独立同步验收 IPA 已构建核对。同步时 Windows 临时对端收到 21 条与原 iPhone 备份匹配的事项，已停止临时服务并将临时库、快照及配对文件移入回收站。Pixel 未参加这次交换。USB 确认实际使用的是原验收版，原 21 条事项和原媒体记录一致。用户实测两份测试附件可打开，并报告将三条测试事项移入回收站，USB 读回尚未确认其入站，其他 31 条事项、媒体和设置在两次清理核对之间一致。独立身份待验收。[独立候选 CI](https://github.com/yarnway/dontforget/actions/runs/46600615383)
- **AI。** DeepSeek 在账户余额恢复后返回 HTTP 200。一次简化探测返回了无效 JSON。随后用应用的严格模型路由和合成中文输入，成功解析一条带提醒时间的事项，未使用备用模型。
- **本地清理。** D 盘根目录的 `df95`、`df96`、`df97`、`dfvoice98qa`、`df98` 和 `df99` 已移入回收站。未提交的源文件改动已记录为本机受限恢复补丁。清理了九条已合入 GitHub `main` 且未被工作树占用的本地分支。
- **iPhone 结项复核。** USB 复读仍只识别到原验收版，三条测试事项仍在当前库中，回收站状态未通过读回确认。独立 IPA 使用不同文件名，本机确认临时下载可返回完整文件，用户侧扫码下载未成功。应用户要求结束本轮，关闭临时下载，移入回收站的文件包括临时 IPA 副本和二维码。本轮结项未启动新的同步服务。[结项回执](benchmarks/stage49-device-sync-112-2026-12-01.json)

本机固定 Flutter 3.44.9 下，备份、恢复、窗口和更新服务专项 101 项通过，通知协议、路由和关于页专项 107 项通过。两组均无失败。阶段 46 的 USB 项按实际开发阻塞处理。下方为各阶段证据和历史执行记录，以上表格为当前排序。

本轮在 build 94 实机发现组合态下发送按钮显示为可用。工作区修复为组合期间禁用、确认候选后恢复。录入、工作区和快捷记录定向 75 项通过，静态分析零问题。修复归属工作区源码，随下一次阶段交付验证发行包及实装。

### 11 月 23 日 · Windows 全局快捷记录重试

- **源码**　关闭快捷键设置写入失败后，「重试」沿用关闭操作。开启遇到占用后可重试开启。应用启动读取设置失败时，重试重新读取并应用已保存的选择。
- **自动化**　修复前从设置面板复现关闭失败后误写开启。修复后，本机固定 Flutter 3.44.9 下，快捷记录、输入法、托盘文案和升级退出定向 32 项通过，静态分析无问题。Windows 原生独立夹具 1 项通过，验证操作系统快捷键的占用冲突、释放、重新注册及过期消息过滤。
- **安装包与本机实装**　公开及本机已安装版本为 `1.8.23 (94)`。本次修复留在工作区，下一候选包需验证快捷键设置重试、真实快捷唤起，以及既定的运行中覆盖升级和数据保全。

### 11 月 23 日 · Windows 本机候选 build 95 覆盖升级与活动桌面

- **源码与自动化**　候选为 `5da98d6` 加工作区中文组合态和快捷键重试两处修复。在隔离编译目录将版本设为 `1.8.24+95`。固定 Flutter 3.44.9，定向回归 37 项通过。
- **安装包**　Inno Setup 安装器和便携 ZIP 已生成，来源补丁、版本与 SHA-256 已核对。公开发行仍为 build 94。
- **运行中覆盖安装**　关于页打开时首次正常关闭失败，退出码 `5` 并回滚。旧版程序、业务字段和凭据读回一致。回首页后保持同一旧进程运行，再次备份并发起安装。日志记录进程正常释放单实例互斥锁，安装退出码 `0`。27 个载荷文件全部与候选包一致。SQLite schema 17 完整性检查通过，普通入口新进程重开前后 7 条事项、0 条媒体记录、1 条设置的全部字段及 1 项 DPAPI 凭据一致。[升级回执](benchmarks/windows-upgrade-95-local-2026-11-23.json)
- **本机界面**　`Ctrl+Alt+Space` 从资源管理器恢复原先隐藏的 DontForget 窗口并聚焦首页输入。原生拼音组合期间发送禁用，确认候选再回车保存一条本地备忘。用户从托盘右键菜单执行「退出」，冷重开读回同一条测试记录，原有字段一致。正式版显示「已是最新发布版」，候选版显示「当前版本高于发布版」，均读回公开版本 `1.8.23 (94)`。
- **Toast**　用户开启通知后，合成事项在 `16:02` 由运行中的应用投递。Windows 通知历史确认标题与独立正文、协议激活及「完成」「延后」两个动作。用户从通知中心点击「完成」，数据库读回合成事项完成且提醒修订号由 1 变为 2，原有业务字段逐项一致。快捷记录偏好和输入模式已恢复。[活动桌面回执](benchmarks/stage47-windows-95-2026-11-23.json)
- **搜索页对齐**　搜索框沿用首页最大内容宽度，返回和清除按钮并入搜索框，结果区域与提醒条、录入区对齐。390、900、1244 和 1440 逻辑像素验证左右边缘一致，105 项定向测试通过，静态分析无问题。改动位于工作区，待随下一候选验证实装。

### 11 月 23 日 · build 96 实装和备份回归

- **源码与自动化**　build 96 使用 `5da98d6` 加两处输入和快捷键修复及搜索页对齐。沿用 Flutter 3.44.9 和锁文件。现有 105 项布局与交互测试通过，本轮补做数据保护 173 项和两组 16 MiB 备份往返。[备份回执](benchmarks/stage48-streaming-backup-2026-11-23.json)
- **安装包与本机升级**　旧 build 95 的 27 个已安装文件与先前包一致。核对新包来源、摘要和版本，再备份最新业务数据和凭据。旧进程保持运行并由安装器正常关闭，退出码 `0`，无强关。新版 27 个载荷一致，常规重开后 schema 17 完整，8 条事项（含 1 条已完成的验收事项）、0 条媒体记录、1 条设置和 1 项 DPAPI 凭据逐项核对通过。[升级回执](benchmarks/windows-upgrade-96-local-2026-11-23.json)
- **本机界面与设备**　普通窗口和最大化窗口均确认搜索框、结果卡片与底部录入区对齐，清除保留焦点，返回正常。含提醒条的四区域对齐有控件几何测试。Toast 完成状态在覆盖和重开后仍有效。Pixel 8 Pro 经 ADB 读回正式包 `1.8.23+94`，本机未枚举到 iPhone。

### 11 月 23 日 · Windows 阶段集成验收

- **源码与自动化**　工作区产品补丁 SHA-256 与本机 build 96 来源一致。固定 Flutter 3.44.9，严格 SDK 校验通过，静态分析零问题。全量 Flutter 2730 项通过／20 项跳过，Python 186 项通过／6 项跳过，均无失败。Python 首次完整运行在测试恢复 Windows 环境变量后丢失空 Git 覆盖值，隔离该进程的无关覆盖项后全量重跑通过。[集成回执](benchmarks/windows-stage47-integration-2026-11-23.json)
- **本机与设备**　build 96 关闭主窗后后台存活，从普通入口重获同一窗口，系统托盘「显示窗口」仍待实际点击。Pixel 正式包语音设置页读回腾讯云转写关闭、三个凭据字段为空，等设备端配置后继续。iPhone 尚未枚举。
- **安装包与交付**　本轮沿用 build 96 已归档的本机运行中覆盖证据。主线提交不增加版本号，公开发行继续为 build 94。后续 CI 制品与正式安装验证分别记录。

### 11 月 23 日 · Pixel 云服务配置与真实转写

- **源码与自动化**　云模型预设继续提供公开服务地址和模型，凭据通过应用设置安全存储。主模型和高级模型配置页的密钥字段禁用输入法个性化学习。本机固定 Flutter 3.44.9，设置、凭据、语音和 AI 模型配置定向 134 项通过，静态分析无问题。
- **设备**　Pixel 8 Pro 正式版 `1.8.23 (94)` 已保存可编辑的 DeepSeek 和腾讯云配置。DeepSeek 官方模型列表鉴权成功，包含 `deepseek-flash`。腾讯云 AppID 由 CAM 只读接口获得，应用启用实时转写。真实麦克风识别合成中文短语，松手前有实时结果，松手后进入「编辑文字」并核对样本。测试草稿已清空，麦克风权限已恢复，两项设备配置在应用重开后均读回。
- **安装包与主线**　云服务源码变更留在工作区，设备端配置只应用于 Pixel。此前主线 [`cff0bf5` 构建](https://github.com/yarnway/dontforget/actions/runs/45191277272) 的 Linux 作业首次在 Ubuntu 依赖安装期间达到 12 分钟上限。重跑通过，两项分析测试与五平台构建全部成功。独立下载五份 CI 归档，核对归档 SHA-256、同一源码与版本、8 个制品的摘要。两份 APK 和 AAB 的签名与固定发行证书一致，iOS IPA 的应用与提醒扩展版本一致。CI 候选仍为 `1.8.23+94`，本轮只做制品核对，实装和正式发行归原有版本。[验收记录](benchmarks/stage47-cloud-providers-2026-11-23.json)

### 11 月 23 日 · Windows build 97 候选覆盖与数据保全

- **源码与自动化**　将候选版本设为 `1.8.24+97`，纳入 Windows 搜索对齐、中文输入停留在组合态时禁发、快捷记录设置重试、模型密钥字段保护。隔离构建源码补丁与工作区代码、锁文件一致。Flutter 3.44.9 严格检查通过，静态分析无问题，Flutter 2730 项通过／20 项跳过，Python 186 项通过／6 项跳过。Python 首次拾取系统 Flutter 3.47.2 导致一项工具链检查失败，切换到固定 SDK 后全量重跑通过。
- **安装包与本机升级**　独立核对 build 97 安装器、便携包、内置 SQLite 摘要和已装 build 96 的 27 个载荷。最新数据和凭据备份后，安装器正常关闭托盘隐藏态的旧进程，退出码 `0`。实装 27/27 文件一致，安装及普通重开后 SQLite schema 17 完整，全部业务字段和 1 条 DPAPI 凭据与备份一致。[升级回执](benchmarks/windows-upgrade-97-local-2026-11-23.json)
- **设备与发行**　Windows 本机候选与后续 GitHub 制品分开验收。Pixel 仍为正式版 build 94，ADB 可用。iPhone USB 预检完成，设备列表为空。Windows 托盘「显示窗口」菜单动作仍待实际点击。
- **Pixel 升级前准备**　应用导出 DFBK2 普通备份并留存权限受限的本机恢复副本。校验传输摘要、schema 17、3 条事项、1 条媒体记录、1 条设置和附件摘要，确认快照排除云服务密钥。安装 GitHub 候选前再次读取当前设备状态，有新增数据时重新备份。

### 11 月 24 日 · build 97 GitHub 制品与 Windows／Pixel 实机验收

- **CI 与制品**　固定提交 `e75a219` 的 Android 作业首次在 Maven Central 下载 Kotlin 依赖时收到 `429`，同一提交重跑通过。两项分析测试和五平台构建均成功。独立核对 8 个包的来源和摘要、两个 APK 与 AAB 的固定签名、iOS 应用与提醒扩展版本。发布准备脚本的本地制品核对通过。[构建运行](https://github.com/yarnway/dontforget/actions/runs/45204082717)
- **Windows**　从可见运行态的本地 build 97 正常覆盖 GitHub build 97，核对备份、27 个载荷、业务字段与 DPAPI 凭据。用户从系统托盘点击「显示窗口」，同一进程及窗口恢复。用户点击独立合成 Toast 的正文，确认打开预期测试事项详情。[实机回执](benchmarks/windows-upgrade-97-ci-2026-11-24.json)
- **Pixel**　从正式版 build 94 备份后同签名覆盖 build 97。任务、附件、设置和冷重开后的 DeepSeek、腾讯云配置均通过核对。首次语音样本首字缺失，调整播放时序后实时预览与最终编辑框均取得完整短语。测试草稿已清空并恢复麦克风权限。[实机回执](benchmarks/pixel-upgrade-97-ci-2026-11-24.json)

### 11 月 24 日 · build 98 语音编辑布局

- **源码与自动化**　去掉语音编辑框可见标题，收紧工具区留白。识别未完成时保留短提示，编辑框仍有读屏名称。「保留草稿」「发送原语音」「发送」及输入法组合态沿用既有交互。96 项定向回归通过，静态分析无问题。
- **Windows 安装包与本机**　核验本地 build 98 安装器与便携包。从可见运行态的 GitHub build 97 正常覆盖，验证最新备份、27 个安装文件、业务字段、DPAPI 凭据和普通重开。
- **Pixel 实机**　安装隔离 QA 包，使用生产编辑组件与模拟识别结果，在 Pixel 验证识别完成和识别未完成两个界面，并实测编辑和发送控件。两种状态均无「核对文字」标题，只有识别未完成时出现短提示。测试包已清理，生产身份仍为 GitHub build 97。[验收回执](benchmarks/voice-editor-98-2026-11-24.json)

### 11 月 24 日 · Android／iOS 语音编辑框清空退出

- **源码**　移动端弹框移除工具栏、关闭按钮和外层背景卡片。编辑框和两个等宽发送按钮直接对齐。用户主动删去最后一个字符会关闭并丢弃文字，识别结果起初为空时仍可发送原语音。编辑框保留读屏名称和识别未完成时的读屏提示。
- **自动化与设备**　Flutter 3.44.9 下 99 项定向测试通过，静态分析无问题。测试覆盖 Android／iOS 路径、输入法组合态、小屏和大字号。Pixel 隔离 build 99 以真实编辑组件和模拟识别结果验证两种状态，并用系统键盘删除全部字符验证关闭。隔离包已清理，主应用版本未改动。iPhone 仍待接入。[验收回执](benchmarks/mobile-voice-editor-clear-2026-11-24.json)
- **全量回归**　清空退出流程在显式设定 Windows CI 参数后的全量测试 2733 项通过、20 项跳过。初次并行测试中两项通知用例达到 30 秒上限，单独复跑通过。去掉外层背景卡片后，99 项相关定向测试和静态分析复跑通过。
- **Windows 本地候选**　先从可见运行的 GitHub build 98 正常覆盖本地 build 99，再对去卡片的最终包执行同版本运行中覆盖。增量打包曾带入 Flutter 测试清单，已在打包时剔除并由安装器清理已装副本。最终 27 个载荷、最新备份、业务字段、DPAPI 凭据和普通重开核对通过。Python 186 项通过、6 项跳过。

### 11 月 24 日 · build 98 GitHub 制品与 Windows／Pixel 实机验收

- **Windows**　从可见运行中的本地 build 98 正常覆盖 GitHub build 98，记录安装器退出码 `0` 和旧进程优雅释放。备份、27 个已安装文件、全部业务字段、DPAPI 凭据及普通重开核对通过。
- **Pixel**　从 build 97 重新导出备份，再覆盖固定发行证书签名的 build 98。安装 APK 与制品摘要一致，任务、附件、设置、冷重开和两项云配置通过核对。[实机回执](benchmarks/build98-ci-device-acceptance-2026-11-24.json)
- **其它平台**　iOS 未签名 IPA 的应用与提醒扩展版本验证通过。Linux 两次构建均在 Ubuntu 依赖安装时触及 12 分钟上限。从 build 99 起将慢速托管镜像指向 Ubuntu 官方归档地址，依赖步骤上限提高至 20 分钟，效果归下一次 CI 验证。[构建运行](https://github.com/yarnway/dontforget/actions/runs/45309973028)

### 11 月 24 日 · iPhone USB 恢复及升级前快照

- **设备与数据**　通过 Windows 上的既有 USB 配对读回验收版 `1.8.11+81`，签名应用身份与此前验收一致。已保存 `Documents` 和偏好设置的权限受限快照。SQLite 一致性副本通过完整性与逐行核对，包含 4 条事项、1 条媒体记录和 1 条设置，另核对 2 个媒体文件的摘要。设备钥匙串留待续签与升级后的实机验证。
- **启动状态**　旧验收版与 AltStore 起初均提示「不再可用」。AltServer 覆盖 AltStore 后，用户在手机上信任自己的开发者身份，为旧验收版续签并确认能打开。USB 读回仍为 `1.8.11+81` 且签名应用身份一致。SQLite 全部业务字段、媒体文件和偏好设置一致，通知日志仅更新发送尝试时间和次数。[AltStore 续签说明](https://faq.altstore.io/altstore-classic/altserver)
- **候选制品**　build 99 主线 CI 通过后，已构建并独立校验既有验收身份 IPA 的应用、提醒扩展身份、实际版本和摘要。[iPhone 验收包构建](https://github.com/yarnway/dontforget/actions/runs/45320351982)
- **签名覆盖与启动**　复核覆盖前最新 USB 快照后，使用原账号在 AltStore 签名覆盖。用户打开应用并确认关于页 `1.8.24 (99)`。独立 USB 读回同一签名应用身份和实装版本。SQLite 前后完整，全业务字段、Documents 里的附件和应用偏好设置逐项一致。待重开与功能验收。[验收回执](benchmarks/build99-device-acceptance-2026-11-24.json)

### 11 月 24 日 · build 99 GitHub 制品与 Windows 运行中覆盖

- **CI 与制品**　提交 `9cdad1d` 的两项分析测试及五平台构建全部成功。Linux 依赖安装通过。已核对五份归档摘要、四个发行平台的 18 个候选文件、两份 APK 和 AAB 的发行证书，以及普通 iOS IPA 的应用和提醒扩展版本。[主线运行](https://github.com/yarnway/dontforget/actions/runs/45316783789) · [验收回执](benchmarks/build99-device-acceptance-2026-11-24.json)
- **Windows**　从可见运行的本地 build 99 备份后覆盖 GitHub build 99，安装器正常关闭旧进程并以 `0` 退出。27 个安装载荷与候选便携包一致。安装与普通重开后业务字段、1 项 DPAPI 凭据及 SQLite 完整性一致。
- **Pixel**　build 99 ARM64 包来源、版本、摘要及固定发行证书已核对。当前 Windows 和 ADB 均未枚举 Pixel，已验证的实装基线仍为 build 98。

### 11 月 24 日 · iPhone 续检与跨端源码核对

- **实机只读续检**　iPhone 仍为同签名身份的 `1.8.24+99`。与覆盖后快照相比，SQLite 完整，4 条事项、1 条媒体记录、1 条设置、附件和偏好逐项一致。语音编辑交互待触屏确认。
- **源码与自动化**　iPhone build 99 验收 IPA 的扩展清单只有提醒组件。现有分享收件箱来自 Android 原生桥接，iOS 需实现 Share Extension 和可靠的共享容器交接。iOS 源码已补局域网权限用途说明。核对普通和独立验收配置均保留该说明，iOS 工具相关 22 项通过。该说明随下一候选进入安装包和实机验证。
- **Windows 安装版与隔离网络**　build 99 的「关于与更新」显示当前 `1.8.24 (99)`。点击「检查更新」返回公开 `1.8.23 (94)` 与「当前版本高于发布版」。固定 Flutter 3.44.9 的语音编辑和局域网定向回归 38 项通过。同一 Windows 主机上的两个临时数据库使用当前 Apple Ethernet IPv4 完成事项双向交换，第二次同步记录一致。手机作为同步对端待实测。[验收回执](benchmarks/build99-device-acceptance-2026-11-24.json)

### 11 月 24 日 · iPhone 语音过渡与系统分享 build 100

- **build 99 真机反馈**　用户以真实录音进入编辑页，确认仅显示编辑框和两个发送按钮，删空可自动关闭，过渡生硬。两个发送动作均通过，原录音可播放。USB 读回各 1 条文字与语音备忘和 1 个新增音频文件。既有数据唯一字段差异是一条旧事项与测试文字新增双向关联。[验收回执](benchmarks/build99-device-acceptance-2026-11-24.json)
- **build 100 源码**　移动语音编辑上滑淡入，录音浮层保持到导航过渡覆盖完成后退出。关闭时等待退场再恢复录入栏，键盘避让采用缓动，遵循系统减少动态效果设置。iPhone Share Extension 接收文本、网页链接、图片与 PDF，通过 App Group 暂存，复用本地分享草稿收件箱。应用持久化草稿后确认投递，附件保留在应用私有目录。局域网用途说明随本候选纳入打包。
- **自动化**　Flutter 3.44.9 定向回归 85 项通过，包含 iOS 动画交接、恢复前后台导入、持久化确认、Android 既有分享与移动输入。Xcode 构建、分享扩展校验及 Swift 原生冒烟测试通过。
- **GitHub**　build 100 源码提交 `23eebc0` 已推送到 `codex/ios-share-build100`，同源完整 CI 与 iPhone 独立身份构建通过。主线仍为 build 99。[候选 CI](https://github.com/yarnway/dontforget/actions/runs/45345991812) · [iPhone 验收包](https://github.com/yarnway/dontforget/actions/runs/45350480991)
- **安装包与 Windows 实装**　普通 iOS build 100 和同验收身份的 iPhone IPA 均已构建并校验，读回主应用、提醒和分享扩展的版本、身份及共享组。Windows GitHub build 100 已备份后从可见运行的 GitHub build 99 覆盖，安装器正常关闭旧进程。27 个文件、业务字段、DPAPI 凭据及普通重开核对通过。[验收回执](benchmarks/build100-device-acceptance-2026-11-24.json)
- **iPhone 实装与网页分享**　个人重签同身份覆盖后打开 `1.8.24 (100)`。USB 核对升级前后 SQLite schema 17 完整，9 条事项、4 条媒体、1 条设置、11 个文档文件哈希及偏好均一致。用户确认 Safari 系统分享可存入草稿，冷重开后仍可读，网页在 build 100 中按纯文本展示。图片、PDF、语音过渡及局域网同步继续补验。[验收回执](benchmarks/build100-device-acceptance-2026-11-24.json)

### 11 月 24 日 · iPhone 原声播放结束后收起提示

- **build 99 真机**　用户冷重开后确认两条测试备忘仍在、录音可重播，反馈播放至结束后提示仍停留。
- **build 101 源码**　收起当前播放提示并释放播放器，保留手动停止与再次播放。录音结束时保留由其它操作刚显示的提示。Flutter 定向回归 81 项通过，相关源码与测试静态分析通过。待真实音频完成事件实测。
- **build 99 后台通知**　用户将合成事项设为约两分钟后提醒，回到 iPhone 主屏收到通知，点击正文确认打开对应事项。通知动作及语音修改的实机复验另行记录。[build 99 实机回执](benchmarks/build99-device-acceptance-2026-11-24.json)
- **build 99 旁白**　用户确认已自行验证旁白正常，按用户要求结束该项人机操作。此结论来源于用户报告。
- **GitHub**　build 101 源码提交 `0f6fb25` 已推送。Windows 与 Linux 的完整测试均在播放器相关用例发现遗留帧回调，未进入打包。下一候选关闭了播放器未使用的位置更新，相关恢复测试已通过。[候选 CI](https://github.com/yarnway/dontforget/actions/runs/45348713847)

### 11 月 24 日 · 完成事项提示自动收起

- **源码**　从事项卡片和提醒条标记完成后，提示和撤销入口显示 5 秒。期间可撤销，到期只收起提示。其它需处理的提示保留既有行为。
- **自动化**　事项卡片真实写入、4 秒时撤销和 5 秒后提示消失均有回归。另覆盖读屏导航和提示被替换时的计时。加入播放器恢复场景后 Flutter 定向回归 145 项通过，待候选实装后补验。

### 11 月 24 日 · 分享草稿打开网页

- **源码**　复用已存的分享文本识别单独一行的 HTTP／HTTPS 地址，支持链接前有标题的草稿。草稿列表和编辑页都有浏览器入口，原文保留并可编辑。点击后交给系统处理，打开失败时给出提示。
- **自动化与候选**　build 102 合入浏览器入口、播放释放修复和 5 秒完成提示。Flutter 定向 177 项通过，包含已有草稿、平台启动请求、打开失败反馈和恢复边界，相关静态分析通过。源码 `9d25022` 已推送，完整 CI 及安装包另验。[build 102 CI](https://github.com/yarnway/dontforget/actions/runs/45354077687)

### 11 月 24 日 · iPhone 分享附件原名与预览

- **build 100 真机**　用户从系统分享导入图片和 PDF，确认图片可显示缩略图。USB 从草稿库读回各一条新附件记录。两个文件原名均未保留，PDF 只确认已入库，未验证内容显示。[验收回执](benchmarks/build100-device-acceptance-2026-11-24.json)
- **build 103 源码**　按原文件 URL 名称、提供方建议名称、文件副本名称顺序取有效名称。缺少有效名称时生成带时间和文件类型的名称。草稿附件支持点开查看，显示保存名称和文件大小，图片可缩放，iPhone PDF 可调用系统预览。草稿地址识别也支持文本说明后带一个明确地址。平台构建及真机内容验证待补。
- **自动化**　Flutter 分享和附件回归 44 项通过，包括图片预览导航、PDF 元数据和平台调用、普通附件与已有草稿。相关静态分析通过。原名／回退规则加进 Swift 冒烟测试，随候选 CI 运行。

### 11 月 25 日 · build 100 上滑右转即时转写与五大维度综合优化

- **源码**　将候选版本推进至 `1.8.24+100`：① **上滑右转按住期间即时转写**：重构 `LivePcmRecording`（新增线程安全并发 `writeWavSnapshot` 与 `waitForBytes`）、`LocalSpeechService.startLive`、Android `LocalSpeechBridge.kt`（管道流式 `SpeechRecognizer` 局部结果回调与 16kHz RIFF WAVE 直读及中日文零空格拼接）、iOS `LocalSpeechPlugin.swift`（`SFSpeechAudioBufferRecognitionRequest` 实时音频缓冲推送）、`HomeController.startGestureTranscription`（`_ProgressiveSnapshotTranscriber` 渐进式快照转写与端侧／云端统一即时调度）及 `InputBottomBar` 手势触发，上滑右转手指未松开即实时推送识别文字，不再显示「松手后转写」等待松手；② **功能可用性**：打通 `HomeScreen` 对 `ContextTriggerService` 场景模式（办公／居家／专注／通勤）切换及心跳的即时评估与带 `prompt` 提醒投递；补齐口语化时间解析（「三点二十」「八点零五」「一刻／三刻」「半小时后／一个半小时后」「中午1点..4点」）、单字城市查询、多图片真实 MIME 魔数识别与通知面板／图谱／详情关联任务的原声预览回调；③ **项目架构**：拆分 `home_voice_session.dart`、`settings_provider.dart`、`media_records_provider.dart`、`focus_context_providers.dart`、`composer_media_sheet.dart`、`pending_capture_dialog.dart`、`recording_pulse.dart`、`task_postpone_dialog.dart`、`workspace_media_presenter.dart`、`task_link_picker_dialog.dart`、`task_context_trigger_editor.dart` 与 `ime_composition_guard.dart`；为 `DatabaseHelper` 增加只读 `readTransaction` 供流式／便携备份与恢复快照使用；④ **易用性与美观性**：全仓搜索／AI 目标／密码／关联检索补齐中文／日文 IME 组合态防误触、`Ctrl/Cmd+Enter` 与 `Escape` 焦点归还、偏好保存失败原地重试保留草稿、窄屏／大字号多媒体面板自适应 2×2 网格、星期标签本地化、宽卡浮层微阴影及统一 `AppTheme` 圆角层级；⑤ **稳定性**：修复 `DPSchedulerService` 短空闲窗 `(-Infinity).round()` 崩溃、`MultiAgentService` 象限越界（钳制 `1..4`）、`MedicationPlanPanel` 空 `eventTime` 断言与 Windows 反斜杠路径名截断、`LanSyncService` 完成时间／服药结果／历史记录同步丢失、`OwnedMaterialActivity` 空活跃目录同步 `realpath` 阻塞、只读页面阻断桌面升级退出及 Win32 `SetQuitOnClose(true)` 窗口销毁退出消息循环。
- **自动化测试**　固定 Flutter `3.44.9` 严格校验通过，`flutter analyze --no-pub` 零问题；新增 `test/v1_8_24_optimizations_test.dart`（11 项端到端流式／渐进快照／端侧离线包缺失预拒绝 Zone 异常保护／UI 手势与后端回归），全量 Flutter 测试 **2744 项通过／20 项跳过（0 失败）**，Python 静态与发布门禁 **186 项通过／6 项跳过（0 失败）**。
- **Windows 安装包与本机运行中覆盖升级**　最终打包生成 `DontForget_Setup_v1.8.24.exe`（`13,293,239 B`，SHA-256 `98f81d94...`）与 `DontForget_Windows_Portable_v1.8.24.zip`（`15,774,706 B`，SHA-256 `400ad8df...`，`MaterialIcons-Regular.otf` `30,616 B`）。每次覆盖前均通过 SQLite 在线备份接口对运行中实装目录生成受限恢复快照并校验一致，累计完成三轮**无强杀运行中优雅覆盖安装**：① 托盘隐藏运行态旧实例（`PID 18260`）收到 `GracefulUpgradeExit` 信号优雅释放，`RestartManager` 0 占用，`2.57s` 退出码 `0`；② 新版运行态实例（`PID 32640`，`SessionId=1`）自覆盖升级，`1.78s` 退出码 `0`；③ 含端侧语音 Zone 修复的最终包对运行中实例（`PID 33192`，`SessionId=1`）优雅覆盖，`3.23s` 退出码 `0`。`27/27` 已装载荷文件与便携包逐字节一致，CLI `--help`/`--list` 正常，经 `explorer.exe` 在交互桌面会话（`SessionId=1`，`PID 35272`）常规重开后 SQLite schema `17` `integrity_check=ok`、9 条事项／0 条媒体／1 条设置（表摘要 `f4e2d026...`）与 1 项 DPAPI 凭据（`742 B`，摘要 `a6aa809f...`）与升级前逐字节一致。[Windows 本机运行中升级回执](benchmarks/windows-upgrade-100-local-2026-11-25.json)
- **Android 固定签名三包与 Pixel 8 Pro 真机验收**　修复 `scripts/build_android.ps1` 单元素数组参数展开并补齐本地 SDK `cmdline-tools`（`apkanalyzer`）后，使用本机 DPAPI 固定发行证书（`3db49656...`）签名生成 `DontForget_Android_arm64_v1.8.24.apk`（`10,388,963 B`，SHA-256 `a3c20ad5...`，仅含 `libapp.so`/`libdartjni.so`/`libflutter.so`）、`DontForget_Android_v1.8.24.apk`（`29,201,950 B`，SHA-256 `f84cbc78...`）与 `DontForget_Android_v1.8.24.aab`（`62,827,508 B`，SHA-256 `c6c9877d...`）。Pixel 8 Pro（`43201FDJG000M7`，Android 17）先从已装 `1.8.24+98` 应用内导出升级前 `DFBK2` 普通备份（`dontforget-2026-11-25-101750056.dfbackup`，`schema=17`，`5/2/1`，表摘要 `26c69caf...`，2 份音频原件校验通过且不含云密钥），随后 `adb install -r` 同签名覆盖至 `1.8.24+100`：实装 `/data/app/.../base.apk` 摘要与制品一致，冷重开后导出 `DFBK2` 复核业务记录与附件逐字节一致（设置仅新增本次备份历史记录），关于页显示 `1.8.24 (100)` 且「检查更新」返回 `当前版本高于发布版`／`公开版本 1.8.23 (94)`，DeepSeek 安全存储状态、腾讯云遮罩凭据及新增「显示密钥」开关正常读回。实机通过连续触摸手势（`motionevent DOWN→MOVE→hold→UP`）播音验收：① 云端实时路径在手指按住上滑右转未松开期间（`4.69s` 截屏，早于 `7.84s` 抬手）气泡内已实时渲染完整识别文本（「明天上午10点参加项目评审会议。」「下午开会。」），全程不再出现旧版「松手后转写」，松手进入无外卡编辑框并实测删空文字自动退出（`auto_closed_on_clear: true`）；② 临时关闭云转写实测端侧流式路径，首次在真机捕获 Google 离线中文包缺失预拒绝触发的 `createVoiceTextDraft` 异步 `Unhandled Zone Error`，修复源码重编覆盖后复测端侧上滑右转（「正在识别…」）与左转取消均 **`0` Zone 异常、`0` `logcat` 错误**，随后恢复腾讯云开关与原始权限（`RECORD_AUDIO=true`、`POST_NOTIFICATIONS=false`），首页保持原有 `未来 1`／`全部 3` 活跃事项。[Pixel 实机升级与即时转写回执](benchmarks/pixel-upgrade-100-local-2026-11-25.json)
- **剩余跨平台与真机待执行**　本机 USB 当前尚未枚举到 iPhone（`0` 台），Linux 与 iOS 发行包尚未在本轮本地生成；待用户通过 USB 连接 iPhone 完成 AltStore 同身份覆盖与 iOS 端侧流式即时转写验收，并待提交触发 GitHub Actions 五平台构建与制品复核（不提前记为全部平台通过）。

### 11 月 25 日 · 即时转写复验与 5 秒完成提示

- **源码**　基于主线 `7f86cb4` 复验上滑右转后、手指仍按住时可见转写预览，松手后进入编辑。事项卡片和首页提醒条的完成成功提示保留 5 秒，期间可撤销，超时只收起提示，事项保持完成。需要手动处理的失败和修复提示仍按既有交互显示。
- **自动化**　Flutter 3.44.9 定向 164 项通过，包含 Android／iOS 按住时出现转写、松手进入编辑、提示弹出后撤销和到期后状态保留、读屏导航及提示替换。相关静态分析通过。
- **安装包与实机**　Pixel 8 Pro 当前读回 `1.8.24 (100)`，此前本地同签名包的真实中文转写结果在松手前已出现。5 秒提示需用包含本次改动的包补验。Windows 继续执行运行中备份覆盖与普通重开，iPhone 继续补验同身份覆盖和真实端侧转写。[Pixel 实机回执](benchmarks/pixel-upgrade-100-local-2026-11-25.json)
- **阶段 49**　iOS 系统分享、网页打开与原名／附件预览保留在 `codex/ios-share-attachments-build103`。该候选 iOS 构建通过，Android 打包失败，仍需与主线综合回归及真机补验。[独立候选 CI](https://github.com/yarnway/dontforget/actions/runs/45356375518)

### 11 月 25 日 · 多端整合 build 104

- **源码**　在 `c6e1168` 上合并 iPhone 分享与附件候选。保留主线即时转写与 5 秒撤销、情境模式订阅清理和桌面媒体预览，合入移动端语音过渡、播放结束收起、系统分享和 PDF 预览。前一 iOS 专项 build 103 的 iOS 原生构建通过，Android 作业下载 Kotlin 依赖时收到 Maven Central HTTP 429。[build 103 CI](https://github.com/yarnway/dontforget/actions/runs/45356375518)
- **自动化**　Flutter 定向回归 194 项通过，全量 2753 项通过、20 项跳过，全项目静态分析零问题。Python 回归 187 项通过、6 项跳过。候选 `4395a39` 已推送并触发同源完整 CI。[build 104 CI](https://github.com/yarnway/dontforget/actions/runs/45539567593)
- **Windows 安装包和实机**　核对本机 build 104 安装器、便携包和原 build 100 载荷后，备份运行中数据。从托盘隐藏运行态正常关闭旧进程并覆盖，安装与普通重开后 27 个文件、业务字段和 DPAPI 凭据一致。用历史测试事项实测，点击后约 3.9 秒仍有撤销，约 5.7 秒提示已收起，事项保持原完成状态。[Windows 实机回执](benchmarks/windows-upgrade-104-local-2026-11-25.json)
- **iPhone 升级准备**　从已配对的 USB 连接读回旧验收版 `1.8.24+100`，11 条事项、4 条媒体记录、1 条设置，SQLite 完整，3 条附件草稿的原件均已拷入受限快照。build 104 的包、签名覆盖和新增能力仍待实机核对。
- **iPhone 连通性**　用户在 build 100 临时开启共享。Windows 通过 Apple USB 网络接口读取应用 `/status` 并收到 HTTP 200，返回 iOS 和就绪状态。此项只读取服务状态，配对和事项、附件交换另验。
- **跨端数据读回**　对照两端先后快照，Windows 原有 9 条事项全部出现在 iPhone，iPhone 原有 11 条事项全部出现在 Windows，两端均为 20 条。Windows 收到的 4 份录音与 iPhone 原文件 SHA-256 一致。数据交换的实际网络路径和重复同步收敛分别待验。[双方读回及 Windows 回执](benchmarks/windows-upgrade-104-ci-2026-11-25.json)
- **Windows GitHub 实装**　重新核对同源 GitHub 制品，从本机可见运行态覆盖。同步后发现新录音位于系统文档目录，补齐 4 份原件的受限备份后重复运行中覆盖。安装器正常释放旧进程，退出码 0。安装和普通重开后，27 个载荷、20 条事项、4 条媒体记录、1 条设置、1 项 DPAPI 凭据和 4 份录音的摘要全部一致。[Windows 实机回执](benchmarks/windows-upgrade-104-ci-2026-11-25.json)
- **主线 build 100 制品复核**　`c6e1168` 五平台 CI 通过。下载并复核五个归档、八份制品的来源、体积和摘要。两份 APK 与 AAB 的签名均对应固定发行证书，两份 APK 读回正式应用身份和 build 100，iOS 未签名主应用与提醒扩展均为 build 100。此项为制品核验。[主线 CI](https://github.com/yarnway/dontforget/actions/runs/45537857624)
- **build 104 制品复核**　`4395a39` 五平台 CI 全部通过，五个归档、八份制品的来源与 SHA-256 核对通过。两个 APK 的包名与版本、三个 Android 制品的固定证书签名均通过。普通和同验收身份的未签名 IPA 均已下载并核对主应用、提醒扩展、分享扩展、共享组和版本。验收归档 ID `14990376687`，IPA SHA-256 `141111cdaaacce7514c5925c06e3b4f4319841b5226056c522193cbaef233140`。设备最新备份为 20 条事项、4 条媒体记录、1 条设置、11 个文档文件及 3 份草稿附件，已交付待同身份个人重签覆盖。[候选 CI](https://github.com/yarnway/dontforget/actions/runs/45539567593) · [同身份 iPhone 运行](https://github.com/yarnway/dontforget/actions/runs/45543142842)
- **iPhone build 104 实装**　个人重签后，USB 读取确认原签名应用身份和 build 104。SQLite schema 17 完整，覆盖前后 20 条事项、4 条媒体记录、1 条设置、11 个文档文件、3 份草稿附件及偏好一致。实时转写、网页跳转和原名 PDF 预览等待手机端交互结果。[实机覆盖回执](benchmarks/iphone-upgrade-104-2026-11-25.json)
- **iPhone build 104 交互**　用户确认手指松开前出现文字，编辑进入和删空退出过渡顺滑，Safari 草稿可打开浏览器，PDF 原名保留。PDF 正文可通过第二次点击查看，较旧图片显示附件暂不可用。USB 核对确认升级前后的数据容器路径变更，旧图片原件与新 PDF 均仍在私有目录。[实机回执](benchmarks/iphone-upgrade-104-2026-11-25.json)
- **Pixel build 104 实装**　核对 GitHub ARM64 APK 与固定证书，备份后从 build 100 同签名覆盖，冷重开后校验已装 APK 摘要。升级前后 7 条事项、4 条媒体及其四份原件一致，设置仅更新导出记录。腾讯转写配置和模型安全存储状态可读；本次重开进程日志未发现 Flutter 错误或致命异常。[实机覆盖回执](benchmarks/pixel-upgrade-104-ci-2026-11-25.json)

### 11 月 25 日 · 附件直接预览与有事项名的完成提示

- **build 105 源码**　iPhone 旧分享草稿用当前应用容器读取附件，继续支持预览、另存为备忘和删除草稿时清理各自文件。点击草稿附件直接打开图片或 PDF，PDF 交给系统阅读器翻阅。预览无法打开时仍可看文件信息和保存副本。
- **完成提示**　事项卡片、首页提醒条和情境摘要的完成提示显示事项名，周期事项同时显示下次提醒。系统通知动作在确认事项确实完成后显示名称。已有撤销入口的完成提示保留 5 秒撤销时间。
- **自动化**　Flutter 214 项定向回归通过，涉改代码静态分析无问题。覆盖升级后旧图片直接查看与导入、PDF 一键打开和回退、带事项名的完成提示和撤销、系统通知动作。
- **全量测试补齐**　首轮 Linux CI 的通知用例仍断言旧文案 `Reminder updated`。更新用例以核对系统通知完成后的具体事项名，并等到提示实际出现再断言。固定 Flutter 3.44.9 下通知、协议和持久队列专项 45 项全部通过。本机全量 2753 项通过、20 项按既有规则跳过。变更仅涉及测试。[首轮 CI](https://github.com/yarnway/dontforget/actions/runs/45579343908) · [重跑 CI](https://github.com/yarnway/dontforget/actions/runs/45581836897)
- **Windows 本地安装包与实机**　备份数据与四份原始录音，验证安装器、便携包及旧版载荷。从可见运行中的 GitHub build 104 正常退出并覆盖本地 build 105。安装及普通重开后，27 个载荷、20 条事项、4 条媒体、1 条设置、1 项 DPAPI 凭据和四份原件一致。在真实窗口核对「10分钟前测试任务」的完成提示和撤销。点击后的 5.16 秒采样仍显示，6.59 秒采样已收起，事项仍为完成；自动化覆盖提示出现后 5 秒的行为。[实机覆盖回执](benchmarks/windows-upgrade-105-local-2026-11-25.json)
- **Windows GitHub 制品与实机**　验证同源安装器、便携包及归档摘要后，重新备份可见运行中的本地 build 105，并覆盖为 GitHub build 105。旧进程正常退出且未强关，普通重开后 27 个载荷、业务字段、DPAPI 凭据和四份录音原件一致。本地 build 105 的应用内更新检查返回「当前版本高于发布版」及公开 `1.8.23 (94)`。[实机覆盖回执](benchmarks/windows-upgrade-105-ci-2026-11-25.json)
- **质量复核**　固定 SDK 全仓静态分析零问题。隔离测试进程继承的 Git 配置后，本机 Python 187 项通过、6 项跳过。GitHub Linux 和 Windows 质量检查均通过。[重跑 CI](https://github.com/yarnway/dontforget/actions/runs/45581836897)
- **GitHub build 105 制品**　`72654ba` 的五平台构建均通过。复核 Windows `15007818395`、Android `15008458416`、Linux `15007878638`、iOS `15007518311`、macOS `15009700771` 共五个归档和八份制品的来源、版本和摘要。两个 APK 核对真实应用 ID 和版本，另外与 AAB 一起核对固定证书。普通未签名 IPA 核对主应用、提醒扩展、分享扩展版本号和共享组。沿用 iPhone 已安装身份的单独验收包见下方核验记录。[完整 CI](https://github.com/yarnway/dontforget/actions/runs/45581836897) · [iPhone 验收构建](https://github.com/yarnway/dontforget/actions/runs/45587237247)
- **Pixel build 105 实机**　最新完整备份后，同签名从 build 104 覆盖 GitHub ARM64 候选，读取已装 APK 摘要并冷重开。前后 7 条事项、4 条媒体、4 份原件一致，设置仅新增导出记录。DeepSeek 与腾讯转写配置前后可读，当前进程日志未发现运行时错误。[覆盖回执](benchmarks/pixel-upgrade-105-ci-2026-11-25.json)
- **iPhone 验收包**　同 `iphone15-20261115` 身份的 build 105 已成功构建并核验归档、IPA、主应用、两项扩展的版本和共享组。归档 ID `15009651345`，IPA SHA-256 `7eb76cfce9523a5ec890950c1d59e70d47662eef16a6d03dafda69dfead758d5`。用户当前无法切换设备或试听录音，最新 USB 备份、原账号个人重签覆盖和实际交互待接入后续验。[iPhone 验收构建](https://github.com/yarnway/dontforget/actions/runs/45587237247)

### 11 月 25 日 · iPhone build 105 覆盖准备与跨端同步续验

- **安装包**　再次校验 build 105 既有验收身份归档与 IPA 的 SHA-256，已提供到手机的下载入口。手机端需用原账号重签并保留两项扩展。[iPhone 验收构建](https://github.com/yarnway/dontforget/actions/runs/45587237247)
- **iPhone 升级前数据**　设备 USB 已接入，读取到签名身份一致的 `1.8.24 (104)`。保全 20 条事项、4 条媒体记录、1 条设置、11 个文档文件和 4 份分享草稿附件，SQLite schema 17 完整且保留偏好。待覆盖后再读回比对。
- **iPhone build 105 实装与交互**　用户用原账号覆盖并打开 `1.8.24 (105)`，USB 核对苹果签名应用标识与升级前一致。前后 SQLite schema 17 完整，20 条事项、4 条媒体、1 条设置、偏好及 4 份分享草稿附件一致。11 个文档中 10 个摘要一致，通知日志仅重试次数与时间元数据变动。用户实测旧 JPEG 和多页 PDF 直接打开且 PDF 可翻页、录音自然播完自动收起、完成提示显示事项名并在约 5 秒后收起。[真机覆盖回执](benchmarks/iphone-upgrade-105-2026-11-25.json)
- **跨端只读与自动化**　实机快照对照确认 Windows 与 iPhone 的 20 条事项 ID、标题、摘要、提醒时间和媒体引用一致，4 份录音 SHA-256 一致，7 条事项的完成状态不同。用两个隔离 SQLite 库和产品同步服务复现 7 条状态差异及一条合成文本冲突。第一次同步合并完成状态并保留本端文字，第二次仍报告文本冲突，通过产品入口采用对端文字后第三次无冲突，两侧各有 20 条事项和 4 份字节一致的附件。同步与可用性回归另有 50 项通过。本次真实设备比较为只读。
- **Windows 与 iPhone 实机同步**　用户在 Windows 完成配对和双向同步。快照核对 20 条事项核心字段已一致、4 份录音摘要一致，并在设置看到「查看差异（1）」。该条差异涉及回收站状态，保留两端既有状态。用户从同一 Windows 界面重复同步后仍显示一条差异，重新核对两端完整业务表和附件未改变。按回收站冲突保留实机验收，采用对端文字与收敛另用隔离库测试。[同步回执](benchmarks/windows-iphone-sync-105-2026-11-25.json)
- **主线与发布准备**　基于五平台测试通过的 build 105 源码和三端验收，`main` 已快进到 `0a1a156`。更新 `v1.8.24` 发布说明并通过发布脚本的格式校验和 19 项定向测试。[主线 CI](https://github.com/yarnway/dontforget/actions/runs/45612685488)

### 11 月 25 日 · build 106 删除及操作弹窗 5 秒自动收起与已完成事项单删／批量删除优化

- **源码**　将版本推进至 `1.8.24+106`：① **删除及操作弹窗通知 5 秒自动收起**：统一为 `TaskCard` 单条删除（滑动／快捷删除按钮／菜单删除）、`TaskDetailScreen` 详情删除与保存、`TaskEditDialog` 编辑弹窗删除与保存、多选批量删除与清空已完成、`SavedTaskFiltersBar` 常用筛选删除与保存、`TaskAttachmentsPanel` 附件增删撤销、`QuadrantView` 象限移动、`PlanningPanel` 生命周期归档／回收站操作及 `HomeScreen` 提醒条／情境提示／扫描提示设置 `dismissAfter: const Duration(seconds: 5)`（播放手动停止为 3 秒），5 秒内可正常点击「撤销」，到期自动收起且读屏导航下同样生效；系统提醒同步／取消失败等需人工处理的告警保持常驻不误关；② **已完成事项易用性与批量删除优化**：修复 `TaskWorkspaceOverview` 将回收站及学习归档记录计入已完成数量的统计偏差，已完成列表按 `completedAt` 最新完成优先排序；新增一级 `已完成` 视图筛选标签（有已完成事项时自动展示数量角标）；已完成 `TaskCard` 展示 `完成于` 时间标签、精简已完成态无关菜单项，并在卡片右侧直接提供 `48×48` 一键删除按钮（桌面端未完成宽卡悬停栏同步补齐快捷删除按钮）；新增响应式 `CompletedTasksToolbar` 与 `TaskManagement` 原子批处理接口（`trashWorkspaceTasks`、`restoreTrashedWorkspaceTasks`、`reopenCompletedTasks`），在首页 `已完成` 视图、`全部` 视图已完成区（折叠态一键清空／展开态完整工具栏）、搜索面板 `已完成` 筛选、四象限看板已完成栏头及命令面板统一接入「批量选择（全选／取消全选、删除所选、标为未完成、Esc 退出）」与「清空已完成」，统一移入回收站并附带 5 秒自动关闭的「撤销」恢复。
- **自动化测试**　固定 Flutter `3.44.9` 严格校验通过，`flutter analyze --no-pub` 零问题；永久性无障碍与发布静态门禁 `python -m unittest discover -s scripts/tests` **193 项运行（187 项通过／6 项跳过，0 失败）**；新增 `test/v1_8_24_build106_notifications_completed_test.dart`（覆盖已完成卡片一键删除 5 秒撤销与到期自动收起、弹窗／筛选删除 5 秒收起与系统提醒失败常驻对照、已完成排除回收站与学习归档、按完成时间倒序、多选批量删除／撤销／批量标为未完成／一键清空、搜索面板与四象限批量清理，以及 `320px/375px/1440px` × `2.0x` 大字号 × 中英日三语零溢出验证），连同 `quiet_feedback_test.dart`、`task_workspace_ux_test.dart`、`task_detail_screen_test.dart`、`planning_panel` 等 30 个关联测试套件共 **397 项用例全部通过（0 失败）**。
- **Windows 安装包与本机运行中覆盖升级**　打包生成 `DontForget_Setup_v1.8.24.exe`（`13,308,911 B`，SHA-256 `09a5be1e...`）与 `DontForget_Windows_Portable_v1.8.24.zip`（`15,794,337 B`，SHA-256 `082e83a8...`）。升级前先对运行中的 `1.8.24+105`（`PID 10936`，`SessionId=1`）执行 SQLite 在线备份、系统文档目录 4 份原始录音（`100,403 B`、`62,778 B`、`124,135 B`、`141,407 B`）与 DPAPI 凭据受限目录快照，随后不强杀直接运行安装器完成三轮运行中优雅覆盖（`105→106` `2.725s`、`106→106` `2.331s` 与 `1.747s`，均通过 `Local\DontForget.GracefulUpgradeExit` 优雅释放、`RestartManager` 0 占用、退出码 `0`）。实装 `27/27` 载荷与便携包逐字节一致，经 `explorer.exe` 常规重开（`PID 16664`，`SessionId=1`，`MainWindowHandle=78318554`）后 SQLite schema `17` `integrity_check=ok`、20 条事项／4 条媒体／1 条设置（表摘要 `7d60be31...`）、4 份外部录音原件与 1 项 DPAPI 凭据（`742 B`，摘要 `a6aa809f...`）前后 100% 一致。[Windows 本机运行中升级回执](benchmarks/windows-upgrade-106-local-2026-11-25.json)
- **剩余跨平台与真机待执行**　当前本机 ADB 未连接 Pixel（`0` 台），Windows 主机无 Xcode 构建环境（`MacOS_BUILD_HOST_REQUIRED`）；Linux／Android／iOS 的 `1.8.24+106` 发行包构建、GitHub Actions 五平台 CI 制品复核，以及 Pixel 同签名覆盖与 iPhone AltStore 同身份覆盖实机验收留待后续执行，不提前记为全部平台通过。

### build 107 · Windows 窗口尺寸适配

- **源码**　首页工具栏、任务内容、提醒和录入区随窗口实际可用尺寸调整。搜索框、结果和底部录入区使用同一内容宽度，最大化时利用额外横向空间，还原时随窗收窄。宽屏增加边距以限制单列阅读宽度。
- **自动化**　运行时从 900、1440、1920、2560 逻辑像素往返窄尺寸，核对首页各区域、四象限和搜索的边缘对齐。验证缩放过程保留搜索焦点、查询和录入草稿。搜索、录入、语音、已完成事项操作和工作区工具定向回归共 172 项通过。
- **本机打包与实机覆盖**　固定 Flutter 3.44.9 静态分析无问题。核对本地安装器、便携包和运行中的 build 106 载荷，备份后从托盘运行态正常覆盖。普通重开后 27 个安装文件、20 条事项、4 条媒体、1 条设置、DPAPI 凭据和 4 份录音原件一致。[Windows 覆盖回执](benchmarks/windows-upgrade-107-local-2026-11-25.json)
- **窗口实测**　实际 Windows 在 `1244 × 710`、`1536 × 816`、`1244 × 710` 之间切换。搜索框、结果和底部录入区同步扩展与收窄，查询、焦点和结果数在还原后保留。测试结束返回首页。
- **全量与 GitHub**　固定 Flutter 3.44.9 全量 2758 项通过、20 项跳过。Python 187 项通过、6 项跳过。GitHub Actions 降级时触发返回 HTTP 500，重试后确认 `d189a6c` 的构建已启动。[候选构建](https://github.com/yarnway/dontforget/actions/runs/45650861595) · [GitHub 故障记录](https://www.githubstatus.com/incidents/qn8mfv6q5hlx)
- **GitHub 制品复核**　`d189a6c` 五平台构建 [45650861595](https://github.com/yarnway/dontforget/actions/runs/45650861595) 全部成功。独立下载并核对 Windows（`15040159493`）、Android（`15041494374`）、Linux（`15041593278`）、iOS（`15041918585`）与 macOS（`15042850162`）五个归档及 8 份制品的来源、体积与 SHA-256。两份 APK 核对包名 `com.yarnway.dontforget` 与 `versionCode` `107`，两份 APK 与 AAB 签名均为固定发行证书 `3db49656...`；未签名 IPA 主应用、`ReminderActivity.appex` 与 `ShareExtension.appex` 版本均为 `1.8.24`（`107`）且共享组 `group.com.yarnway.dontforget` 一致。
- **Windows CI 覆盖**　核对 GitHub build 107 安装器、便携包及托盘运行态本地 build 107（`PID 6460`，`27/27` 载荷）后，完成受限备份并零强杀运行中覆盖（优雅释放互斥锁、退出码 `0`）。经 `explorer.exe` 普通重开（`PID 28356`，窗口可见）后，`27/27` 载荷、schema 17 完整性、20 条事项／4 条媒体／1 条设置全业务字段、4 份文档录音原件与 1 项 DPAPI 凭据一致。[Windows CI 覆盖回执](benchmarks/windows-upgrade-107-ci-2026-11-26.json)
- **Pixel 107 实机覆盖与交互**　Pixel 8 Pro（`43201FDJG000M7`）从正式版 `1.8.24 (105)` 应用内导出 `DFBK2` 备份（`7/4/1`、4 份附件），核对腾讯云语音转写与 DeepSeek 凭据后同签名覆盖 GitHub CI ARM64 `1.8.24 (107)`（`58632baaac...`，固定证书 `3db49656...`）。冷重开后双云服务凭据一致，二次导出 `DFBK2` 复核 `reminders`／`media_records`／4 份附件及除导出历史外的 `settings` 逐行一致，当前进程 `logcat` 零异常。实机核验「关于与更新」显示 `1.8.24 (107)` 及更新检查返回公开 `1.8.23 (94)`（`当前版本高于发布版`）；通过临时合成事项 `107001`/`107002` 验证带事项名完成提示与 5 秒自动收起、`已完成` 视图「完成于」倒序排列与单删「撤销」恢复、`批量选择`→`删除所选 (2)` 移入回收站及 5 秒自动收起，返回首页恢复 `未来 1`／`全部 3`、原始权限与 `WxHldService` 输入法，进程 `logcat` 零错误。[Pixel CI 覆盖回执](benchmarks/pixel-upgrade-107-ci-2026-11-26.json)
- **iPhone 107 实机覆盖与交互**　同 `iphone15-20261115` 身份的 build 107 已由 [45742884906](https://github.com/yarnway/dontforget/actions/runs/45742884906) 构建并核验归档（`15081614393`）、`DontForget_iOS_unsigned_v1.8.24+107.ipa`（SHA-256 `41a06f8b...`）、主应用及两项扩展与共享组。通过 USB 捕获 `1.8.24 (105)` 覆盖前只读快照后，设备操作者在 iPhone 上以 AltStore 原账号重签覆盖（保留两项扩展）至 `1.8.24 (107)`，实测「关于与更新」显示 `1.8.24 (107)`、完成提示带事项名约 5 秒自动收起、`已完成` 视图「完成于」排序与单删撤销、`批量选择`／批量删除及 5 秒自动收起、上滑右转按住期间即时转写均通过。随后通过 USB 只读读回 `1.8.24 (107)` 与同签名应用身份，核对前后 SQLite schema `17` 完整性、`20` 条事项／`4` 条媒体记录／`1` 条设置、`10` 份比对文档、`4` 份分享草稿附件及应用偏好全部逐字节一致（仅通知日志元数据变动）。[iPhone CI 覆盖回执](benchmarks/iphone-upgrade-107-2026-11-26.json)

### 11 月 27 日 – 11 月 30 日 · build 108（v1.8.25）窗口放大／还原动态多列自适应、分类页去嵌套、S2「凝脂浅白」LOGO 全端适配与 Windows／Pixel 实机验收

- **源码**　遵循 `docs/Release_Policy.md`（不改写已公开发布的 `v1.8.24+107`），将工作区推进至 `1.8.25+108`：① **窗口放大／还原与大屏显示器动态多列重排**：扩展 `WorkspaceFrame`（上限提升至 `2180px`、新增 `WorkspacePageFrame`、`pageWidthFor`、`horizontalInsetOf` 与 `taskColumnsFor`），`TaskWorkspaceOverview`（`今日`／`未来`／`全部`／`已完成`／`错过的提醒`）与 `TaskSearchPanel` 按容器实际可用宽度在 **1 列**（常规还原窗口 `~1000×700`、手机竖屏 `448×997`）↔ **2 列**（最大化笔记本 `1536×816`、`1440px` 桌面及手机横屏 `997×448`）↔ **3 列**（`1920×1080`／`2560` 2K／`3840` 4K 大屏）间惰性按行重排，单条分组保持通栏对齐，还原窗口时立即收拢回单列并完整保留搜索词、焦点与录入草稿；② **大屏看板、侧边工具抽屉与二级页面协调扩展**：`TaskBoard` 在宽屏自适应扩展间距并在超宽视口（`>= 1760px` 且宽高比 `>= 1.65`）切换为 `Q1–Q4` 四列并排看板，`WorkspaceToolArea` 侧边抽屉上限由 `420px` 提升至 `660px` 且内嵌 `WorkspaceToolFrame` 解除 `760px` 限制；`HomeScreen` 顶栏与卡片边缘像素级对齐；`PreferencesScreen`（最大化时扩展为 `2 × 3` 对称三列卡片）、`DashboardScreen`、`SettingsScreen`、`ContentManagementPanel`、`WordArchiveScreen` 与 `KnowledgeGraphScreen` 列表模式统一接入动态页面宽度与顶底栏水平内边距同步，单列 `TaskEditScreen` 限制 `maxExpandedWidth: 1040`（文本区 `<= 1008px`）兼顾宽屏居中对齐与阅读行宽；加固 `app.dart` 窗口最大化／最小化／还原切换的 `_windowBoundsEpoch` 异步竞态防护；③ **「分类」页面去多层背景嵌套**：为 `TaskCard` 增加 `embeddedInGroup` 与 `showBottomDivider`，在 `QuadrantView`（桌面四象限与手机分类列表）中仅保留象限面板单一容器背景，内部事项移除嵌套背景色、四周边框与投影并改为扁平行 + 行间细分割线，同时移除全局 `_badge` 标签外描边；④ **定稿采用风格 S2「凝脂浅白」全平台 LOGO 并专项优化**：同步更新 `assets/app_icon.png`（`256×256` 双层陶瓷微描边防浅底融边，`HomeScreen`／`AboutScreen` 开启 `FilterQuality.medium` 并移除关于页多余圆角裁切）、Windows `assets/app_icon.ico`（7 帧）与 `windows/runner/resources/app_icon.ico`（10 帧，`16–32px` 专项光学加粗提亮）、Android API 26+ 自适应图标（`mipmap-anydpi-v26/ic_launcher*.xml`、`drawable/ic_launcher_background.xml`、`ic_launcher_foreground.png`、Android 13+ 单色主题层 `ic_launcher_monochrome.png`、旧版圆／方 `ic_launcher*.png`）及高辨识度纯白剪影状态栏通知小图标 `drawable-*/ic_stat_dontforget.png`（更新 `notification_service.dart` 与 `AndroidManifest.xml` `roundIcon`）、iOS 满铺无预裁切 `AppIcon.appiconset`（15 张不透明 RGB PNG）、macOS Sonoma `92.6%` 投影 `AppIcon.appiconset` 及 Web `favicon.png`／`Icon-192/512`／`Icon-maskable-192/512`。
- **自动化测试**　固定 Flutter `3.44.9` 下 `python scripts/check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 发布与无障碍静态门禁 `python -m unittest discover -s scripts/tests` **193 项运行（187 项通过／6 项跳过，0 失败）**；新增 `test/v1_8_25_dynamic_window_layout_test.dart` 并修复 `TaskEditScreen` 单列行宽上限后，**全量 Flutter 回归测试套件 2,761 项通过／20 项跳过（0 失败）**。
- **安装包**　同一源码生成并校验两端的本地发行候选包：① **Windows x64**：`DontForget_Setup_v1.8.25.exe`（`13,495,471 B`，SHA-256 `68e9a9b4c81a68da782ff14d581f14a4aa6a831f5326a855f3702529bb9d699e`）与 `DontForget_Windows_Portable_v1.8.25.zip`（`15,893,322 B`，SHA-256 `9545de86d2bd5fd3aaf63751ccad6f1338607d466586652d9b0993803af5c63c`，`MaterialIcons-Regular.otf` `31,368 B`，`app_icon.png` `47,861 B`／`4961e35f...`，`app_icon.ico` `22,463 B`／`4535a47f...`）；② **Android 固定发行证书签名包（`3db49656...`）**：经本机受保护 DPAPI 证书与 `scripts/android_release_signing.py --required` 构建并通过 `apksigner`、`jarsigner`、`keytool`、`aapt` 与 `verify_pair` 校验三款发行制品：`DontForget_Android_arm64_v1.8.25.apk`（`10,736,143 B`，SHA-256 `f1c23a49a7bcd83593415e547dabd18e5b3117f7824be4d08f2342b22ef6d11f`，仅含 `libapp.so`/`libdartjni.so`/`libflutter.so`）、`DontForget_Android_v1.8.25.apk`（`29,614,930 B`，SHA-256 `ab2f8482ede308267b1504499e635ea463c79718aa3387800939409840fd7e20`）与 `DontForget_Android_v1.8.25.aab`（`63,333,582 B`，SHA-256 `07e4799e2e493ef0108e527cfac7c77b721bb6851b0f26f49286865f506f1fa7`）。Linux／iOS／macOS 制品及 GitHub Actions 五平台 CI 归档待合入主线推送后构建。
- **真实设备与本机升级验收**　① **Windows 本机三轮运行中覆盖升级均已通过**：从托盘运行态 `1.8.24+107`（`PID 38796`）→ `1.8.25+108`（`PID 40748`）→ S2 图标版（`PID 36456`，含留存的 `/NOCLOSEAPPLICATIONS` 退出码 `5` 回滚对照日志 `upgrade-backup-b108-s2logo-20261127-132621\inno-install.log`）→ 11 月 30 日最终全绿源码包对运行中 `PID 5640` 备份（`upgrade-backup-b108-s2logo-20261130-111559`）后零强杀优雅覆盖（`DontForget released single-instance mutex gracefully.`、退出码 `0`）并经 `explorer.exe` 普通重开（`PID 25944`，`SessionId=1`），复核 `27/27` 载荷逐字节一致、SQLite schema `17` `integrity_check=ok`、20 条事项／4 条媒体／1 条设置（表摘要 `4d0eb437...`）、4 份录音原件与 1 项 DPAPI 凭据（`742 B`，摘要 `a6aa809f...`）升级前后 100% 一致，详见 [Windows 本机运行中升级回执](benchmarks/windows-upgrade-108-local-2026-11-27.json)；② **Pixel 8 Pro 真机同签名覆盖与多维交互验收已通过**：Pixel 8 Pro（`43201FDJG000M7`，Android 17，`1008×2244` @ `360dpi`）先从已装公开版 `1.8.24+107`（APK 摘要 `58632baa...`）应用内导出 `DFBK2` 备份（`dontforget-2026-11-30-105735265.dfbackup`，`9/4/1`、4 份原件、摘要 `23bb9860...`），随后以固定证书包 `adb install -r` 同签名覆盖至最终 `1.8.25+108`（实装 `/data/app/.../base.apk` 摘要 `f1c23a49...` 与制品逐字节一致），冷重开核对腾讯云语音识别与 DeepSeek 安全存储凭据及二次 `DFBK2` 导出（`dontforget-2026-11-30-111750476.dfbackup`，`9/4/1`、4 份原件、摘要 `23bb9860...`）100% 一致；实机验证并截屏留存 Pixel 桌面抽屉 S2「凝脂浅白」满铺自适应圆标、「关于与更新」显示 `1.8.25 (108)` 且检查更新返回公开 `1.8.24 (107)`（`当前版本高于发布版`）、首页「全部」竖屏 `448×997dp` 单列纵向排列 ↔ 旋转横屏 `997×448dp` 左右双列并排动态重排、「分类」页「重点跟进 (2)」单层容器背景 + `0.8px` 细分割线零嵌套实效，测后恢复系统自动旋转、保留原始权限（`RECORD_AUDIO=true`、`POST_NOTIFICATIONS=false`）与微信输入法，进程 `logcat` **0 运行时异常**，详见 [Pixel 实机升级与视觉交互回执](benchmarks/pixel-upgrade-108-local-2026-11-30.json)；③ **iPhone 未连接**（当前本机 USB 未枚举到 iPhone，待用户后续通过 USB 连接 iPhone 后执行升级前快照与 AltStore 同身份重签覆盖验收）。

### 11 月 30 日 · build 109（v1.8.25）顶级审美 UI 层次优化、无嵌套胶囊录入、分类贴合度与全端界面缩放自适应及双端实机验收

- **源码**　将候选构建号推进至 `1.8.25+109`（保持未发布 `v1.8.25` 主版本不变）：① **视觉色彩体系与表面深度升级（`app_theme.dart`）**：浅色采用「凝脂雾白 + 深海碧玉」（`#F3F6F8` 画布、`#FFFFFF` 纯白浮卡、`#1E6668` 主色），深色采用「丝绒玄青」（`#0F1517` 画布、`#172023` 浮卡、`#7ED6CC` 主色），微描边不透明度收敛至 `0.36–0.48`，统一胶囊标签（圆角 `20px`）与 `14px` 表单圆角，全量保留 WCAG AAA/AA 对比度契约；② **首页顶栏、单行胶囊筛选与无内框悬浮胶囊录入栏（`home_screen.dart`、`missed_reminders_bar.dart`、`task_workspace_overview.dart`、`input_bottom_bar.dart`）**：`workspace-view-*` `ChoiceChip` 去掉左侧冗余勾选图标并收紧横向留白，使 5 个视图标签在手机竖屏（`>= 375dp`）与横屏下均单行完整呈现；彻底移除 `InputBottomBar` 内层 `composer-text-frame` 的嵌套背景与内边框，由外层 `composer-frame`（`24px`／Windows `18px` 圆角）独立承担悬浮瓷感胶囊视觉；在矮视口（`height < 520px`，如手机横屏或桌面小窗）自动收紧 `AppBar`（`46px`）、`MissedRemindersBar` 与底栏纵向边距；为分组标题与象限头部补充柔和色底圆角图标徽章；③ **事项卡片降噪与「分类」面板高度贴合（`task_card.dart`、`quadrant_view.dart`、`task_board.dart`、`preferences_screen.dart`）**：卡片圆角升至 `16px`、柔和悬停阴影、合并已显示「提醒时间已过」时的重复「已过截止」红色标签；移动端紧凑 `QuadrantView`（`!showHeader && !isEmpty && rowCount <= 12`）按事项真实行数贴合高度（`Align(topCenter)` + `shrinkWrap`），消除少量事项时底部拉伸的大片空白框，超过 12 行时自动切换回惰性虚拟化列表；短横屏（`maxHeight < 420 && maxWidth >= 600`）下 `TaskBoard` 四象限分类按钮自动改为单行四等宽排列；`PreferencesScreen` 常用偏好三列响应式断点下探至 `720px`，提升 `800×600` 桌面窗口首屏信息密度；④ **全端交互式「界面缩放」（`ui_scale_provider.dart`、`device_window_preferences_store.dart`、`database_helper.dart`、`app.dart`）**：新增 `80%–150%` 设备本地独立界面缩放（原子同步读写 `device-ui-scale.json`，不修改 SQLite schema、不触发业务设置脏状态、不混入 `DFBK2` 业务备份），支持桌面端 `Ctrl/Cmd + 滚轮` 与 `Ctrl/Cmd + + / - / 0` 全局快捷键、偏好设置页实时胶囊步进与预设选择菜单，以及非 `100%` 时首页顶栏自动显示的百分比一键重置胶囊（`appbar-zoom-reset`），缩放比例实时驱动网格列数（`1 ↔ 2 ↔ 3` 列）动态重排零溢出。
- **自动化测试**　固定 Flutter `3.44.9` 下 `python scripts/check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` **0 问题**；Python 发布与无障碍静态门禁 `python -m unittest discover -s scripts/tests` **193 项运行（187 项通过／6 项跳过，0 失败）**；新增 `test/v1_8_25_ui_zoom_and_aesthetics_test.dart`（覆盖 `UiScaleNotifier` 本地持久化与极值钳制、单行筛选与无内框胶囊录入栏、逾期标签去重、紧凑分类贴合高度与短横屏单行四等宽栏、设置页缩放无障碍尺寸与顶栏一键重置联动多列重排），**全量 Flutter 回归测试套件 2,765 项通过／20 项跳过（0 失败）**。
- **安装包**　同一源码构建并校验两端 `1.8.25+109` 发行候选包：① **Windows x64**：`DontForget_Setup_v1.8.25.exe`（`13,504,741 B`，SHA-256 `48ada87d8ade0b0f1bffc09a7ce5172d24b05a0c2ab311f2ccfc8c8186440db6`）与 `DontForget_Windows_Portable_v1.8.25.zip`（`15,901,714 B`，SHA-256 `99c5aeb960a3cabc88ee3d9d361314f06a621a6aabd861b66df58ce509f3d59d`，`MaterialIcons-Regular.otf` `31,604 B`）；② **Android 固定发行证书签名包（`3db49656...`）**：`DontForget_Android_arm64_v1.8.25.apk`（`10,748,411 B`，SHA-256 `404788049a33a9addfc58f56f18caac10fc54e4b4cf9cecf677b144337470c4f`）、`DontForget_Android_v1.8.25.apk`（`29,650,250 B`，SHA-256 `d84860fc35576dd2f70517657c1f675b8d45cc17ef0f7a97c1c0a03cf0a3c19b`）与 `DontForget_Android_v1.8.25.aab`（`63,406,416 B`，SHA-256 `88b6ddbadba9942e1c118a3062fcafb1083e55c6bc3f38cab60a86bb5251eccd`）。Linux／iOS／macOS 制品及 GitHub Actions 五平台 CI 归档待合入主线后构建。
- **真实设备与本机升级验收**　① **Windows 本机运行中覆盖升级（`1.8.25.108` → `1.8.25.109`）通过**：确认可见运行态 `1.8.25.108`（`PID 25944`）在线后，先备份 SQLite（`20/4/1`）、4 份录音原件与 DPAPI 凭据至 `upgrade-backup-b109-uizoom-20261130-164251`，随后零强杀运行安装器优雅释放互斥锁（退出码 `0`、`RestartManager` 0 占用）并经 `explorer.exe` 普通重开（`PID 32964`），复核 `27/27` 载荷、SQLite schema `17` `integrity_check=ok`、表摘要 `4d0eb437...`、4 份录音原件及 DPAPI 凭据 `a6aa809f...`（`742 B`）前后 100% 一致，详见 [Windows 109 升级回执](benchmarks/windows-upgrade-109-local-2026-11-30.json)；② **Pixel 8 Pro 真机同签名覆盖与 UI／缩放实机验收（`1.8.25+108` → `1.8.25+109`）通过**：先从 `1.8.25+108` 导出 `DFBK2` 备份（`pre108_dontforget-2026-11-30-164332773.dfbackup`，`9/4/1`、4 份原件 `effdadf4...`），`adb install -r` 同签名覆盖至 `1.8.25+109`（实装 `base.apk` 摘要 `40478804...` 与制品逐字节一致），冷重开实测并截屏验证：偏好设置「界面缩放」胶囊控件、放大至 `125%` 零溢出及首页顶栏 `125%` 胶囊一键复位 `100%`、竖屏「全部」单行胶囊筛选 + 无内框悬浮胶囊录入栏、横屏「全部」双列卡片一屏完整展示、竖屏「分类」面板贴合单条事项零底部空框、横屏「分类」单行四等宽分类栏、关于页 `1.8.25 (109)` 与更新检查，二次导出 `DFBK2`（`post109_dontforget-2026-11-30-164505413.dfbackup`）核对业务数据、4 份附件、双云安全凭据 100% 一致且 `device-ui-scale.json` 不污染业务备份，恢复原始旋转／输入法／权限并返回桌面，进程 `logcat` **0 运行时异常**，详见 [Pixel 109 实机回执](benchmarks/pixel-upgrade-109-local-2026-11-30.json)；③ **iPhone 未连接**（待后续 USB 接入后完成快照与同身份覆盖验收）。

### 11 月 30 日 · build 110（v1.8.25）移动端设置页隐藏界面缩放提示与桌面端快捷键提示分端精修及双端实机复验

- **源码与自动化**　将候选构建号推进至 `1.8.25+110`：在 `PreferencesScreen` 按运行平台区分提示文案——移动端（Android／iOS）完全隐藏「界面缩放」下方的提示副标题并通过满宽两端对齐使左侧「界面缩放」与右侧步进胶囊单行左右齐平，桌面端（Windows／macOS／Linux）保留简洁 `支持 Ctrl + 滚轮 或 Ctrl + +/-/0`（中英日三语 `uiScaleDesktopHint`）；扩充 `test/v1_8_25_ui_zoom_and_aesthetics_test.dart` 对 Android 与 Windows 双平台的显隐断言，`flutter analyze --no-pub` 零问题、Python 门禁 `187` 通过／`6` 跳过、关联回归测试全绿。
- **安装包与双端实机升级验收**　重新构建 `DontForget_Setup_v1.8.25.exe`（`13,504,133 B`，SHA-256 `6c28899f...`）、`DontForget_Windows_Portable_v1.8.25.zip`（`15,901,730 B`，SHA-256 `5438e831...`）及固定证书签名 `DontForget_Android_arm64_v1.8.25.apk`（`10,748,283 B`，SHA-256 `a9461548...`）、通用 APK（`9ff8cf74...`）与 AAB（`dbcb0671...`）。Windows 对运行中的 `1.8.25.109`（`PID 32964`）备份后零强杀优雅覆盖至 `1.8.25.110` 并经 `explorer.exe` 普通重开（`PID 32896`，`27/27` 载荷、`20/4/1` 业务表与 DPAPI 凭据 100% 一致，见 [Windows 110 升级回执](benchmarks/windows-upgrade-110-local-2026-11-30.json)）；Pixel 8 Pro 导出 `DFBK2` 后 `adb install -r` 同签名覆盖至 `1.8.25+110`，实机截屏（`pixel_110_preferences_uizoom_clean.png`）与控件树核验确认移动端设置页无任何 `Ctrl`／`滚轮` 提示且左右单行对称齐平，二次导出 `DFBK2` 核对 `9/4/1`、4 份原件与双云凭据 100% 一致，`0` 运行时异常（见 [Pixel 110 实机回执](benchmarks/pixel-upgrade-110-local-2026-11-30.json)）。

## 当前范围（2026-11-17调整）

按用户要求精简主线，只保留直接影响“别忘了”录入、提醒、数据保全与四平台交付的工作。阶段编号保留以便追踪；**阶段46退出当前任务列表**，不改记为全部通过。

当前发行版及设备状态见顶部执行顺序。源码、自动化、安装包与真机结果分别记录。完整旧台账已移至[历史记录](Next_Steps_History_2026-11-02_2026-11-17.md)。

| 处理 | 内容 | 后续规则 |
| --- | --- | --- |
| 移除主线 | 阶段46：USB长期、换线、跨端口／跨主机及通用休眠硬件排查 | 仅在实际连接故障阻碍开发时排查，不设独立产品验收阶段 |
| 按需专项 | NTFS卷耗尽、物理断电、任意指令窗口终止、全提供器／全机型容量与锁定穷举 | 相关存储代码变更或真实故障出现时选择必要案例，不逐版本重复实验 |
| 可选扩展 | 词条身份迁移／重置、个性化预测、更多练习、专注计时、日历／天气／地理围栏 | 已有功能保持，后续按明确需求立项，不作为当前发布尾项 |
| 可选分发 | macOS客户端真机／公证、Windows商业签名、商店上架 | 保留支持与既有检查；依赖设备／账号的分发扩展不阻塞当前GitHub四平台发布 |
| 必须保留 | 新版数据备份、发行包来源与版本、Windows本机运行中覆盖升级、字段／凭据／普通重开核对 | 遵循AGENTS.md；不能因精简台账跳过，正常关闭失败须保留证据并续验 |

## 阶段 47：平台入口与原生提醒收口（下一优先级）

**目标：日常输入、语音、提醒及设置在支持平台可靠可用。**

| 任务 | 当前状态 | 下一步 |
| --- | --- | --- |
| 中文输入与草稿 | 11月21日已在 Pixel 8 Pro **正式版 `com.yarnway.dontforget`（`v1.8.18 (89)`）**使用真实默认中文输入法（微信输入法 `WeType`）完整实机验收全三类入口：① 首页拼音组合态（`ce shi`→`测试 89`）、往返设置页草稿保留与回车单次保存；② 分享草稿编辑页组合态（`wen dang`）禁用「保存为备忘」→候选确认（`文档`）后启用→单次保存；③ 语音核对编辑页（`LiveVoiceTextDialog`）组合态（`yu yin`）禁用「发送」→候选确认（`语音`）后启用→单次保存文本事项（此前 11月20日隔离 QA 包亦已全项通过） | Windows 活动桌面已验证真实中文候选、提交单条备忘及冷重开。待 iPhone 真机中文输入法验收。 |
| 语音输入三态 | 84已有 Pixel 真实腾讯预览、编辑及用户发送证据；11月18日 85 QA 诊断包单次播放未复现重复；11月20日完成 `LivePcmRecording`／`TencentRealtimeRecognizer`／`LiveVoiceTextDialog`／`HomeController` 源码审计（无重复追加路径）；11月21日已在 Pixel 8 Pro 正式版 `v1.8.18 (89)` 实机验收真实麦克风按住左滑取消、录中按 Home 键中断与上滑右转语音核对编辑页 `WeType` 组合态单次发送；同日升级至公开正式版 **`v1.8.19 (90)`** 后开启**真实 Android TalkBack**（`TalkBackService`，`touch_exploration_enabled=1`）实机通过单击语音输入条拉起无障碍录音浮层三按钮（`保存原语音`／`转文字编辑`／`取消`，均 `48.0dp @ 360dpi`）与点击 `取消` 干净收口（0 残留录音会话、0 Flutter 异常，测后恢复 TalkBack 关闭与录音权限撤销） | Android 正式包传统按住手势与 TalkBack 读屏语音闭环均已收口；11 月 23 日 Pixel 正式版 build 94 已通过腾讯云真实声学转写与编辑核对，iPhone 旁白已由用户实机确认。 |
| Android最终归档 | 11月22日 Pixel 正式版 `com.yarnway.dontforget` 经应用内导出升级前最新 `DFBK2` 备份（`3/1/1`、`d033065a...`）后同签名覆盖公开 CI ARM64 **`v1.8.23 (94)`**（`10,347,183 B` / `9.87 MiB`／较 `v1.8.20` 累计 **`-61.99%`**，SHA‑256 `f9b58ef9...` 与固定发行证书 `3db49656...` 一致，同机三 QA 包未改）；实机确认 `/data/app/.../lib/arm64` 仅保留 `libapp.so`／`libdartjni.so`／`libflutter.so`（`libsqlite3.so` 持续剔除）、Android 16 冷重开（`PID 20377`）**0 运行时 `logcat` 异常**且再次导出 `DFBK2` 复核 `3/1/1` 与 `reminders_media_sha256`（`d033065a...`）逐字节一致；实机截图逐页核验首页 `全部 1` 隐藏空 `已完成 · 0`、AI 设置页新增 `本地模型／检测本地模型` 探测卡片、内容管理页新增未扫描引导提示、关于页显示 **`1.8.23 (94)`**；Pixel 当前 Wi‑Fi 访问 GitHub 超时导致应用内「检查更新」显示 `检查超时，请重试。`（`update_check_is_current: false`，公开 `latest` 已由本机独立 API 读回确认），详见 [android-upgrade-94-2026-11-22.json](benchmarks/android-upgrade-94-2026-11-22.json)（前版 `v1.8.22 (93)` 另已完成中文 Material `DatePicker`/`TimePicker`、搜索计数、命令面板、仪表盘、密钥显隐、局域网 `共享中` 与 `SharedTextBridge` 实机补验） | Android `v1.8.23 (94)` 正式包升级、三语精简运行时与新版核心 UI 核验已收口；11 月 23 日补验应用内「检查更新」与腾讯云真实播音转写均通过 |
| Android提醒 | 11月21日已在 Pixel 8 Pro **正式版 `com.yarnway.dontforget`（`v1.8.18 (89)`）**完整闭环实机验收：提前10分钟后台准时送达（`10:28:01`）→展开系统通知点击 **`15分钟后`**（`10:28:07`）→15分钟后后台准时二次送达（`10:43`）→点击通知正文直达 `事项详情`（`测试 89`）；测后已撤销临时通知权限至原始状态 | Android 正式包当前版本核心提醒闭环已收口；后续版本回归沿用同样实机门禁 |
| 普通事项提前提醒 | 快速录入与自动整理默认提前10分钟，可选5／10／15分钟。11月18–20日 Pixel 隔离包已验三档后台送达与改期旧时点零通知；11月21日 **正式版 `com.yarnway.dontforget`（`v1.8.18 (89)`）**实机通过任务编辑器设定事项时间（`10:38`）并选「提前 10 分钟」→`10:28:01` 后台首投→`15分钟后` 延后→`10:43` 后台二次送达→点击正文打开 `事项详情`；同日在 Windows 11 本机实测发现 `DontForget` 系统通知开关当前为关闭（`DisabledForApplication`），已修复 `WindowsToast.script()` 对禁用态的真实报错检测并在安装器补齐 `AppUserModelId\DontForget` 元数据注册（已随 **`v1.8.20+91`** 至 **`v1.8.22+93`** 实装并通过注册表实机核验），11月22日另在 Windows 11 实机 PowerShell 5.1 验真 **`v1.8.22`** 四类 Unicode 弯单引号（`U+2018`–`U+201B`）转义：未改用户 `DontForget` AUMID（`Enabled=0`）准确返回退出码 `2` `DisabledForApplication`，临时 AUMID 实投通知中心 `History.Count=1`→`0` 并干净清理（[windows-v1.8.22-runtime-verify-2026-11-22.json](benchmarks/windows-v1.8.22-runtime-verify-2026-11-22.json)） | Windows build 95 已实测 Toast 正文和「完成」动作写回，build 97 已由用户点击 Toast 正文打开对应事项。iPhone build 99 已实测后台投递及点击正文进入对应事项。 |
| Windows原生入口 | 85至94（`v1.8.14+85`→`v1.8.23+94`）均已完成本机覆盖升级验收。**`v1.8.23+94`** 一次性通过公开 CI 安装包（`13,269,364 B`／较 `v1.8.20` 累计 `-11.97%`，便携包 `-14.34%`）三轮运行中覆盖升级：① **跨版本 `SW_HIDE` 托盘隐藏态运行中升级（`1.8.22.93`→`1.8.23.94`，Inno 日志实录优雅释放互斥锁、RestartManager 0 占用、`2.36s` 退出码 `0`、全程零强杀，27/27 载荷与官方便携包逐字节一致、`MaterialIcons-Regular.otf` 为 `30,616 B`、无旧版冗余文件、`AppUserModelId\DontForget` 有效、CLI `--help`/`--add`/`--list` 全通、SQLite 回滚日志头 `[1, 1]` 与 `7/0/1` 及 DPAPI `1` 及普通重开 `PID 29948` 一致）**；② 可见运行态覆盖（`1.8.23.94`→`1.8.23.94`，`1.74s` 退出码 `0`，重开 `PID 19244`）；③ 自托盘隐藏态覆盖（`1.8.23.94`→`1.8.23.94`，`1.76s` 退出码 `0`，重开 `PID 18964`，测后 329.7 ms 优雅清理 `REMAINING_WIN_PROCS=0`）；前版 `v1.8.22+93` 另已实证 PowerShell 5.1 弯单引号 Toast 与冷启动 `pending_upgrade_exit_` 信号缓冲退出。此前已确认非活动隔离桌面 `WinSta0\exebox` 下 Windows DWM 不合成 Flutter ANGLE 客户端帧（`UIA_Nodes=2`） | Windows build 95 与 97 已在活动桌面验证快捷唤起、托盘退出和显示原窗口、真实中文录入重开、Toast 正文和动作、应用内更新检查。build 105 本地运行态覆盖及具名提示实测已完成。 |
| iPhone客户端 | 同身份覆盖 `1.8.24+104` 后打开及 USB 数据核对通过。build 99 已验语音编辑、两种发送、冷重开后重播及后台通知正文，用户自行验证旁白正常。build 104 已验松手前实时文字和进入编辑、删空退出的过渡。 | 在 build 105 补验中文输入、播放自然结束收起和带事项名的 5 秒完成提示。 |
| 界面与文案 | 首页和启动／托盘资源已改用统一品牌图标，手机分类列表去掉重复栏头；11月21日已在 Pixel 8 Pro 正式版完成大字号（`font_scale=1.3`，随后恢复 `1.0`）密度零溢出验收；`v1.8.20 (91)` 已在源码与永久性静态门禁 `test_ui_accessibility_lint.py` 清零全仓 `lib/ui/` 控件语义并经真实 TalkBack 复验；`v1.8.22 (93)` 完成明暗主题与 WCAG AA 象限配色升级并在 Pixel 8 Pro 实机复验中文选择器、搜索、命令面板、仪表盘与设置页；**`v1.8.23 (94)`** 进一步将浅色 Q2 象限色微调至 `#9E4706`（12% 淡底 `5.23:1` WCAG AA）、升级桌面宽卡右上角浮层零抖动悬停操作与单次完成「撤销」、「未来」分组、隐藏空 `已完成 · 0`、命令面板指令匹配、编辑页无框输入／清单回车／关联检索、AI 与同步双入口本地模型探测及内容管理未扫描引导，并在 Pixel 8 Pro 实机截图核验通过 | Android 正式包视觉、交互、三语选择器与读屏微调已收口；后续继续保持四平台正式包图标与静态无障碍门禁回归 |

## 阶段 48：数据保护与长期管理

**目标：正常备份恢复、升级和清理不丢记录、原件或凭据。**

- 已有普通／加密备份、附件往返、预检／确认／取消、错误密码、导出历史、外部引用保护与目录替换检查；新版本按相关变更选择回归，不重做整套容量实验。
- 11 月 23 日固定 Flutter 3.44.9 在 Windows 完成流式备份、恢复和附件定向回归，173 项通过，3 项因符号链接权限跳过。隔离合成数据另验普通及四附件加密往返，各 16 MiB。两组均核对恢复件与原件摘要和数据库冷重开，加密组还核对错误密码与取消的清理。此次使用小样本。[流式回归回执](benchmarks/stage48-streaming-backup-2026-11-23.json)
- 84后端已完成[6个真实空间不足场景](Windows_Backup_Disk_Full_2026-11-17.md)和[20个Windows实际进程中断场景](Windows_Recovery_Process_2026-11-17.md)。这些是已完成的限定范围，不再列为待办，也不推广为断电／GUI或所有平台通过。
- 导出历史保留最近20条位置元数据。清除位置记录支持取消、成功与失败反馈，并保护确认期间新增记录和未来格式数据。Pixel 独立包与正式版 `com.yarnway.dontforget`（`v1.8.18+89`，11月20日实机：`导出记录 (2)`→清除取消保留→确认清除成功反馈→最近导出卡片消失→冷重开历史为空，0 异常）均已完成实机验收。
- 内容管理显示已扫描材料的总大小，同一目录内的文件按清单计一次。仍可分别查看筛选结果与选中可释放空间。旧开发目录已接入现有的租约、SQLite 独占、校验和提交保护。11月20日 Pixel 隔离 QA 包已完成有真实附件与 48h 过期孤立原件（`4.11 KiB`）的清理闭环；11月21日已在 Pixel **正式版 `com.yarnway.dontforget`（`v1.8.18 (89)`）**实机验收：① 活跃附件保护（扫描共 `8.29 KiB`、`0 B` 可清理，`df_f89_doc.pdf`、`df_f89_img.png` 与 Windows 同步而来的 `win_formal89.txt` 均标示「仍被引用，保留」；非调试正式版沙箱受 24h 宽限期保护，不伪造系统时间强制删除）；② 完整 `DFBK2` 备份与两步确认恢复（`导入并预检备份`→`结构检查通过`→`核对恢复内容`→勾选确认后启用`替换并恢复`→冷重开后导出复核 `2/0/1` 与 `reminders_media_sha256` 逐字节一致）。原件清理继续保护回收站、归档、草稿、外部备份及历史恢复引用。
- 本机 Windows 11月21日实测：`DatabaseLocationMigrator.retainedSource` 对实机运行目录 `Roaming\com.yarnway.dontforget\DontForget\databases` 只读解析命中 `LocalAppData\DontForget\databases`；基于真实旧库（schema 16，3 条历史 QA 事项，SHA‑256 `56fdfedc...`）与 `notification-epoch.json` 的隔离全真副本已通过 `v1.8.18+89` 真实 `resolveAndMigrate`→schema 16→17 升级→`StorageBootstrap`→`RetainedMediaReferences.read`（`uncertain=false`，源字节 SHA‑256 保持一致）；实机 `LocalAppData\DontForget` 因含 `Signing/` 证书及 `credential-references/` 凭据引用保持只读不动（如确需原地删除旧库文件须由用户单独明确指令）。
- 凭据保持、恢复失败保全及每版最新备份属于基本质量要求；真实安全存储锁定穷举归入按需专项。

## 阶段 49：学习与跨设备完整工作流

**目标：完善现有采集与跨设备继续处理能力。**

| 任务 | 当前状态 | 下一步 |
| --- | --- | --- |
| 分享采集 | Pixel 已实测系统分享 PDF、图片、原生文件选择及预览。iPhone build 104 已验网页跳转和 PDF 原名，build 105 同身份覆盖保留 4 份草稿附件，用户实测旧 JPEG 与多页 PDF 可直接预览、PDF 可继续翻页。 | 后续版本继续复验系统分享与草稿预览。 |
| 局域网同步 | Windows 已实测默认端口冲突后换端口。11月21日已在 Pixel 8 Pro **正式版 `com.yarnway.dontforget`（`192.168.50.158`，`v1.8.18 (89)`）**与 Windows `v1.8.18+89` 隔离对端（`192.168.50.4:14697`，物理网卡优选，**零 USB 转发**）完成同一真实 Wi‑Fi 子网（`192.168.50.0/24`）4 次直连双向同步实机闭环：Windows 端实收正式版 PDF（`329 B`）与 PNG（`69 B`）原件 SHA‑256 逐字节一致，正式版实收 Windows 事项与附件 `win_formal89.txt`（`106 B`）并受内容管理保护；完成跨设备回收站移入差异采用（`移入本机回收站`）、恢复差异采用（`在本机恢复事项`）与第 4 次同步 0 差异收敛；此前亦已验证正式版服务端 `192.168.50.158:42888` 错误配对码 HTTP `401` 拒绝 | Windows／Pixel 的 Wi-Fi 同步已收口。iPhone 独立实机未验证，按用户要求结束本轮 |
| 学习与排程 | 计划管理、词条档案、批量改期、七天预测等已有实现和验收 | 维护已有功能；身份迁移、更多练习与预测扩展移入可选需求池 |

## 阶段 50：正式发布（build 120 已发布）

**目标：稳定后交付Windows／Linux／Android／iOS新版Release。**

1. 固定源码、版本、SDK与锁文件，完成必要回归和质量检查；不把CI内部候选写成已安装或已发布。
2. 核对四平台发行包版本、来源、摘要及平台签名／未签名状态；不移动旧标签或覆盖旧附件。
3. 每个Windows新版本：最新数据备份→旧／新包与实际版本核对→本机运行中正常覆盖→安装后文件、全字段、实际凭据与普通重开验证。关闭失败保留证据，不强关或冒记通过。
4. 可用手机分别最新保全、同身份升级及关键功能验收；设备不可用的范围明确列出。iPhone当前采用个人签名路径，安装与签名续期分别记录。
5. 历史版本 107（`v1.8.24`，来源 `0cedd94`）四平台七包、20附件已发布并独立读回（[v1.8.24](https://github.com/yarnway/dontforget/releases/tag/v1.8.24) · [发布读回回执](benchmarks/github-release-v1.8.24-2026-11-26.json)，[主线 CI 45785650633](https://github.com/yarnway/dontforget/actions/runs/45785650633)，[发布工作流 45841531776](https://github.com/yarnway/dontforget/actions/runs/45841531776)，旧版 `v1.8.23` 保留未改）；Windows 本机已通过公开正式安装包从托盘运行态优雅释放互斥锁并运行中覆盖（退出码 `0`、零强杀、`27/27` 载荷一致、`20/4/1` 与 4 份录音及 1 项 DPAPI 凭据及 `explorer.exe` 普通重开一致，[Windows 正式包回执](benchmarks/windows-upgrade-107-release-2026-11-26.json)）；Pixel 8 Pro 与 iPhone 同源码基线 build 107 覆盖保全与实机交互分别归档于 [Pixel 回执](benchmarks/pixel-upgrade-107-ci-2026-11-26.json) 与 [iPhone 回执](benchmarks/iphone-upgrade-107-2026-11-26.json)。后续版本按[发布策略](Release_Policy.md)发布并独立读回。macOS客户端、公证、商业签名及商店上架属于可选分发扩展，不附加为当前四平台发布的必做阶段。

## 本轮执行记录

### 11月22日 v1.8.23／build94 核心功能易用性、美观性、性能、稳定性优化与模块化重构正式发布及 Windows／Pixel 实机验收收口

- **源码**　固定发布提交 `8b35d753ac31602a0aacaa1ea78600c6ef6b9641`（版本号升至 `1.8.23+94`，44 个源码／测试文件变更，严格保持 schema 17、SQLite 回滚日志头 `[1, 1]`、`pubspec.lock` 与凭据存储格式不变）：
  - **批次 1（核心稳定性、数据安全与并发）**：修复 `NotificationService` 维护暂停期间窗口对账空值与心跳双触发竞态、`DatabaseHelper` 异常路径 `StorageDirectoryLease` 泄漏与重复关闭镜像拷贝、`LLMService` 异常象限／提前量越界与格式畸形未捕获类型错误并支持 `CancelToken` 取消重试、`LanSyncService` 慢连接超时／套接字泄漏／入站象限校验与媒体 `skipIds` 去重、`ContentCleanupService` 释放磁盘遍历期间 SQLite `EXCLUSIVE` 长占与消除 `O(N²)` 循环、序列化媒体写队列及 `ContextProfileNotifier` 失败回滚。
  - **批次 2（流式加密备份与离线录入解析）**：`StreamingBackupService`／`PortableBackupService`／`PortableBackupPanel` 改用单常驻 `_AesGcmWorker` Isolate＋`TransferableTypedData`＋单遍恢复解密（免 2× 60 万次 PBKDF2 与双倍全量解密）并支持密码错原地重试；`QuickReminderParser` 增加 500 字上限、中文「零X分」、复合相对时长、多段相对扫描、「明晚／今早」与独立 `3pm`；修复 `HomeController` 录音双异常永久锁死。
  - **批次 3–4（核心工作区、视觉美观、搜索、卡片与编辑体验）**：抽取 `task_snooze_picker.dart` 与 `task_category_picker_dialog.dart`；`ContextTriggerService` 新增 `hasPendingWifiTrigger`、45 秒 Wi‑Fi 冷却与 `runInShell: false`；浅色 Q2 象限色微调至 `#9E4706`（12% 淡底 `5.23:1` WCAG AA）并补齐主题焦点边框／底栏／提示令牌；修复主界面与工作区视图切换同步、搜索单遍投影（`TaskSearchIndex.project()`）计数一致与稳定 `ScrollController`、仅提醒时间逾期归类、「未来」明天／本周／更晚分组并隐藏空 `已完成 · 0`、桌面宽卡右上角零抖动悬停浮层与单次完成「撤销」、命令面板 `/study` 快捷键与多词前缀排序、阅读页 `Ctrl/Cmd+E` 与倒计时、编辑页无框输入双边框／清单回车直加／标题内联校验／可检索关联弹窗及 `TaskEditDialog` `'yearly'` 重复规则。
  - **批次 5（设置中心与内容管理重构）**：拆分 `settings_screen.dart` 为 `console_url_launcher.dart`、`local_engine_probe_section.dart`（AI／同步双入口）与 `lan_sync_section.dart`（接入 `UnsavedEditorScope.busy` 与更精准错误文案）；修复 `PreferencesScreen._save()` `finally` 复位与返回刷新 `共享中` 徽章；隔离 `ContentManagementPanel` 归档订阅（`_ArchiveTabView`）并新增未扫描引导态。
- **自动化**　本机固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过、`flutter analyze --no-pub` **0 问题**、全仓 `flutter test --no-pub` **2,726 通过／20 文档化 Windows 跳过／0 失败**（含 `test/v1_8_23_core_improvements_test.dart` 新增 13 项回归）、Python 脚本测试 **192 通过／6 跳过／0 失败**（含 `test_ui_accessibility_lint.py` 与 `test_bundle_size_optimizations.py`）；主线四平台 [CI 45035402012](https://github.com/yarnway/dontforget/actions/runs/45035402012) **7/7** 全绿。
- **安装包与发布**　经 [发布工作流 45039497093](https://github.com/yarnway/dontforget/actions/runs/45039497093) 正式发布 [v1.8.23](https://github.com/yarnway/dontforget/releases/tag/v1.8.23) 并设为 `latest`；独立 API 读回确认标签指向 `8b35d753ac31602a0aacaa1ea78600c6ef6b9641`、全部 20 附件完整且下载 SHA‑256 校验通过、旧版 `v1.8.22`（`8ecad7c`、20 附件）保持未改；四平台 7 包合计 `153,995,158 B`（`146.86 MiB`，较 `v1.8.22` 微增 `+0.23%`，较 `v1.8.20` 累计缩减 `-83.59 MiB`／`-36.27%`）：ARM64 APK `10,347,183 B`（`9.87 MiB`）、通用 APK `29,088,346 B`、AAB `62,594,930 B`、Windows Setup `13,269,364 B`、便携包 `15,740,163 B`、Linux `12,712,995 B`、iOS 未签名 IPA `10,242,177 B`（`9.77 MiB`），详见 [github-release-v1.8.23-2026-11-22.json](benchmarks/github-release-v1.8.23-2026-11-22.json)。
- **Windows 本机官方 CI 三轮运行中升级验收（全 PASS，全程零强杀）**：
  - **跨版本 `SW_HIDE` 托盘隐藏态运行中升级（`1.8.22.93`→`1.8.23.94`）**：详见 [windows-upgrade-94-ci-tray-hidden-running-2026-11-22.json](benchmarks/windows-upgrade-94-ci-tray-hidden-running-2026-11-22.json)。最新数据备份后禁止强关覆盖，托盘隐藏态 `v1.8.22.93`（`PID 36392`）优雅释放互斥锁、RestartManager 0 占用、`2.36s` 退出码 `0`；实装 27/27 载荷与官方便携包逐字节一致、PE `1.8.23.94`、`MaterialIcons-Regular.otf` `30,616 B`、无旧版残留、`AppUserModelId\DontForget` 有效、CLI `--help`/`--add`/`--list` 全通、SQLite `[1, 1]` 与三表（`7/0/1`）及 DPAPI 凭据（`1` 项）全量一致，普通重开（`PID 29948`）稳定运行。
  - **可见运行态与自托盘隐藏态升级（`1.8.23.94`→`1.8.23.94`）**：详见 [windows-upgrade-94-ci-visible-running-2026-11-22.json](benchmarks/windows-upgrade-94-ci-visible-running-2026-11-22.json) 与 [windows-upgrade-94-ci-self-tray-hidden-2026-11-22.json](benchmarks/windows-upgrade-94-ci-self-tray-hidden-2026-11-22.json)，耗时 `1.74s` 与 `1.76s`、均退出码 `0`、27/27 载荷与业务／凭据及普通重开（`PID 19244` / `18964`）通过，测后 `329.7 ms` 优雅清理（`REMAINING_WIN_PROCS=0`）。
- **Pixel 8 Pro 正式版官方 CI 升级与新版 UI 实机核验（PASS，含更新检查网络超时如实留存）**：详见 [android-upgrade-94-2026-11-22.json](benchmarks/android-upgrade-94-2026-11-22.json)。升级前应用内导出明文 `DFBK2` 备份（`3/1/1`、`d033065a...`）→同签名覆盖公开 CI ARM64 `v1.8.23 (94)`（`10,347,183 B`，实装 SHA‑256 `f9b58ef9...` 与固定证书 `3db49656...` 一致，同机三 QA 包未改）→实机核验 `/data/app/.../lib/arm64` 不含 `libsqlite3.so`→Android 16 冷重开（`PID 20377`）**0 运行时 `logcat` 异常**且再次导出 `DFBK2` 复核 `3/1/1` 与逻辑摘要逐字节一致→实机截图确认首页隐藏空 `已完成 · 0`、AI 设置页新增 `本地模型／检测本地模型` 卡片、内容管理页显示未扫描引导文案、关于页显示 **`1.8.23 (94)`**；因 Pixel 当前 Wi‑Fi 访问 GitHub 超时，应用内「检查更新」显示 `检查超时，请重试。`（已如实记录，不冒记通过），测后恢复 `WeType` 与 `font_scale=1.0` 并返回桌面。
- **文档同步**：新增 [Release_1.8.23_94_2026-11-22.md](Release_1.8.23_94_2026-11-22.md)，同步更新 `README.md`、`docs/User_Guide.md`、`docs/Architecture_Design.md`、`docs/Development_Plan.md`、`docs/Packaging_and_Deployment.md`、`docs/iOS_Sideload_Windows.md`、`docs/Release_Policy.md`、`docs/Task_Resume_Checkpoint.md` 与本台账。

### 11月22日 v1.8.22／build93 发布后实机专项补验（Pixel 8 Pro 全链路＋Windows 11 弯单引号 Toast／冷启动信号缓冲）与全仓任务文档同步

- **源码与安装包**　无产品源码、版本号或公开 Release 改动（继续固定公开已发 [v1.8.22／build93](https://github.com/yarnway/dontforget/releases/tag/v1.8.22)，来源 `8ecad7c9526856c5f9ba4c307984607d4636d688`）。
- **自动化复核**　本机固定 Flutter `3.44.9` 下 `python scripts/check_flutter_version.py --strict` 通过、`flutter analyze --no-pub` 0 问题、定向 `flutter test`（`stability_and_polish_v1_8_22_test.dart` / `performance_optimizations_test.dart` / `l10n_integrity_test.dart`）17/17 通过、Python 脚本全套回归 **192 通过／6 跳过／0 失败**，并校验全部更新后文档零失效相对链接。
- **Pixel 8 Pro 正式版 `v1.8.22 (93)` 实机专项补验（PASS，零用户数据改动）**：详见 [android-v1.8.22-feature-verify-2026-11-22.json](benchmarks/android-v1.8.22-feature-verify-2026-11-22.json)。在 Android 16 竖屏（`1008×2244`）上依次实测：`TaskReaderScreen`→`TaskEditScreen` 打开真实中文 Material **`DatePicker`**（`选择日期`/`2026年11月`/`一..日`）与 **`TimePicker`**（`选择时间`），直接验证三语 `AppMaterialLocalizationsDelegate` 与自定义 `DateSymbols` 零 `LocaleDataException`；`TaskSearchPanel` 实时筛选芯片计数（`全部 · 1`）；命令面板按键帽（`↑↓`/`Enter`/`Esc`）；`DashboardScreen` 三色 KPI 与象限百分比占比；`PreferencesScreen` `AI 服务 · 仅本地模式`、`SettingsScreen` API 密钥显隐切换（`显示密钥`↔`隐藏密钥`）与开启局域网服务端后 `设备与同步 · 共享中` 动态徽章（测后关闭）；`SharedTextBridge.kt` 后台执行器实时 `ACTION_SEND` 投递至分享草稿并经 UI 删除清理（测后「暂无分享草稿」、首页 `全部 1` 保持不变、0 `logcat` 异常、`WeType`／`font_scale=1.0` 保持）。
- **Windows 11 `v1.8.22+93` 实机专项补验（PASS，零用户数据／通知设置改动）**：详见 [windows-v1.8.22-runtime-verify-2026-11-22.json](benchmarks/windows-v1.8.22-runtime-verify-2026-11-22.json)。① 实机 PowerShell 5.1 使用含 ASCII `'`、四类 Unicode 弯单引号（`U+2018`–`U+201B`）、反引号与 `$env:TEMP` 的文本实测 `WindowsToast`：保持用户 `DontForget` AUMID（`Enabled=0`）不变时准确返回退出码 `2` `DisabledForApplication`（零语法错误）；临时 AUMID 实投通知中心（`History.Count=1`→`0`）并在 `finally` 删除注册表项。② 实装 `dont_forget.exe`（`1.8.22+93`）启动并在 `OnCreate()` 注册 `Local\DontForget.GracefulUpgradeExit` 瞬间（`307.33 ms`）立即发信号，验证 `pending_upgrade_exit_` 冷启动缓冲并在 `557.0 ms` 内优雅退出（退出码 `0`、`REMAINING_WIN_PROCS=0`），SQLite 回滚日志头 `[1, 1]`、三表（`7/0/1`）全行摘要与 `flutter_secure_storage.dat`（`742 B`）SHA‑256 逐字节不变。
- **全仓任务与工程文档同步**：全面更新 `README.md`、`docs/User_Guide.md`、`docs/Architecture_Design.md`（修正历史误写 `WAL` 为真实 SQLite 回滚日志 `[1, 1]`）、`docs/Developer_Guide.md`（修正工作流文件名为 `.github/workflows/publish_platform_release.yml`）、`docs/Packaging_and_Deployment.md`、`docs/iOS_Sideload_Windows.md`、`docs/Development_Plan.md`、`docs/Task_Resume_Checkpoint.md`、`docs/Release_1.8.22_93_2026-11-22.md`、`docs/Release_Policy.md` 与本台账。

### 11月22日 v1.8.22／build93 稳定性、美观性、易用性、性能与包体综合迭代正式发布及 Windows／Pixel 实机验收全闭环

- **源码**　固定发布提交 `8ecad7c9526856c5f9ba4c307984607d4636d688`（版本号升至 `1.8.22+93`，严格保持 schema 17、SQLite 回滚日志头 `[1, 1]` 与凭据存储格式不变）：
  - **稳定性加固**：Windows 原生 `WM_FONTCHANGE` 空引擎保护、`WM_COPYDATA` 有界读取与冷启动握手前协议／升级信号缓冲、`WindowsToast` PowerShell 5.1 弯单引号转义与 10 秒超时收口；Android `SharedTextBridge` 并发同步、过期目录清理与后台流拷贝防 ANR；`DesktopUpgradeExit.prepare()` 原子回滚、`WorkspaceDrafts.putAll` 结清旧防抖等待者、`HomeController` 录音取消／恢复重试加固、`LLMService.chatCompletionsUrl()` 规范化与 30 秒 `sendTimeout`、`MultiAgentService` 模型名对齐、局域网同步回调 `mediaRecordsProvider` 刷新及媒体播放报错竞态修复。
  - **美观性与易用性升级**：优化浅色表面层次与明暗双主题 WCAG AA `AppTheme.quadrantColor`/`quadrantIcon`；桌面宽卡悬停快捷操作、逾期一键延后与自定义时间、输入栏可交互时间胶囊、工作区页签计数与「全部」空态引导、`N`/`Ctrl+N` 与 `1`–`4` 快捷键、命令面板按键帽、胶囊搜索栏与筛选计数；阅读页 `Escape` 返回／倒计时／清单进度条、编辑页统一 `Material` 分节卡片／48dp 触控热区／未保存圆点、仪表盘三色 KPI 与等宽数字及占比百分比、偏好设置 AI／同步状态徽章（保持 LAN 懒加载）、设置页 API 密钥显隐切换及 `InlineFeedback` 语义色与首帧可读入场动画。
  - **性能与包体再瘦身**：新增三语框架本地化代理 `lib/l10n/framework_localizations.dart` 树摇 116 套未用语言表与 122 套日期符号；Android 启用 `resourceConfigurations` 剔除 69 套无用系统语言资源并排除 `kotlin_builtins`；Windows／Linux 移除 `packages/record_web` 并在 `[InstallDelete]` 清理旧版残留；冷启动预读语言避免重复通知渠道初始化、高频正则静态提升与双向链接分词缓存、内存直更删除／清空事项、`O(N+M)` 批量元数据与例程保存、`KnowledgeGraphView`/`VoiceCaptureFeedback` `RepaintBoundary` 与 `TextPainter` 缓存及 `Riverpod` `select(...)` 收窄。
- **自动化**　本机固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过、`flutter analyze --no-pub` 0 问题、全仓 `flutter test` **2,713 通过／20 文档化 Windows 跳过／0 失败**（含新增 `test/stability_and_polish_v1_8_22_test.dart` 8 项回归）、Python 脚本测试 **192 通过／6 跳过／0 失败**（含 `test_ui_accessibility_lint.py` 与扩展后的 `test_bundle_size_optimizations.py`）；主线四平台 [CI 44987637794](https://github.com/yarnway/dontforget/actions/runs/44987637794) **7/7** 全绿。
- **安装包与发布**　经 [发布工作流 44989612452](https://github.com/yarnway/dontforget/actions/runs/44989612452) 正式发布 [v1.8.22](https://github.com/yarnway/dontforget/releases/tag/v1.8.22) 并设为 `latest`；独立 API 读回确认标签指向 `8ecad7c9526856c5f9ba4c307984607d4636d688`、全部 20 附件完整且下载 SHA‑256 校验通过、旧版 `v1.8.21`（`7cc4e8e`、20 附件）保持未改；四平台 7 包合计 `153,641,831 B`（`146.52 MiB`，较 `v1.8.21` 再减 `-3.27 MiB`／`-2.18%`，较 `v1.8.20` 累计缩减 `-83.93 MiB`／`-36.42%`）：ARM64 APK `10,321,255 B`（`9.84 MiB`）、通用 APK `29,009,290 B`、AAB `62,430,868 B`、Windows Setup `13,251,976 B`、便携包 `15,719,636 B`、Linux `12,688,990 B`、iOS 未签名 IPA `10,219,816 B`（`9.75 MiB`），详见 [github-release-v1.8.22-2026-11-22.json](benchmarks/github-release-v1.8.22-2026-11-22.json)。
- **Windows 本机官方 CI 三轮运行中升级验收（全 PASS，全程零强杀）**：
  - **跨版本 `SW_HIDE` 托盘隐藏态运行中升级（`1.8.21.92`→`1.8.22.93`）**：详见 [windows-upgrade-93-ci-tray-hidden-running-2026-11-22.json](benchmarks/windows-upgrade-93-ci-tray-hidden-running-2026-11-22.json)。最新数据备份后禁止强关覆盖，`Local\DontForget.GracefulUpgradeExit` 在 **213 ms** 内优雅关闭托盘隐藏态 `v1.8.21.92`（RestartManager 0 占用，退出码 `0`）；`[InstallDelete]` 100% 清除 `packages\record_web` 残留；实装 27/27 载荷与官方便携包逐字节一致、PE `1.8.22.93`、`MaterialIcons-Regular.otf` 为 `30,580 B`、`AppUserModelId\DontForget` 有效、CLI `--help`/`--add`/`--list` 全通、SQLite 回滚日志头 `[1, 1]` 与三表（`7/0/1`）及 DPAPI 凭据（`1` 项）全量一致，普通重开（`PID 37232`）稳定运行。
  - **可见运行态与自托盘隐藏态升级（`1.8.22.93`→`1.8.22.93`）**：详见 [windows-upgrade-93-ci-visible-running-2026-11-22.json](benchmarks/windows-upgrade-93-ci-visible-running-2026-11-22.json) 与 [windows-upgrade-93-ci-self-tray-hidden-2026-11-22.json](benchmarks/windows-upgrade-93-ci-self-tray-hidden-2026-11-22.json)，耗时分别 `1.79s` 与 `1.76s`、均退出码 `0`、27/27 载荷与业务／凭据及普通重开通过，测后 269.8 ms 优雅清理测试进程（`REMAINING_WIN_PROCS=0`）。
- **Pixel 8 Pro 正式版官方 CI 升级与新版 UI／瘦身运行时验收（PASS）**：详见 [android-upgrade-93-2026-11-22.json](benchmarks/android-upgrade-93-2026-11-22.json)。升级前应用内导出明文 `DFBK2` 备份（`3/1/1`、`d033065a...`）→同签名覆盖公开 CI ARM64 `v1.8.22 (93)`（`10,321,255 B`，实装 SHA‑256 `4f3a18a4...` 与固定证书 `3db49656...` 一致，同机三 QA 包未改）→实机核验 `/data/app/.../lib/arm64` 不含 `libsqlite3.so`→Android 16 冷重开（`PID 29578`）零异常且再次导出 `DFBK2` 复核 `3/1/1` 与逻辑摘要逐字节一致→实机横屏暗色截图目视确认新版页签计数徽章（`全部 1`）与 `AI 服务 · 仅本地模式` 徽章渲染完整→关于页显示 **`1.8.22 (93)`**，更新检查首次网络波动失败后单次只读重试返回 **`已是最新发布版 / 公开版本 1.8.22 (93)`**，恢复原始输入法与桌面基线。

### 11月22日 v1.8.21／build92 性能与全平台安装包瘦身迭代正式发布、四平台 7 包独立读回与本机 Windows／Pixel 实机验收全闭环

- **源码**　固定发布提交 `7cc4e8e1e848a2b8c7d1e3cf11da9b28202cbd0b`（版本号升至 `1.8.21+92`，严格保持 schema 17、SQLite 回滚日志头 `[1, 1]` 与凭据存储格式不变）：
  - **安装包瘦身**：移除 `cupertino_icons` 与 `sqlite3_flutter_libs`；移除冷启动全量 `package:timezone/data/latest.dart`（改用 `tz.UTC` 零开销初始化）；精简托盘专用 `assets/app_icon.ico` 至 ≤64px；五平台构建启用 `--split-debug-info=build/symbols/<platform>`，规避 Flutter 3.44.9 桌面端 `tool_backend.dart` 图标树摇引号缺陷使 `MaterialIcons-Regular.otf` 缩减 98.2%（`1.65 MB` → `30 KB`）并清理增量 `flutter_assets`；新增 `scripts/prune_windows_bundle.py` 基于 PE 导入表裁剪 7 个未用 CRT DLL 与 `dartjni.dll`，Inno Setup 升级 `lzma2/ultra64` 固实压缩并新增 `[InstallDelete]` 清理旧版残留，便携 ZIP／Linux `.tar.gz` 启用 9 级压缩；Android 启用 `jniLibs.useLegacyPackaging = true` 并剔除桌面 FFI 库 `libsqlite3.so` 与 `DebugProbesKt.bin`／冗余元数据。
  - **运行时性能**：引导阶段提供单次 `DataGeneration` 绑定 `BootstrapSnapshot` 消除冷启动 4 次重复 `Settings` 读取与 2–4 次全表扫描；桌面端并行 `windowManager.ensureInitialized()` 与存储引导；SQLite `onOpen` 增设纯会话级 `cache_size = -8000`／`temp_store = MEMORY`／`busy_timeout = 5000`；`AudioPlayer`／`AudioRecorder` 懒初始化；提醒对账／取消增加快路径、出发例程 `O(1)` 判重、共享 `workspaceRemindersProvider`、草稿 350 ms 防抖合并写盘与 `flushPending()`；记忆化 `Reminder.occurrenceIdentity`、精细收窄根组件／底栏／首页／卡片 `select(...)` 重建范围、合并 10 秒心跳扫描并缓存完成数与 `findChildIndexCallback`、为图标与本地图片增加 `cacheWidth`／`ResizeImage` 解码上限。
- **自动化**　本机固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过、`flutter analyze --no-pub` 0 问题、全仓 `flutter test` **2,705 通过／20 文档化 Windows 跳过／0 失败**（含 `test/performance_optimizations_test.dart`）、Python 脚本测试 **192 通过／6 跳过／0 失败**（含 `scripts/tests/test_bundle_size_optimizations.py`）；主线四平台 [CI 44942853490](https://github.com/yarnway/dontforget/actions/runs/44942853490) **7/7** 首次全绿（含 Linux／Windows 全量测试、五平台打包及 Windows 安装器／桌面启动冒烟）。
- **安装包与发布**　经 [发布工作流 44945602264](https://github.com/yarnway/dontforget/actions/runs/44945602264) 正式发布 [v1.8.21](https://github.com/yarnway/dontforget/releases/tag/v1.8.21) 并设为 `latest`；独立 API 读回确认标签指向 `7cc4e8e1e848a2b8c7d1e3cf11da9b28202cbd0b`、全部 20 附件完整且下载 SHA‑256 校验通过、旧版 `v1.8.20`（`b820337`、20 附件）保持未改，四平台 7 包合计减少 **`84,581,871 B`（`-80.66 MiB`／`-35.00%`）**：ARM64 APK `-60.83%`（`10,664,355 B`）、通用 APK `-62.27%`（`29,773,890 B`）、AAB `-15.47%`（`63,827,509 B`）、Windows Setup `-11.03%`（`13,410,865 B`）、Windows 便携包 `-13.10%`（`15,967,858 B`）、Linux `-12.67%`（`12,951,085 B`）、iOS 未签名 IPA `-10.73%`（`10,470,373 B`），详见 [github-release-v1.8.21-2026-11-22.json](benchmarks/github-release-v1.8.21-2026-11-22.json)。
- **Windows 本机官方 CI 三轮运行中升级验收（全 PASS，全程零强杀）**：
  - **跨版本 `SW_HIDE` 托盘隐藏态运行中升级（`1.8.20.91`→`1.8.21.92`）**：详见 [windows-upgrade-92-ci-cross-tray-hidden-2026-11-22.json](benchmarks/windows-upgrade-92-ci-cross-tray-hidden-2026-11-22.json)。最新数据备份后禁止强关覆盖，`Local\DontForget.GracefulUpgradeExit` 在 **215 ms** 内优雅关闭托盘隐藏态 `v1.8.20.91`（退出码 `0`）；`[InstallDelete]` 100% 清除 9 项旧版多余 DLL／`cupertino_icons` 残留；实装 29/29 载荷与官方便携包逐字节一致、PE `1.8.21.92`、`MaterialIcons-Regular.otf` 为 `30,048 B`、`AppUserModelId\DontForget` 有效、CLI `--help`/`--add`/`--list` 全通、SQLite 回滚日志头 `[1, 1]` 与三表（`7/0/1`）及 DPAPI 凭据（`1` 项）全量一致，裁剪后 3-CRT-DLL `v1.8.21.92` 普通重开（`PID 33544`）稳定运行。
  - **可见运行态与自托盘隐藏态升级（`1.8.21.92`→`1.8.21.92`）**：详见 [windows-upgrade-92-ci-visible-running-2026-11-22.json](benchmarks/windows-upgrade-92-ci-visible-running-2026-11-22.json) 与 [windows-upgrade-92-ci-self-tray-hidden-2026-11-22.json](benchmarks/windows-upgrade-92-ci-self-tray-hidden-2026-11-22.json)，均退出码 `0`、29/29 载荷与业务／凭据及普通重开通过，测后 265.6 ms 优雅清理测试进程（`REMAINING_WIN_PROCS=0`）。
- **Pixel 8 Pro 正式版官方 CI 升级与瘦身运行时验收（PASS）**：详见 [android-upgrade-92-2026-11-22.json](benchmarks/android-upgrade-92-2026-11-22.json)。升级前应用内导出明文 `DFBK2` 备份（`3/1/1`、`d033065a...`）→同签名覆盖公开 CI ARM64 `v1.8.21 (92)`（`10,664,355 B`，实装 SHA‑256 `8da7e521...` 与固定证书 `3db49656...` 一致，同机三 QA 包未改）→实机核验 `/data/app/.../lib/arm64` 不含 `libsqlite3.so`→Android 16 冷重开（`PID 28138`）零异常且再次导出 `DFBK2` 复核 `3/1/1` 与逻辑摘要逐字节一致→实机截图确认 30 KB 树摇图标渲染完整→关于页显示 **`1.8.21 (92)`** 且检查更新返回 **`已是最新发布版`**，恢复原始输入法与桌面基线。

### 11月21日 v1.8.20／build91 Windows 官方 CI 三模式覆盖升级（含 `SW_HIDE` 托盘隐藏态 207 ms 自动优雅关闭实证）与 Pixel 8 Pro 正式版升级＋TalkBack 复验全部收口

- **源码**　无产品源码变更（全程验证已公开发布的 `v1.8.20` 官方 CI 产物，固定来源 `b820337968b9fa7279928aa87eab5234f387dfba`，未改动任何发布标签或公开附件）。
- **自动化**　沿用固定提交已 7/7 通过的主线四平台 [CI 44887222048](https://github.com/yarnway/dontforget/actions/runs/44887222048) 与发布工作流 [44889388558](https://github.com/yarnway/dontforget/actions/runs/44889388558)。
- **安装包**　全程使用已独立读回并校验 SHA‑256 的公开 Release 附件：`DontForget_Setup_v1.8.20.exe`（`6419ed53...`）、`DontForget_Windows_Portable_v1.8.20.zip`（`744456df...`）与 `DontForget_Android_arm64_v1.8.20.apk`（`43839827...`，固定发行证书 `3db49656...`）。
- **Windows 本机续验（与初验退出码 `5` 失败回执严格分列）**：
  - **续验 1（用户退出后官方 CI 覆盖安装，PASS）**：详见 [windows-upgrade-91-ci-post-exit-2026-11-21.json](benchmarks/windows-upgrade-91-ci-post-exit-2026-11-21.json)。用户退出旧版 `v1.8.19.90`（`PID 28900`）后，完成最新数据与 SQLite 在线备份→覆盖安装（`1.8.19.90`→`1.8.20.91`，退出码 `0`）→38 载荷与官方便携包逐字节一致、PE `1.8.20.91`、CLI `--help`（`rc=0`，`DontForget CLI v1.8.20`）／`--add "   "`（`rc=2`）／`--list`（`rc=0`，10 行输出）、SQLite schema 17 `7/0/1` 全字段与 DPAPI 凭据（`1` 项）及普通重开（`PID 14840`）一致；并实机核验注册表 `HKCU\Software\Classes\AppUserModelId\DontForget`（`DisplayName="DontForget"`、`IconUri` 指向实装 `app_icon.png`）。
  - **续验 2（同桌面可见运行中官方 CI 覆盖升级，PASS，禁止强关）**：详见 [windows-upgrade-91-ci-running-followup-2026-11-21.json](benchmarks/windows-upgrade-91-ci-running-followup-2026-11-21.json)。对运行中 `v1.8.20.91`（`PID 14840`）完成最新备份→`/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS` 正常关闭覆盖（退出码 `0`）→38 载荷、PE `1.8.20.91`、CLI、SQLite `7/0/1`、DPAPI `1` 及普通重开（`PID 35424`）全部通过。
  - **续验 3（`SW_HIDE` 托盘隐藏态官方 CI 安装器运行中自动优雅退出升级，PASS，禁止强关）**：详见 [windows-upgrade-91-ci-tray-hidden-running-2026-11-21.json](benchmarks/windows-upgrade-91-ci-tray-hidden-running-2026-11-21.json)。对运行中 `PID 35424` 调用 `ShowWindow(SW_HIDE)` 隐藏主窗（`window_visible_after_sw_hide=false`）并确认 `Local\DontForget.GracefulUpgradeExit` 已注册后，执行最新备份→直接运行公开 CI `DontForget_Setup_v1.8.20.exe`（`/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS`）：Inno Setup 日志实录信号投递后仅 **207 ms** 即收到 `DontForget released single-instance mutex gracefully.`、RestartManager 检测零占用、总耗时 `1.89s` 退出码 `0`（全程零强杀）；38 载荷、PE `1.8.20.91`、`AppUserModelId\DontForget`、CLI、`7/0/1`、DPAPI `1` 及普通重开（`PID 33716`）全部一致；测后通过优雅退出事件在 `273.8 ms` 内干净释放测试进程（无残留锁）。
- **Pixel 8 Pro 正式版续验（PASS）**：
  - **同签名保全升级（`1.8.19 (90)`→`1.8.20 (91)`）**：详见 [android-upgrade-91-2026-11-21.json](benchmarks/android-upgrade-91-2026-11-21.json)。升级前应用内导出明文 `DFBK2` 备份（`2/0/1`、`b4d0a324...`）→同签名覆盖公开 ARM64 `v1.8.20 (91)`（实装 APK SHA‑256 `43839827...` 与公开附件一致，同机三 QA 包未动）→冷重开（`PID 25558`）复核 `2/0/1` 与逻辑摘要逐字节一致并清空临时导出记录；关于页显示 **`1.8.20 (91)`**，检查更新返回 **`已是最新发布版`**。
  - **真实 Android TalkBack 视觉与语义复验**：详见 [pixel-formal-91-talkback-2026-11-21.json](benchmarks/pixel-formal-91-talkback-2026-11-21.json)。实机开启 `TalkBackService` 单击 `按住说话` 打开无障碍录音浮层，三按钮均严格 `>= 48dp` 且截图确认不透明深色底（`#2B2B2B`＋纯白文字）`取消` 按钮清晰醒目；点击 `转文字编辑` 触发顶部 `InlineFeedback`（`"请核对文字，或发送原语音。"`），Accessibility 树确认 0 未加标签 `NAF` 控件、关闭图标精确暴露为 `clickable=true` / `content-desc="关闭"` / `108×108px = 48×48dp`、外层横幅误标计数为 **`0`**、0 Flutter 异常；测后完整恢复 `enabled_accessibility_services=null`、`accessibility_enabled=0`、撤销 `RECORD_AUDIO` 与 `WeType`/`font_scale=1.0` 基线。

### 11月21日 v1.8.20／build91 四平台正式发布、20 附件独立读回与 Windows 初验留证（待 Windows 退出旧版 `PID 28900` 与 Pixel 解锁续验）

- **源码**　固定发布提交 `b820337968b9fa7279928aa87eab5234f387dfba`（版本号升至 `1.8.20+91`、`lib/main.dart` CLI 版本对齐 `v1.8.20`、更新 `docs/Changelog.md` 与 `docs/Release_Notes_v1.8.20.md`，整合托盘优雅升级退出、Toast 禁用态报错与 AUMID 注册、`InlineFeedback` 关闭语义与 TalkBack「取消」WCAG AAA 高对比度及全仓无障碍静态门禁；不更改 schema 17、依赖锁文件或既有凭据存储格式）。
- **自动化**　本机固定 Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过、`flutter analyze --no-pub` 0 问题、`report_windows_skipped_tests.py` 通过（14 项文档化 Windows 跳过）、Python 脚本测试 **189 通过／6 跳过／0 失败**；固定提交主线 [CI 44887222048](https://github.com/yarnway/dontforget/actions/runs/44887222048) **7/7** 全部通过（含 Linux／Windows 质量测试、五平台构建及 Windows Server 2022 安装／升级／卸载冒烟）。
- **安装包与发布**　经 [发布工作流 44889388558](https://github.com/yarnway/dontforget/actions/runs/44889388558)（`prepare`＋`publish` 全绿）正式发布 [v1.8.20](https://github.com/yarnway/dontforget/releases/tag/v1.8.20) 并设为 `latest`；独立 API 读回确认标签指向 `b820337968b9fa7279928aa87eab5234f387dfba`、全部 20 个附件完整且下载校验 SHA‑256 一致、Android ARM64 APK（`43839827...`）经本地 `apksigner` 校验固定发行证书 `3db49656...`、iOS 未签名 IPA（`6e17e62c...`）与 `PlugIns/ReminderActivity.appex` `1.8.20+91` 校验通过、旧版 `v1.8.19`（`6eedd2a`、20 附件）保持未改，详见 [github-release-v1.8.20-2026-11-21.json](benchmarks/github-release-v1.8.20-2026-11-21.json)。
- **本机／真机验收（严格分层，不冒记通过）**：
  - **Windows 官方 CI 便携包 CLI 校验（PASS）**：实测 `DontForget_Windows_Portable_v1.8.20.zip`（`744456df...`）PE 版本 `1.8.20.91`，CLI `--help` 管道返回码 `0`（输出 `DontForget CLI v1.8.20`）、`--add "   "` 返回码 `2`、实机持锁态 `--list` 返回码 `75`（`Local data is in use`）。
  - **Windows 本地与 CI 安装器运行中覆盖初验（FAIL，退出码 `5`，原始证据完整留存）**：用户桌面当前运行旧版 `v1.8.19.90`（`PID 28900`，尚不含本版 `Local\DontForget.GracefulUpgradeExit` 事件）。本地包（[windows-upgrade-91-2026-11-21.json](benchmarks/windows-upgrade-91-2026-11-21.json)）与公开 CI 安装器（[windows-upgrade-91-ci-2026-11-21.json](benchmarks/windows-upgrade-91-ci-2026-11-21.json)）均先完成最新数据与 SQLite 在线备份，严格以 `/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS`（禁止强杀）尝试覆盖并因跨桌面无可见主窗回滚退出码 `5`；回滚后实装保持 `1.8.19.90`、SQLite 三表（`7/0/1`）哈希与 DPAPI 凭据（`1` 项）完整无损。待用户正常退出 `PID 28900` 后立即续验退出后安装（含 `AppUserModelId\DontForget` 核验）、同桌面运行中升级与 **`SW_HIDE` 托盘隐藏态官方安装器自动优雅关闭升级实证**。
  - **Pixel 8 Pro 正式版升级与 TalkBack 复验（待用户解锁 PIN 后执行）**：设备 `43201FDJG000M7` 当前处于 Android 16 定期安全锁定（`"需要锁定设备以提高安全性。已有一段时间未使用 PIN 码了。"`），严守不绕过锁屏与「先应用内导出最新备份再覆盖安装」约束，暂保持 `1.8.19 (90)`，待解锁后立即执行 `1.8.19 (90)`→`1.8.20 (91)` 保全升级与真实 TalkBack 复验。

### 11月21日 Windows 11 本机 Toast 禁用态检测与 AUMID 注册修复、WinRT 通知投递实证与主线 CI 7/7 通过

- **源码**　提交 `b3d016b4197d842741931e45680ac9a4f9994463`（基于已通过 [CI 44883472602](https://github.com/yarnway/dontforget/actions/runs/44883472602) 7/7 的主线 `fcba535`，未改公开 `v1.8.19` 标签或附件）：
  - **Windows Toast 禁用态准确报错（`lib/services/windows_toast.dart`）**：本机 Windows 11（Build 26300）实测发现当应用通知在系统设置中关闭（`Enabled=0` → `ToastNotifier.Setting == DisabledForApplication`）时，`$notifier.Show(...)` 仍退出码 `0` 导致静默误报成功；且实证 PowerShell 5.1 WinRT 桥在通知开启时返回 `$null`、禁用时返回非空枚举。现改为精确判断 `if ($null -ne $notifier.Setting -and $notifier.Setting -ne [Windows.UI.Notifications.NotificationSetting]::Enabled)`，输出诊断 stderr 并返回退出码 `2`，同步更新 `test/windows_toast_test.dart`。
  - **Windows 安装器补齐 `AppUserModelId\DontForget` 元数据注册（`windows_installer/installer.iss`、`scripts/tests/test_windows_runner_cli.py`）**：写入 `HKCU\Software\Classes\AppUserModelId\DontForget`（`DisplayName` 与 `IconUri` 指向应用品牌图标，卸载自动清理），改善 Windows 10/11 通知中心图标与名称显示。
- **自动化**　前序主线加固提交 `fcba535`（含 Windows 托盘优雅退出通道、浮动提示条关闭语义、TalkBack「取消」对比度与 `test_ui_accessibility_lint.py`）已通过四平台 [CI 44883472602](https://github.com/yarnway/dontforget/actions/runs/44883472602) **7/7**（含 Windows Server 2022 `smoke_windows_installer.ps1` 安装／升级／卸载冒烟）；本提交 `b3d016b` 在固定 Flutter `3.44.9` 下 `flutter analyze --no-pub` 0 问题、`test/windows_toast_test.dart` 13/13 通过、全量 Python 脚本测试 **189 通过／6 跳过／0 失败**，Inno Setup 6.7.3 编译验证通过（12.0s）。
- **本机实测（[windows-toast-and-host-verify-2026-11-21.json](benchmarks/windows-toast-and-host-verify-2026-11-21.json)）**：
  - **协议与快捷方式**：确认本机已装 `v1.8.19.90` 的 `HKCU\Software\Classes\dontforget` 协议指向实装 `dont_forget.exe "%1"`，开始菜单 `DontForget.lnk` 属性库 `System.AppUserModel.ID` 为 `DontForget`。
  - **真实 Windows 11 Toast**：① 针对本机当前被用户关闭通知的 `DontForget`（`Enabled=0`），修复后脚本准确输出 `Windows toast blocked: DisabledForApplication` 并退出码 `2`；② 使用临时注册 AUMID `DontForget.ToastVerify20261121`（测后在 `finally` 中删除）实证真实 WinRT `ToastText02`（含 `dontforget://` 协议唤醒及「完成／15分钟后」双中文动作按钮）成功投递至 Windows 11 通知中心（`History.Count=1`）并经 `History.Remove` 干净清除（`Count=0`）。
  - **隔离 QA 窗口与非活动桌面边界实证**：基于 `b3d016b` 临时隔离 worktree 编译启动 QA 二进制（未触碰用户桌面的 `PID 28900` 或 `HKCU` 协议），验证单主库锁（`SHGetKnownFolderPath`）可靠阻止并发打开实机数据库、二次启动单实例互斥正常退出；同时实证确认在当前代理非活动桌面 `WinSta0\exebox` 下，Windows DWM 不合成 Flutter ANGLE/DirectComposition 客户区帧（`PrintWindow` 可见标题栏与品牌图标，客户区未合成、`UIA_Nodes=2`），因此交互式桌面 GUI／桌面中文输入法／托盘菜单保持诚实标注待在活动桌面 `WinSta0\Default` 实测（测后已彻底清理临时 worktree）。

### 11月21日 v1.8.19／build90 Windows 官方 CI 退出后覆盖安装与同桌面运行中升级续验通过（＋主线托盘优雅退出隔离内核实证）

- **源码**　Windows `v1.8.19` 续验全程使用已发布的公开 GitHub Release 官方 CI 安装包（来源 `6eedd2a`，无产品源码变更）；隔离托盘优雅退出内核实证使用 `main` 提交 `5735db5` 的本地编译产物（未改 `v1.8.19` 标签或公开附件）。
- **自动化**　主线 `5735db5` [CI 44882579998](https://github.com/yarnway/dontforget/actions/runs/44882579998) 中 Linux `Analyze and test` 已通过，`Windows analyze and test` 与五平台构建进行中；`v1.8.19` 发行源码仍归属已 7/7 通过的 [CI 44863670223](https://github.com/yarnway/dontforget/actions/runs/44863670223)。
- **安装包**　使用已独立读回并校验 SHA‑256 的公开 Release 附件 `DontForget_Setup_v1.8.19.exe`（`395d9efe...`）与 `DontForget_Windows_Portable_v1.8.19.zip`（`3ed51804...`）。
- **本机验收（与既有跨桌面退出码 `5` 失败证据严格分列）**：
  - **续验 1（用户退出后覆盖安装，PASS）**：详见 [windows-upgrade-90-ci-post-exit-2026-11-21.json](benchmarks/windows-upgrade-90-ci-post-exit-2026-11-21.json)。确认用户已从桌面／托盘退出 `PID 19044` 后，完成最新数据与 SQLite 在线备份→静默覆盖安装（`1.8.18.89`→`1.8.19.90`，退出码 `0`）→38 个载荷与官方便携包逐字节一致、PE `1.8.19.90`、CLI `--help` 管道返回码 `0`（`DontForget CLI v1.8.19`）／`--add "   "` 返回码 `2`／`--list` 返回码 `0`（10 行输出）、SQLite schema 17 `integrity_check=ok`、`Reminders=7 / MediaRecords=0 / Settings=1` 全业务字段与 DPAPI 凭据（`1` 项）解保护摘要一致、普通重开（`PID 4412`）保持一致。
  - **续验 2（同桌面运行中覆盖升级，PASS，禁止强关）**：详见 [windows-upgrade-90-ci-running-followup-2026-11-21.json](benchmarks/windows-upgrade-90-ci-running-followup-2026-11-21.json)。在 `v1.8.19.90` 运行中（`PID 30340`）执行最新备份→官方 CI 安装器按 `/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS` 正常关闭并完成覆盖（退出码 `0`）→38 载荷一致、PE `1.8.19.90`、CLI 全项通过、业务三表（`7/0/1`）与 DPAPI 凭据（`1` 项）及普通重开（`PID 23768`）保持一致；结束确认无残留隔离进程占用实机库锁。
  - **主线托盘隐藏态优雅退出隔离内核实证（PASS）**：在独立临时 `APPDATA`/`LOCALAPPDATA` 沙箱中启动 `main` 本地编译产物（`PID 32052`），调用 `ShowWindow(SW_HIDE)` 模拟关闭到系统托盘（`window_visible_after_tray_hide=false`）后触发 `SetEvent(Local\DontForget.GracefulUpgradeExit)`，进程经 `onUpgradeExit` 在 **76 ms** 内干净退出（`exit_code=0`）并释放 `Local\DontForget.SingleInstance` 互斥锁（零强杀，未触碰用户实机目录）。

### 11月21日 主线体验与 Windows 托盘优雅升级收口（已合入 `main`，尚未发布新版本）

- **源码**　在公开 `v1.8.19+90` 之后于 `main` 完成三项来自本轮实机与本机验收反馈的定向修复（不改变 schema 17、锁文件、版本号或公开 `v1.8.19` Release 附件）：
  - **Windows 托盘隐藏态优雅升级退出通道（`windows/runner/flutter_window.h`、`windows/runner/flutter_window.cpp`、`windows_installer/installer.iss`）**：GUI 实例（`show_on_create_ == true`）在 `OnCreate` 注册同用户会话级事件 `Local\DontForget.GracefulUpgradeExit`（初始化 `ResetEvent` 防残留误触发、`RegisterWaitForSingleObject` 经 `PostMessageW` 投递 `kUpgradeExitMessage` 复用既有 `onUpgradeExit` / `DesktopUpgradeExit` 优雅收口链路，并在 `OnDestroy` 通过 `UnregisterWaitEx(..., INVALID_HANDLE_VALUE)` 干净解绑）；Inno Setup 在 `PrepareToInstall` 中遵循 `/NOCLOSEAPPLICATIONS` 约束，仅当检测到运行实例互斥锁且对方注册了优雅退出事件时发送信号并等待最多 8 秒自然释放（严禁强杀，超时仍回退标准 Restart Manager）。此修复将在后续包含该源码的新版 Windows 实装后生效，不回溯改变当前运行中的 `v1.8.18.89` 进程。
  - **浮动提示条关闭按钮读屏语义修复（`lib/ui/widgets/inline_feedback.dart`）**：移除原先导致外层容器误标为不可点击按钮 `'关闭'` 且内层 `IconButton` 标签为空的外包 `Semantics`，改用不依赖 `Overlay` 祖先的 `MergeSemantics` + `Semantics(label: closeButtonTooltip)` 与 `ValueKey('inline-feedback-close')`，确保 TalkBack／VoiceOver 精确朗读关闭按钮。
  - **TalkBack 无障碍录音浮层「取消」按钮高对比度增强（`lib/ui/widgets/voice_capture_feedback.dart`）**：将 `voice-accessible-cancel` 按钮底色由透明描边升级为不透明深色底（`Color(0xFF2B2B2B)`＋白色前景，对比度 > 14:1 WCAG AAA），解决在浅灰底弧上对比度不足的问题。
  - **全仓 `lib/ui/` 控件语义清零与永久性静态契约门禁（`ai_profiles_screen.dart`、`about_screen.dart`、`content_management_panel.dart`、`medication_plan_panel.dart`、`task_attachments_panel.dart`、`scripts/tests/test_ui_accessibility_lint.py`）**：补齐 `AIProfilesScreen` 最后一处未加标签的原始 `Switch` 语义标签、`ContentManagementPanel`/`MedicationPlanPanel` 预览图 `semanticLabel` 与 `AboutScreen`/`TaskAttachmentsPanel` 装饰／内嵌缩略图 `excludeFromSemantics`，并新增永久性 Python 静态门禁校验全仓零未加标签 `IconButton`／原始 `Switch`／`Image`。
- **自动化**　固定 Windows Flutter `3.44.9` 下 `check_flutter_version.py --strict` 通过、`flutter analyze --no-pub` 0 问题；定向运行关联 Flutter 测试（`accessibility_guidelines_test.dart`、`quiet_feedback_test.dart`、`desktop_shutdown_test.dart`、`windows_upgrade_exit_channel_test.dart`、`about_screen_test.dart`、`task_attachments_test.dart`、`content_cleanup_test.dart`）全部通过；Python 脚本测试（含新增 `test_ui_accessibility_lint.py` 及 `test_windows_runner_cli.py` 托盘优雅退出契约）**189 通过／6 跳过／0 失败**；推送触发主线四平台 CI 进行全仓回归与隔离安装器冒烟校验。
- **安装包与本地构建**　本机固定 Flutter `3.44.9` 下已通过 `scripts/package_windows.ps1 -NoPub` 完成 MSVC C++ Runner 与 Inno Setup 6.7.3 安装脚本完整编译校验，内置 CLI `--help` 管道返回码 `0`（`DontForget CLI v1.8.19`）；未创建新版本标签或新 Release，公开最新版仍为 `v1.8.19`。
- **真机／本机验收**　Windows 桌面用户进程 `PID 19044`（`v1.8.18.89`）仍处于运行态未强杀，本机 `v1.8.19+90` 退出后安装与同桌面运行中升级继续待用户退出后执行；上述三项新修复待主线 CI 通过及后续发版时并入真机回归，当前不记为已实机发布验收。

### 11月21日 v1.8.19／build90 四平台正式发布、Pixel 正式版保全升级与真实 TalkBack 实机验收（含 Windows CI 安装包运行中退出码 5 留证）

- **源码**　固定发布提交 `6eedd2a1717fb794a902fe22c2d585a1ecf0fdd7`（代码提交 `7e28ef0953b030fd482fdf3c36208b93dfb49da9`，schema 17）。
- **自动化**　主线 [CI 44863670223](https://github.com/yarnway/dontforget/actions/runs/44863670223) 七项任务全部通过（Linux `Analyze and test`、Windows `Windows analyze and test` 及 Windows／Linux／Android／macOS／iOS 五平台构建与桌面安装／启动冒烟）；本机固定 Flutter `3.44.9` 全量测试 `2,699 通过 / 20 跳过 / 0 失败`、Python 测试 `184 通过 / 6 跳过`。
- **安装包与发布**　经 [发布工作流 44869031743](https://github.com/yarnway/dontforget/actions/runs/44869031743) 发布 [v1.8.19](https://github.com/yarnway/dontforget/releases/tag/v1.8.19) 并设为 `latest`，独立读回校验全部 20 个公开附件、Android 三包固定发行证书（`3db49656...`）、iOS 未签名 IPA 与 WidgetKit 扩展及旧版 `v1.8.18`（`4855976`、20 附件）保持未改，详见 [github-release-v1.8.19-2026-11-21.json](benchmarks/github-release-v1.8.19-2026-11-21.json)。
- **真机／本机验收**：
  - **Pixel 8 Pro 正式版同签名保全升级（PASS）**：详见 [android-upgrade-90-2026-11-21.json](benchmarks/android-upgrade-90-2026-11-21.json)。升级前应用内导出最新明文 `DFBK2` 备份（schema 17、`2/0/1`、`reminders_media_sha256: b4d0a324...`）→同签名覆盖公开 ARM64 `v1.8.19 (90)`（实装 APK SHA‑256 `69f2f6e5...` 与公开附件一致，同机 QA 包未动）→冷重开（`PID 20449`）后复核导出 `2/0/1` 与逻辑摘要逐字节一致并清空临时导出记录；关于页显示 **`1.8.19 (90)`**，检查更新返回 **`已是最新发布版`**。
  - **Pixel 8 Pro 正式版真实 Android TalkBack 读屏验收（PASS）**：详见 [pixel-formal-90-talkback-2026-11-21.json](benchmarks/pixel-formal-90-talkback-2026-11-21.json)。核验「数据与安全」（加密态两处密码显隐按钮均为 `显示密码`、`108×108px = 48×48dp`，`naf_count=0`）与「设备与同步」（局域网同步 `Switch` 为 `局域网同步`、`135×108px = 60×48dp`，`naf_count=0`）；开启真实 `TalkBackService`（`accessibility_enabled=1`、`touch_exploration_enabled=1`）并临时授予录音权限，单击首页 `按住说话` 成功弹出无障碍录制浮层且三按钮 **`保存原语音`／`转文字编辑`／`取消`** 均满足 `48.0dp`（`108px @ 360dpi`），点击 `取消` 正常收口（`RecordingActivityMonitor` 无残留、0 Flutter 异常），测后完整恢复 `enabled_accessibility_services=null`、`accessibility_enabled=0`、撤销 `RECORD_AUDIO` 与 `WeType`/`font_scale=1.0` 基线。
  - **Windows CI 官方包运行中覆盖升级（FAIL，退出码 `5`，留证待续验）**：详见 [windows-upgrade-90-ci-2026-11-21.json](benchmarks/windows-upgrade-90-ci-2026-11-21.json)。CI 官方便携包 PE `1.8.19.90` 与 CLI `--help` 管道（`rc=0`、`DontForget CLI v1.8.19`）／`--add "   "`（`rc=2`）独立校验通过；使用 CI 官方 `DontForget_Setup_v1.8.19.exe`（SHA‑256 `395d9efe...`）按 `/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS` 尝试覆盖运行中的用户桌面 `PID 19044`（`v1.8.18.89`）仍因跨桌面 `RmUnknownApp` 正常关闭失败并回滚（退出码 `5`），实装版本保持 `1.8.18.89`、业务三表（`7/0/1`）与 DPAPI 凭据（`1` 项）完好，遵循 `AGENTS.md` 不强杀进程且不冒记通过，待用户退出 `PID 19044` 后分别续验退出后安装与同桌面运行中升级。

### 11月21日 v1.8.19／build90 无障碍读屏收口、Windows CLI／Runner 修复、UTF‑16 安全截断与本机运行中升级初验留证

- **源码**　固定提交 `7e28ef0953b030fd482fdf3c36208b93dfb49da9`（版本升至 `1.8.19+90`，不更改 schema 17、依赖锁文件或既有凭据存储格式）：
  - **阶段 47 无障碍读屏（TalkBack / VoiceOver）与 WCAG AA**：基于 `flutter_a11y_agent` 全量审计及 Pixel 8 Pro 正式版 XML 实查，修复移动语音按住条读屏阻塞（`MediaQuery.accessibleNavigationOf(context)` 下支持单次点击／双点激活启动录音，解除浮层 `AbsorbPointer` 并提供 >= 48dp 高对比度 `保存原语音`／`转文字编辑`／`取消` 按钮，完全保留原有按住滑动手势）；补齐加密备份／恢复全部 3 处密码显隐按钮动态三语 `tooltip`、局域网同步 `Switch` 语义标签、分享编辑器返回按钮 `tooltip` 与输入框标签、首页图片预览 48dp 关闭按钮与 `semanticLabel`、只读清单完成状态语义及附件卡片 `enabled`/`semanticLabel`；扩大任务详情清除时间按钮、情境触发 `ChoiceChip`、设置页外链 `ActionChip`、语音编辑页与提醒通知条触控热区至 >= 48dp；解除语音编辑页高字号隐藏错误提示并补齐 `liveRegion`、`Semantics(header: true)`、`CheckedPopupMenuItem`、局域网冲突弹窗 2.0x 缩放防溢出与 WCAG AA 对比度修复；新增 `test/accessibility_guidelines_test.dart`。
  - **Windows CLI／Runner 与 UTF‑16 代理对安全截断**：修复 `windows/runner/main.cpp` `ConfigureStandardStreams()` 保留重定向管道／文件流且仅在纯父控制台无重定向时调用 `FlutterDesktopResyncOutputStreams()`（解决 `0xC0000409` 崩溃与管道捕获为空），`IsCliInvocation()` 改用 `CommandLineToArgvW` 精确参数比对，`FlutterWindow` CLI 禁用启动闪窗，`lib/main.dart` CLI 版本对齐 `v1.8.19`、退出前冲刷流且 `--add` 空参返回码 `2`；抽离共享 `lib/services/text_bounds.dart`（`truncateRunes`/`truncateUtf16Safe`）消除 `LLMService`、`MultiAgentService`、`AppUpdateService`、`LanSyncService._safeFileName`、`main.dart` 与 `WindowsToast` 的 UTF‑16 代理对切分风险；补齐中／英／日三语无障碍词条、分享收件箱提示、`StorageUnavailableScreen` 三语副标题及使用／开发／打包文档；新增 `test/text_bounds_test.dart` 与 `scripts/tests/test_windows_runner_cli.py`。
- **自动化**　固定 Windows Flutter `3.44.9` 下：`python scripts/check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` 0 问题，`python scripts/report_windows_skipped_tests.py` 通过（14 项文档化 Windows 跳过），Python 脚本测试 **184 通过／6 项 POSIX 跳过**，全仓 `flutter test --no-pub --concurrency 2 --timeout 2m` **2,699 通过／20 项文档化 Windows 跳过／0 失败**。
- **安装包**　基于干净提交 `7e28ef0` 本机固定 Flutter `3.44.9` 构建 Windows x64 未签名安装包 `DontForget_Setup_v1.8.19.exe`（`15,071,091 B`，SHA‑256 `55097c2402cd4603934390e8284a3ca08e2a627a17ac13492d31dd851101e0cf`）与便携包 `DontForget_Windows_Portable_v1.8.19.zip`（`18,374,315 B`，SHA‑256 `3f05df2a8d1db2e1be0ea86e0331ce9ae416255ab9f85d3caf612e4a8a4e31a9`），通过 `scripts/verify_artifacts.py` 校验；尚未发布 `v1.8.19` GitHub Release。
- **本机／真机验收**　详见 [windows-upgrade-90-2026-11-21.json](benchmarks/windows-upgrade-90-2026-11-21.json)：
  - **Windows 运行中覆盖升级（初验正常关闭失败，保留证据）**：升级前对实机运行目录完成最新数据与 SQLite 在线备份并验证一致；实机已运行用户经 `explorer.exe`（PID `6556`）启动的 `dont_forget.exe`（PID `19044`，`v1.8.18.89`）。自当前隔离桌面（`WinSta0\exebox-...`）调用安装器 `/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS`（禁止强关），Restart Manager 命中 `DontForget` 但因跨桌面／托盘无可见主窗将其归类为 `RmUnknownApp`（`Type=0, Restartable=False`）导致无法自动关闭，安装器在 0.7s 内中止并回滚（**退出码 `5`**）。独立复核安装文件仍保持 `1.8.18.89`，业务三表（`7/0/1`）与 DPAPI 凭据（1 项）完好无损。遵循 `AGENTS.md`，未强杀用户进程，保留本次失败证据，待用户从桌面／托盘退出 `DontForget` 后继续执行退出后覆盖安装与同桌面运行中升级续验（两者分别记录，不冒记通过）。
  - **内置 Release CLI 实测**：对 `build\windows\x64\runner\Release\dont_forget.exe` 实测 `--help` 管道捕获返回码 `0` 且完整输出 `DontForget CLI v1.8.19`、`--add "   "` 返回码 `2`、在 PID `19044` 持有库锁时 `--list` 正确返回码 `75`（`Local data is in use`）。
  - **待续验**：用户退出 PID `19044` 后完成 Windows 本机 `v1.8.19+90` 覆盖安装与同桌面运行中升级、主线 CI 通过后发布四平台 `v1.8.19`、CI 官方安装包复验、Pixel 8 Pro 正式版 `com.yarnway.dontforget` 同签名升级至 `1.8.19 (90)` 及真实 Android TalkBack 实机读屏验收。

### 11月21日 正式版实机验收收口（Pixel 8 Pro 公开正式版 `com.yarnway.dontforget` `v1.8.18 (89)` 全链路＋Windows 旧库全真副本接管）

- **源码**　无产品源码变更（全程基于公开 `v1.8.18` 发布提交 `4855976`）。
- **自动化**　沿用 `v1.8.18+89` 四平台主线 [CI 44749926901](https://github.com/yarnway/dontforget/actions/runs/44749926901)（7/7 通过）与本机全量套件（2,686 通过／20 跳过／0 失败）；新增 Windows `v1.8.18+89` 实机旧库副本迁移与实机 `retainedSource` 只读验证全部通过。
- **安装包**　全程使用 Pixel 8 Pro 已实装的公开正式发布包 `com.yarnway.dontforget`（`1.8.18 (89)`，APK SHA‑256 `8dcb28de...` 与 GitHub Release 公开 ARM64 附件完全一致，发行证书 `3db49656...`）；未构建新包，未改动 `v1.8.18` 标签或 Release 附件。
- **真机／本机验收**　完整证据回执见 [pixel-formal-89-acceptance-2026-11-21.json](benchmarks/pixel-formal-89-acceptance-2026-11-21.json)：
  - **测前保全**：经正式版应用内导出测前明文 `DFBK2` 备份（`pre-formal-acc89-dontforget-2026-11-21-101638335.dfbackup`，`2/0/1`，`reminders_media_sha256: b4d0a324...`）并拉取至本机留存。
  - **阶段 47（正式版）**：① 真实 `WeType` 首页（`ce shi`→`测试 89` 单次保存）、分享草稿编辑页（`wen dang` 组合态禁存→`文档` 启用保存）与语音核对编辑页（`yu yin` 组合态禁用「发送」→`语音` 启用单次保存）全三入口实机通过；② 真实麦克风按住左滑取消、录中按 `Home` 键中断（`RecordingActivityMonitor` 无残留录音会话）；③ 系统大字号 `font_scale=1.3`（全部列表＋四象限分类页，0 溢出，随后恢复 `1.0`）；④ 任务编辑器设事项时间 `10:38` ＋「提前 10 分钟」→`10:28:01` 后台首投→展开通知点击 **`15分钟后`**（`10:28:07`）→`10:43` 后台准时二次送达→点击通知正文直达 `事项详情`（`测试 89`）。
  - **阶段 48（正式版＋Windows）**：① 正式版内容管理扫描 `8.29 KiB`（`0 B` 可清理），确认活跃附件 `df_f89_doc.pdf`、`df_f89_img.png` 与同步而来的 `win_formal89.txt` 均标示「仍被引用，保留」；② 正式版经 `导入并预检备份`→`结构检查通过`→`核对恢复内容`→勾选确认框后启用`替换并恢复`完成真实 `DFBK2` 恢复，冷重开（PID `11578`）后复核导出快照 `2/0/1` 且 `reminders_media_sha256` 与测前基线 `b4d0a324...` 逐字节一致，随后清空临时导出记录；③ Windows 本机只读核验 `DatabaseLocationMigrator.retainedSource` 解析命中 `LocalAppData\DontForget\databases`（实机旧库 SHA‑256 `56fdfedc...` 全程未改动），并基于真实 schema 16 旧库全真副本完成 `resolveAndMigrate`→schema 16→17 升级→`StorageBootstrap`→`RetainedMediaReferences.read` 全链路通过。
  - **阶段 49（正式版）**：① 通过 **Android 原生系统分享面板（`分享`→点选 `别忘了`→`仅此一次`）**成功投递 `df_f89_doc.pdf`（`329 B`）至正式版 `MainActivity` 并保存，同时验收 `image/png`（`69 B`）分享保存与原生 `documentsui` 选取 `df_f89_note.txt`（`131 B`）附加及应用内 UTF‑8 预览（顶部 `131 B` 体积徽标＋中文正文＋复制／保存副本）；② 确认零 USB 转发后，正式版（`192.168.50.158`）与 Windows `v1.8.18+89` 隔离对端（`192.168.50.4:14697`）完成 4 次真实 Wi‑Fi 直连双向同步：Windows 实收正式版 PDF／PNG 原件 SHA‑256 逐字节一致，正式版实收 Windows 事项与附件 `win_formal89.txt`，并实机验收跨设备回收站移入采用、恢复采用与第 4 次同步 0 差异收敛。
  - **测后不变式与环境边界**：全程 0 Flutter 异常；已撤销正式版临时授予的 `POST_NOTIFICATIONS` 与 `RECORD_AUDIO`（均恢复 `granted=false`），清理手机测试文件，确认 `WeType` 与 `font_scale=1.0` 不变并返回桌面。当前仍受环境／硬件条件限制未执行的项明确留存：Windows 交互式桌面 GUI／托盘／Toast／桌面中文输入法（`UIA_CHILDREN=0`）、iPhone `v1.8.18 (89)` 真机（无 iPhone USB 且无 macOS／Xcode）、正式版云端 ASR 真实声学播音转写（正式版未配置 ASR 密钥）、TalkBack／VoiceOver 读屏、以及实机 `LocalAppData\DontForget` 原地清理（含签名证书与凭据引用）。

### 11月20日 阶段 47／48／49 续验（Pixel 8 Pro `v1.8.18+89` 正式包零污染验证＋语音编辑／中断＋系统文件选择器与 PDF 分享）

- **源码**　无新增产品源码改动（基于公开 `v1.8.18` 发布提交 `4855976`）；完成语音识别管道（`LivePcmRecording`、`TencentRealtimeRecognizer`、`LiveVoiceTextDialog`、`HomeController`）全链路代码审计，确认 PCM 偏移顺序读取、按分片索引覆写与全量文本替换逻辑不存在重复追加路径。
- **自动化**　沿用 `v1.8.18+89` 已通过的主线四平台 [CI 44749926901](https://github.com/yarnway/dontforget/actions/runs/44749926901) 与本机全量套件（2,686 通过／20 跳过／0 失败），无新增产品代码变更。
- **安装包**　沿用已实装的公开正式版 `com.yarnway.dontforget`（`v1.8.18 (89)`，证书 `3db49656...`）与同源隔离 QA 包 `com.yarnway.dontforget.acceptance.sync20261118`（`v1.8.18 (89)`），未构建新安装包，未改动 `v1.8.18` 标签或 Release 附件。
- **真机验收**　详见 [pixel-89-followup-2026-11-20.json](benchmarks/pixel-89-followup-2026-11-20.json)：
  - **正式版 `com.yarnway.dontforget` 零污染验收**：① 阶段 47：首页真实 `WeType` 中文拼音输入（`ce shi`→`测试`）往返设置页草稿完整保留并清空（0 数据库写入）；② 阶段 48：数据与安全页 `导出记录 (2)` 清除流程实机验收「取消保留→再次打开确认清除→显示已清除反馈→最近导出卡片消失→冷重开后导出历史为空」，0 Flutter 异常；③ 阶段 49：开启局域网同步服务实网广播 `192.168.50.158:42888`，Windows（`192.168.50.4`）直连 Wi‑Fi 发送错误配对码被正式版正确返回 HTTP `401` 拒绝（随后关闭服务，0 数据写入）。
  - **隔离 QA 包 `sync20261118` 补齐项**：① 阶段 47 语音三态与中文组合：临时仅对 QA 授予麦克风权限（测后已撤销 `granted=false`），实机验证按住左滑取消（0 新增记录、无残留临时音频）、录中按 Home 键中断（0 新增记录、`RecordingActivityMonitor` 无残留录音会话）、上滑右转进入语音核对编辑页（`LiveVoiceTextDialog`）在 `WeType` 拼音组合态 `ce shi` 时精确禁用「发送」按钮（`enabled=false, clickable=false`）、候选确认 `测试` 后立即启用、点击「发送」仅落库单条中文文本事项 `测试`（`0` 新增音频记录）；② 阶段 49 系统文档选择器与 PDF 分享：任务编辑器调用 Android 原生 `documentsui` 选中 `df_qa_preview_89.txt`（`115 B`）附加并校验落盘 SHA‑256 一致、附件卡片展示文件名与体积且点击打开 UTF‑8 中文预览正常；另通过 `ACTION_SEND`（`application/pdf`，`content://media/external/file/862`，`329 B`）导入 `df_qa_share_89.pdf` 至分享草稿并保存为备忘，导入原件 SHA‑256 逐字节一致。测后已完整恢复 QA 安装前 `3/0/1` 数据基线、撤销录音权限、清理测试下载文件，确认默认输入法与字号 `1.0` 未变。
  - **仍留存未完成／受限项**：Windows 原生 GUI／托盘／Toast／桌面中文输入法（当前非交互桌面会话 UIA 根节点为空）、iPhone `v1.8.18 (89)` 真机升级与功能（无 iPhone USB 与 macOS／Xcode）、Windows 历史 `LocalAppData\DontForget` 目录人工接管（需用户明确授权变更旧目录）、真实声学播音转写与 TalkBack／VoiceOver 读屏、Android 系统分享面板人工点选（同机多包同名）及正式版需写入业务数据的通知／语音／双向同步全流程。

### 11月20日 v1.8.18／build89 四平台正式发布、CI 安装包运行中升级与 Pixel 正式版保全升级

- **源码**　固定发布提交 `4855976b7b13edb26f279ba0c163f1a9095944ad` 推送至 `origin/main`（包含 `v1.8.15`–`v1.8.18` 四轮代码与 `docs/Release_Notes_v1.8.18.md`）。
- **自动化**　主线 [CI 44749926901](https://github.com/yarnway/dontforget/actions/runs/44749926901) 七项任务全部通过（Ubuntu Linux `Analyze and test`、Windows 2022 `Windows analyze and test` 及五平台候选构建与安装／启动冒烟）。
- **安装包与发布**　通过 [发布工作流 44754960147](https://github.com/yarnway/dontforget/actions/runs/44754960147) 发布 [v1.8.18](https://github.com/yarnway/dontforget/releases/tag/v1.8.18) 并设为 `latest`，独立读回校验全部 20 个附件、Android 三包固定发行证书（`3db49656...`）、iOS 未签名 IPA 主包与 WidgetKit 扩展及旧版 `v1.8.14` 保持未改，见 [github-release-v1.8.18-2026-11-20.json](benchmarks/github-release-v1.8.18-2026-11-20.json)。
- **真机／本机升级**　① Windows 本机下载并校验 CI 官方安装包（SHA‑256 `0cc56abf...`）后在运行中执行最新备份→静默正常覆盖升级→38 载荷与 CI 便携包逐字节一致、PE `1.8.18.89`、DB `7/0/1` 与 DPAPI 凭据及普通重开保持，见 [windows-upgrade-89-ci-2026-11-20.json](benchmarks/windows-upgrade-89-ci-2026-11-20.json)；② Pixel 8 Pro 正式版 `com.yarnway.dontforget` 先经应用内导出最新备份，再同签名覆盖公开 ARM64 `v1.8.18 (89)`（SHA‑256 `8dcb28de...` 与公开附件一致），冷重开核对 2／0／1 记录摘要一致、品牌图标更新、关于页显示 `1.8.18 (89)`、更新检查返回「已是最新发布版」，见 [android-upgrade-89-2026-11-20.json](benchmarks/android-upgrade-89-2026-11-20.json)。未验范围（Windows GUI／托盘／Toast、iPhone 89 真机、build84 语音重复与读屏、旧 LocalAppData 人工接管、系统分享面板手选文档）保持如实留存。

### 11月20日 阶段 47／48／49 实机推进（v1.8.18／build89 全量测试＋Pixel 8 Pro＋真实 Wi‑Fi 直连）

- **源码**　无新增产品源码改动，全部验证基于干净提交 `600f517`（`v1.8.18+89`）。
- **自动化**　固定 Windows Flutter 3.44.9 下补齐修复后全仓 `flutter test --no-pub --concurrency 2 --timeout 2m` 完整回归：**2,686 项通过、20 项文档化 Windows 跳过、0 失败**。
- **安装包**　在独立 git worktree 基于 `600f517` 构建隔离 Android ARM64 调试 QA 包（`com.yarnway.dontforget.acceptance.sync20261118`，版本 `1.8.18 (89)`，APK SHA‑256 `751b3fa7fe0749a6248b7d7afb6c5875489178351075ab7df74507bc19cae0f4`，同调试签名证书 `4f851835...`）。未构建正式四平台发行包，未推送远端或发布 GitHub Release。
- **真机／本机验收**　详见 [pixel-89-acceptance-2026-11-20.json](benchmarks/pixel-89-acceptance-2026-11-20.json)：
  - **QA 包保全升级**：Pixel 8 Pro 升级前完整 `run-as` 备份（`101.6 MB` tar）→同签名覆盖 `1.8.14+85`→`1.8.18+89`→读回已装 APK 摘要一致→冷重开后 3/0/1 全字段逻辑摘要一致，关于页确认显示 `1.8.18 (89)`，正式版 `com.yarnway.dontforget` 及其他 QA 身份均未触碰。
  - **阶段 47**：① 真实默认中文输入法（微信输入法 `WeType`）首页拼音组合态（`ce shi` / 候选栏 `1 测试`）、候选确认、往返设置页草稿保留及回车单次保存（`测试内网`，仅新增 1 条），以及分享草稿编辑页组合态下「保存为备忘」禁用→候选确认后立即启用→单次保存无提醒备忘（`SHARE_IME_测试`）；② 多事项、长标题及系统大字号（`font_scale=1.3`，随后恢复 `1.0`）在全部列表与四象限分类页 0 `RenderFlex` 溢出、0 异常；③ 通过真实任务编辑器设为提前 10 分钟提醒（事项 `21:44`／提醒 `21:34`）→后台准时送达（`21:34:00`）→展开系统通知栏点击 **`15分钟后`**（DB 写入 `snoozed_at=21:34:08`、`trigger_time=21:49:08`、`notice_revision=2`）→15 分钟后后台准时二次送达（`21:49:08`）。
  - **阶段 48**：系统 `content://` 图片分享保存（`df_qa_img_89.png`，`70 B`，SHA‑256 一致且 `shared_handoff` 清空）＋置入 48 小时过期孤立原件（`4.11 KiB`）→内容管理点击「重新检查引用」显示扫描共 `4.28 KiB`、活跃图片标记「仍被引用，保留」、孤立原件可清理→经二次确认弹窗清理后孤立目录删除、扫描降至 `175 B`（`0 B` 可清理）、活跃图片磁盘 SHA‑256 保持一致。Windows 旧 LocalAppData 目录保持只读未改动。
  - **阶段 49**：移除全部 `adb reverse/forward`（零 USB 转发），在真实 Wi‑Fi 子网（`192.168.50.0/24`）下验证 Pixel 同步服务端优先展示物理 Wi‑Fi 地址 `192.168.50.158:42888`，并与 Windows 隔离 SQLite 对端（物理网卡优选 `192.168.50.4:13395`）完成双向直连同步（双方各自收到对方任务与附件且落盘 SHA‑256 一致）→Windows 对端移入回收站→Pixel 同步后在双色差异卡片中确认「移入本机回收站」（DB `deleted_at` 置位）→Windows 对端恢复→Pixel 同步后确认「在本机恢复事项」（DB `deleted_at` 清空）→第四次同步 0 差异收敛。
  - **基线恢复与边界**：验收结束后恢复 Pixel QA 包安装前 `3/0/1` 数据基线并冷重开核对摘要一致，确认输入法／字号／其他应用未受影响并返回桌面。本轮未完成项明确留存：Windows GUI／托盘／Toast（当前非交互会话 UIA 根节点为空）、iPhone 真机（无 USB 设备且无 macOS／Xcode）、build84 语音重复归因与读屏、系统分享面板手选文件、Windows 历史目录人工接管及四平台正式包发布验收。

### 11月20日 迭代 4（v1.8.18／build89，全局架构与一致性收敛）

- **源码**　清理未引用死代码 `lib/ui/widgets/ai_background_effect.dart`（758 行）；抽取共享文件体积格式化工具 `lib/ui/formatters/byte_size.dart` 替代内容管理与便携备份面板中的重复 `_size` 实现，并为 `TaskAttachmentPreview` 补齐异步文件体积展示（`attachment-preview-size`）；收口 `TaskAttachmentFiles._discard` 复用 `LocalMediaStore.discardImport`。全面加固多语言一致性：`AppLocalizations.get` 缺失键时统一回退至英文主表及合并子表（`taskAttachmentStrings`、`taskConsistencyStrings`、`notificationDiagnosticsStrings`），新增 18 组中／英／日对称词条并替换设置页、首页、详情页与 `HomeController` 中残余硬编码文案；`StorageUnavailableScreen` 升级为三语（中／英／日）并接入 `AppTheme` 明暗双主题；`main.dart` CLI 版本对齐至 `v1.8.18`、`--list` 仅输出工作区有效事项、`--add` 改为按 runes 安全截断 30 字符。修复 `TaskBoard` 与 `TaskWorkspaceOverview` 定时刷新／前后台恢复时的投影缓存失效（`_refreshRevision`）及历史滞后测试预期 `test/recording_reminders_phase1_test.dart`。同步将 `docs/Architecture_Design.md` 更新至 `v1.8.18` 架构现状并在 `docs/Changelog.md` 补录 `v1.8.15`–`v1.8.18` 变更记录。
- **自动化**　固定 Windows Flutter 3.44.9 下 `python scripts/check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` 0 问题；执行全仓 `flutter test --no-pub --concurrency 2 --timeout 2m`（2684 通过／20 项文档化 Windows 跳过／2 项失败：`task_board_performance_test.dart` 与 `recording_reminders_phase1_test.dart`）；修复上述 2 项后定向复跑 6 个测试文件（`task_board_performance_test.dart`、`recording_reminders_phase1_test.dart`、新增 `test/l10n_integrity_test.dart` 及 `v1_8_15`/`v1_8_16`/`v1_8_17` 专项回归）共 53 项全部通过（修复后未再次重跑整仓全量套件）；`python scripts/report_windows_skipped_tests.py` 通过（14 项文档化 Windows 跳过声明），Python 脚本测试 180 项通过（6 项 POSIX 跳过）。
- **安装包**　基于干净提交 `600f517` 在本机固定 Flutter 3.44.9 构建 Windows x64 未签名安装包 `DontForget_Setup_v1.8.18.exe`（SHA‑256 `267c3149f71b03aea3a93af92e9f20e9e23b699f56cc4684c6af1f89803c19ef`）与便携包 `DontForget_Windows_Portable_v1.8.18.zip`（SHA‑256 `9113b5b06bfbafa2967d73888d5776a702f268c4ca5f8c338153218136c98716`），通过 `scripts/verify_artifacts.py` 校验。未构建 Linux／Android／iOS 正式包，未推送远端或发布 GitHub Release。
- **真机／本机升级**　Windows 本机在 `1.8.17+88` 运行中执行最新数据备份→正常静默覆盖升级（`/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS`，禁止强关）→安装后 39 个载荷文件与便携包逐字节一致、PE 版本 `1.8.18.89`、CLI `--list` 正常退出、SQLite schema 17 `integrity_check=ok`、全业务字段（Reminders 7 / MediaRecords 0 / Settings 1）及 DPAPI 凭据（1 项）解保护摘要一致、普通重开后字段与凭据保持，详见 [windows-upgrade-89-2026-11-20.json](benchmarks/windows-upgrade-89-2026-11-20.json)。Windows GUI／托盘／Toast 与 Android／iOS 真机未在本轮实测。

### 11月20日 迭代 3（v1.8.17／build88，稳定性与性能优化）

- **源码**　修复三项高危稳定性缺陷：① `RetainedMediaReferences.read` 改为扫描真实受控数据库目录（`database.acquireOwnership()`）而非应用支持目录，确保生产环境清理可靠识别 `ha_snapshot.json`、`dont_forget_v3.mirror.db`、`recovery-*`、`schema-upgrade-*` 与迁移回执中的原件引用；② `DatabaseMaintenanceLease._checkIntegrity` 历史版本集合动态覆盖 `7..schemaVersion`，修复 v15／v16 中断恢复校验失败；③ `HomeController._stopCapture` 在 `try/catch/finally` 中始终重置 `_nativeRecording` 并在录音停止异常时释放未完成 PCM 句柄（消除 Windows 文件锁泄漏与录制死锁），显式取消实时转写（`SpeechRecognitionException('cancelled')`）不再误存音频备忘。另增强 `HomeScreen._acknowledgeAllMissed` 异常捕获、`WindowsToast.script` 先按字符码点（runes）截断再执行 PowerShell 转义（防止截断转义符或 Emoji 代理对）、桌面 `error_log.txt` 1 MiB 轮转。性能优化：新增 `O(1)` 索引提供器 `remindersByIdProvider` 与 `mediaRecordByIdProvider`（消除 `TaskCard`、`TaskAttachmentsPanel`、`TaskReaderScreen` 线性扫描）；为 `TaskBoard` 与 `TaskWorkspaceOverview` 增加按数据身份与分钟桶缓存的投影记忆化；首页 10 秒心跳按需门控 Wi‑Fi SSID 探测（无 Wi‑Fi 触发器时不拉起 `netsh`）与动态跃迁扫描；`LanSyncService._merge` 将逐行 `SELECT` 优化为单次预加载索引并限制并发入站请求上限（8 路，超限立即返回 503）。
- **自动化**　固定 Windows Flutter 3.44.9 下 `flutter analyze --no-pub` 0 问题；11 个稳定性／性能回归测试文件共 150 项通过（含新增 `test/v1_8_17_stability_performance_test.dart` 6 项及 `content_cleanup_test.dart`、`lan_sync_maintenance_test.dart`、`home_live_recording_test.dart`、`recording_compatibility_test.dart`、`windows_toast_test.dart`、`task_board_theme_test.dart`、`task_card_theme_test.dart`、`task_attachments_test.dart`、`task_reader_screen_test.dart`、`home_notice_persistence_test.dart`）。
- **安装包**　基于干净提交 `d5d3ddb` 在本机固定 Flutter 3.44.9 构建 Windows x64 未签名安装包 `DontForget_Setup_v1.8.17.exe`（SHA‑256 `f17b60cd4e2c183dd423c7689c6a3ff1de264407499ab3c96f36be4afcd3c3e7`）与便携包 `DontForget_Windows_Portable_v1.8.17.zip`（SHA‑256 `f13a70e33c4e8d2fca72b7989e8af5db8f83ab60f1cd152ca0f8c18d53275a5b`），通过 `scripts/verify_artifacts.py` 校验。未构建 Linux／Android／iOS 正式包，未发布 GitHub Release。
- **真机／本机升级**　Windows 本机在 `1.8.16+87` 运行中执行最新数据备份→正常静默覆盖升级（禁止强关）→安装后 39 个载荷文件逐字节一致、PE 版本 `1.8.17.88`、CLI `--list` 正常、SQLite schema 17 `integrity_check=ok`、全业务字段（7/0/1）及 DPAPI 凭据（1 项）一致、普通重开后字段与凭据保持，详见 [windows-upgrade-88-2026-11-20.json](benchmarks/windows-upgrade-88-2026-11-20.json)。Windows GUI／托盘／Toast 与 Android／iOS 真机未在本轮实测。

### 11月20日 迭代 2（v1.8.16／build87，易用性与美观性优化）

- **源码**　完善 `AppTheme` 统一 Material 3 设计令牌（`dialogTheme`、`popupMenuTheme`、`chipTheme`、`snackBarTheme`），消除首页清空完成确认弹窗、任务编辑弹窗、设置页探测与局域网卡片、详情页链接／媒体区块及首页情境切换图标中的硬编码色值（`#1E1E1E`、`Colors.tealAccent`、`Colors.grey.shade400/600/700` 等），全面对齐明暗双主题 WCAG AA 对比度；优化 `TaskCard` 视觉层级（竖条优先级色带、桌面悬停边框反馈、逾期／置顶边框强调、带细描边的语义标签胶囊，并严格保持主题同步底色契约）；优化 `QuadrantView` 计数胶囊与柔和空态图标容器；优化 `TaskWorkspaceOverview` 今日分组图标＋计数徽标及空态引导；升级 `LanSyncConflictsDialog` 为本机／对端双色对比卡片与折叠差异字段摘要；升级 `DashboardScreen` 统计卡片图标底托及四象限语义配色进度条；为 `SharedTextInboxScreen` 增加安全校验后的有界图片缩略图（`cacheWidth: 128`）与统一空态视觉。
- **自动化**　固定 Windows Flutter 3.44.9 下 `flutter analyze --no-pub` 0 问题；9 个相关 UX／主题／布局测试文件共 70 项通过（含新增 `test/v1_8_16_ux_theme_test.dart` 5 项及 `task_card_theme_test.dart`、`task_board_theme_test.dart`、`settings_card_paint_test.dart`、`dashboard_screen_test.dart`、`home_notice_persistence_test.dart`、`task_reader_screen_test.dart`、`shared_text_editor_test.dart`、`settings_reliability_test.dart`）。
- **安装包**　基于干净提交 `978d44f` 在本机固定 Flutter 3.44.9 构建 Windows x64 未签名安装包 `DontForget_Setup_v1.8.16.exe`（SHA‑256 `a3b588008778d4fb9e77ce11f172848a5cb6af40bd5038d79405dfcab5194fcd`）与便携包 `DontForget_Windows_Portable_v1.8.16.zip`（SHA‑256 `ea97ed007084b4aeef4cf7bc1fed0b1a39eaf9a8fa1ed2f10badf15ed5ea1991`），通过 `scripts/verify_artifacts.py` 校验。未构建 Linux／Android／iOS 正式包，未发布 GitHub Release。
- **真机／本机升级**　Windows 本机在 `1.8.15+86` 运行中执行最新数据备份→正常静默覆盖升级（禁止强关）→安装后 39 个载荷文件逐字节一致、PE 版本 `1.8.16.87`、CLI `--list` 正常、SQLite schema 17 `integrity_check=ok`、全业务字段（7/0/1）及 DPAPI 凭据（1 项）一致、普通重开后字段与凭据保持，详见 [windows-upgrade-87-2026-11-20.json](benchmarks/windows-upgrade-87-2026-11-20.json)。Windows GUI 视觉／托盘／Toast 与 Android／iOS 真机未在本轮实测。

### 11月20日 迭代 1（v1.8.15／build86，功能可用性推进）

- **源码**　收紧分享附件私有路径边界（`SharedText.parse` / `saveSharedAttachmentMemo` / 预览页统一校验 `shared_handoff/<id>/`）；局域网同步增强：物理网卡 IP 优先级排序（避开 WSL/Hyper-V/Docker/VPN 虚拟网卡）、客户端细分失败码与本地化提示（PIN 错误/锁定/超限/超时/不可达）、大包未读拒收直接 `detachSocket` 发送 413 并断开连接防止客户端挂死、本机地址与配对码一键复制、PIN 回车直连；设置页修复 `SettingsArea.sync` 边缘模型探测「应用到配置」后保存按钮可见性及移动端 `ConsoleUrlLauncher` 外部打开回退；事项卡片新增「调整分类（Q1–Q4）」与「延后提醒（+15m/+1h/今晚/明早，兼容未来与到期事项并避开计划例程限制）」；只读事项详情新增一键复制正文与清单（严格保持只读契约）；文件附件与首页文件预览升级为异步 128 KiB 有界 UTF-8 预览（含 NUL 字节检测、CJK 截断安全与复制文本）；加密备份/恢复补齐密码显隐切换；首页补齐「移动通勤」情境切换、`U`/`,` 快捷键、`PopScope` 优先关闭搜索、`url_launcher` 跨平台打开视频、音频停止播放/再点停止、待处理分享草稿提示条与命令面板入口，内容管理增加待处理分享草稿计数徽标并修正详情弹窗关闭按钮文案。
- **自动化**　固定 Windows Flutter 3.44.9 下 `python scripts/check_flutter_version.py --strict` 通过，`flutter analyze --no-pub` 0 问题；14 个相关 Flutter 测试文件共 200 项通过（含新增 `test/v1_8_15_availability_test.dart` 10 项及 `lan_sync_maintenance_test.dart` 19 项、`home_*` / `shared_text_*` / `settings_*` / `task_*` / `content_cleanup_test.dart` / `portable_backup_test.dart`），Python 脚本测试 180 项通过（6 项 POSIX 跳过）。
- **安装包**　基于干净提交 `84b90f4` 在本机固定 Flutter 3.44.9 构建 Windows x64 未签名安装包 `DontForget_Setup_v1.8.15.exe`（SHA‑256 `29fad5ae6185d030a73a53d5ecc4c228782c9f4a72576c3f8f08c4c1d502ab92`）与便携包 `DontForget_Windows_Portable_v1.8.15.zip`（SHA‑256 `bcf7420c1c3df2481712d7d688a0135431ea7360f740c176761bfb160744696f`），通过 `scripts/verify_artifacts.py` 校验。未构建 Linux／Android／iOS 正式包，未发布 GitHub Release。
- **真机／本机升级**　Windows 本机在 `1.8.14+85` 运行中执行最新数据备份→正常静默覆盖升级（`/CLOSEAPPLICATIONS /NOFORCECLOSEAPPLICATIONS`，禁止强关）→安装后 39 个载荷文件与便携包逐字节一致、PE 版本 `1.8.15.86`、CLI `--list` 正常退出、SQLite schema 17 `integrity_check=ok`、全业务字段（Reminders 7 / MediaRecords 0 / Settings 1）及 DPAPI 凭据（1 项）解保护摘要一致、普通重开后字段与凭据保持，详见 [windows-upgrade-86-2026-11-20.json](benchmarks/windows-upgrade-86-2026-11-20.json)。Windows GUI 交互／托盘／Toast 与 Android／iOS 真机未在本轮实测。

### 11月20日源码审查修复、图片／附件分享与局域网附件传输

- **源码**　审查修复三处缺陷：局域网同步完成后等待事项刷新再展示冲突列表；事项编辑在旧提前偏好已失效时手动改时间同步清理残留 `reminder_lead_minutes`；实时语音发送前等待底层录音停止完成再释放录制状态以防首页提交被拦截。扩展阶段49分享采集：Android 系统分享支持接收 `image/*` 与 `application/*`（`EXTRA_STREAM` 安全暂存至应用私有 `shared_handoff/<id>/`，限制 32 MiB 与 16 条队列上限），`SharedTextInbox` 持久化附件路径与文件名并在移除时清理暂存目录，分享确认页展示附件／图片预览卡片并支持无配文或带配文经同一 SQLite 事务导入 `LocalMediaStore` 及保存备忘，全程保留首页原输入草稿。扩展阶段49局域网同步附件传输：`LanSyncService` 双向同步事项引用的 `MediaRecords` 与原件字节（含 32 MiB 上限、安全单段文件名与 SHA‑256 摘要校验），在 SQLite 事务外通过 `LocalMediaStore.importBytes` 暂存落盘并在事务提交／回滚时经 `discardImport` 清理未采用或回滚的暂存副本；对新事项与已有事项自动关联首次接收的对端附件，同时不重新绑定本机已解绑的既有媒体记录。
- **自动化**　固定 Windows Flutter 3.44.9 下全项目静态分析 `flutter analyze --no-pub` 无问题；19 个相关测试文件共 316 项通过、2 项跳过（覆盖分享收件箱、分享编辑器图片附件确认保存与草稿保留、局域网双向附件传输与事务回滚清理、事项详情提前提醒清理、通知路由、附件与内容清理）。
- **安装包**　已基于当前 `main` 源码（`dc0f1a2`）构建隔离 Android ARM64 QA 包（`com.yarnway.dontforget.acceptance.sync20261118`，版本 `1.8.14+85`，APK SHA‑256 `e9a4aa32f2bbbf50bc22679086d18e32266c94f2102223fc6ae25f0135b2aa44`），核对 `aapt` 包名版本、ARM64 ABI 与同签名证书摘要一致。未构建新正式四平台发行包，未执行 Windows 新版覆盖安装。
- **真机**　Pixel 8 Pro 安装前完整备份并同签名覆盖安装上述 QA 包，读回手机已装 APK 摘要一致，普通重开后原有 3 条事项与设置保持。实机验收：① 先在首页输入框录入草稿 `20261120`，再通过 `ACTION_SEND`（`image/png`，`content://media/external/images/media/852`）分享 68 字节 PNG 图片与配文 `DF_SHARED_IMG_20261120`，核对 `files/shared_handoff/<id>/df_share_qa_20261120.png` 暂存 SHA‑256（`431ced69...`），在分享确认页点击「保存为备忘」后核对 `MediaRecords` 与 `LocalMediaStore` 导入原件 SHA‑256 一致、仅备忘 `Reminders` 关联该附件 ID、`shared_handoff` 暂存目录已清空，返回首页后输入草稿 `20261120` 完整保留；② 启动本机 Windows 隔离 SQLite 与 `LocalMediaStore` 对端（预置关联到既有事项 `DFLAN_WINDOWS_ONLY` 的附件 `win_note_20261120.txt`），经临时 USB 转发在 Pixel「设备与同步」页录入地址与配对码并执行双向同步，核对 Windows 对端成功接收并落盘 Pixel 的图片分享备忘及 PNG 原件（SHA‑256 一致），同时 Pixel 成功接收并落盘 Windows 对端的新增文件附件 `win_note_20261120.txt`（字节完全一致）并关联至本机 `DFLAN_WINDOWS_ONLY`。验收完成后已撤销端口转发、清理测试媒体、将隔离 QA 库恢复至安装前基线并普通重开核对一致，设备返回桌面。

### 11月18日局域网同步的回收站差异处理

- **源码**　回收站差异可在确认后应用到本机独立普通事项。移入和恢复复用事项生命周期事务，写入时核对确认前快照。计划关联、重复规则和归档事项继续沿用各自入口。
- **自动化**　固定 Windows Flutter 下27个测试文件共386项通过、2项跳过，全项目静态分析通过。覆盖取消、并发改期保护、附件记录及原件字节保持、移入撤销通知、恢复安排仍在未来的提醒。
- **安装包**　Android ARM64 1.8.14（85）独立 QA 包已构建并核对签名、摘要和 Dart 源码快照。未构建新正式包。
- **真机**　Pixel 已覆盖安装该独立 QA 包。安装前备份，安装后核对已装 APK 和普通重开，业务表及受保护文件保持。与 Windows 隔离库经 USB 转发同步后，取消操作保留所有事项，后续复验留存断线证据。Pixel 本机回环随后分别确认移入和恢复，两次同步均在确认前保留本机状态。两次提交后核对回收站字段、历史、通知修订号及无关记录，最终事项已恢复、差异入口消失，设备回到桌面。

### 11月18日 Pixel 提前10／15分钟与改期实机

- 源码：沿用已通过 Windows 回归的提前提醒及局域网端口修复，未改提醒调度。
- 自动化：读取 Pixel 隔离应用固定包名的 Android 通知投递日志，两次送达窗口各一条，改期前旧时点开始的30秒窗口为零。取改期前后业务快照核对事项时间、提醒时间、修订号及无关业务字段。
- 安装包：提前提醒真机沿用已实装的1.8.14（85）隔离 QA 包；含局域网完整地址输入的 ARM64 QA 包已构建，核对安装身份、签名、摘要和 Dart 快照。无新正式包。
- 真机：用真实事项编辑器保存提前10分钟提醒，Pixel 后台按时收到并点开正确详情。随后将下一次提醒改期并设为提前15分钟，旧提醒时点经过30秒未出现通知，新时点只投递一次，正文打开正确详情。无关事项、设置、媒体保持，设备返回桌面。

### 11月18日 Windows 与 Pixel 双库同步

- 源码：使用现有局域网同步服务和差异界面，产品源码无新增改动。
- 自动化：本机 Windows 原生测试进程使用产品服务及独立 SQLite 库，读回 Pixel 发来的事项并保留 Windows 原冲突事项。两端取业务快照核对同步、取消和采用文字结果。
- 安装包：含完整地址输入的 Android ARM64 测试包按同签名隔离身份覆盖。安装前备份，独立读回已装 APK 摘要，普通重开后业务表和受保护文件保持。Windows 验收使用隔离测试进程，未安装新版本。
- 真机：Pixel 输入完整地址和配对码，经临时 USB 转发与 Windows 双向交换记录。在手机上对照标题、备注和回收站状态，取消后记录保持，确认后仅采用对方文字并写入编辑历史，回收站差异仍显示。两端各自的合成记录留存，转发已撤销，Pixel 回到桌面。同一 Wi‑Fi 子网直连预检未收到响应，实际 Wi‑Fi 仍待验。

### 11月18日 Windows 局域网端口冲突与 Pixel 提醒验收

- 源码：Windows 截图中的 10048 对应默认 TCP 端口42888已被占用。同步服务在默认端口绑定失败后改由系统分配可用端口，界面显示实际地址与端口；对端输入支持完整地址，单独输入 IP 仍使用默认端口。失败时显示本地化提示。
- 自动化：27个测试文件共384项通过、2项跳过，全项目静态分析通过。另在本机对42888复现 WinError 10048，验证产品监听路径自动选用其他端口；用独立监听进程复现10048，通过替代端口同步真实 SQLite 测试库中的一条事项，并确认原监听仍响应。
- 安装包：已构建 Windows x64 本地候选，核对版本1.8.14+85、应用代码、运行库、摘要及编译快照。未生成新版正式安装器，未执行 Windows 覆盖安装。
- 真机：Pixel 上将前一轮的提前提醒候选包覆盖到同签名独立 QA 身份。安装前备份并核对来源，安装后文件摘要、普通重开后的业务表和受保护文件均核对一致。通知权限仅通过 ADB 为该 QA 身份启用。通过真实事项编辑器设定合成事项时间，后台在保存的提前5分钟时点观察到一个活动通知，点击系统通知正文打开正确的只读详情并返回桌面。自动优先级仅调整了合成事项的两个字段，原有事项、设置和媒体保持。该 APK 构建于端口修复之前，Pixel 上的局域网配置尝试受到输入法转换影响，差异及采用流程未复验。

### 11月18日事项改期与提前提醒

- 源码：将提前分钟数随事项保存，普通事项改期时按该偏好重算提醒。已手动选择的固定提醒时间保留。历史记录没有提前偏好时，保留现有提醒时间。
- 自动化：Windows Flutter 3.44.9 的27个测试文件共381项通过、2项跳过，全项目静态分析通过。改期与固定时间两条专项均通过。编辑器重开后可读回提前偏好，改期向通知服务发起旧请求撤销和单次重排；固定时间无额外调度。
- 安装包：Android ARM64 隔离 QA 包已构建，核对1.8.14（85）、QA 身份、签名、摘要与源码快照。正式版本仍为已发布的 build85。
- 真机：Pixel 可连接且前台为其他应用，本轮仅完成只读预检。新 QA 包的覆盖安装、后台送达、改期和延后仍待实机。Windows 历史目录仅核对文件元数据，没有打开或迁移原库。

### 11月18日事项提前提醒与局域网文字处理

- 源码：普通事项录入到明确的计划时间时，默认在事项时间前10分钟安排一条提醒。10分钟的时间点已过时尝试提前5分钟，5分钟的时间点也已过时保留到点提醒。事项编辑支持5／10／15分钟，可继续手动设置提醒时间；日历时间和提醒时间独立保存。原有已保存提醒未作批量迁移。
- 源码：局域网差异页支持明确确认后在本机采用对方的标题和备注。复用事项编辑事务与通知更新，在事务内检查本机标题、备注和回收站状态，避免覆盖确认期间的新编辑。回收站差异保留在比较结果中。
- 自动化：Windows Flutter 3.44.9 的27个测试文件共380项通过、2项跳过，全项目静态分析通过。新增录入单次提交、固定时间覆盖、时限回退、事项编辑保存、局域网取消和并发保护回归。
- 安装包：Android ARM64 独立 QA 包已构建，核对1.8.14（85）、QA 安装身份、调试签名、APK 摘要及 Dart 源码快照。正式四平台包待构建。
- 真机：原 QA 包本机回环复验遇到 ADB 断线、临时监听残留和旧表单输入，已停止本轮残留监听并保留失败记录。最终设备预检通过连接，前台为非验收界面，未覆盖安装新 QA 包。5／10／15分钟后台送达、局域网差异及采用仍待实机复验。

### 11月18日局域网差异明细

- 源码：发起端保留本次同步的差异列表，只展示有变化的字段。展开后可对照两端的标题、备注和回收站状态，并打开仍可用的本机事项只读页。同步继续保留两端各自的编辑；现有完成状态合并继续生效。
- 自动化：Windows Flutter 3.44.9 的16个测试文件共217项通过、2项跳过，隔离源码的全项目静态分析无问题。双库回环覆盖冲突、完成状态合并与失败响应；窄屏组件测试覆盖差异展开、打开只读事项和重试清空。扩展回归覆盖分享草稿、旧库迁移、附件留存与备份恢复。原 Pixel 合成响应由本机 Dart 复现格式校验失败；用产品编码器补上回收站详情的格式版本后，通过解码与语义核对。
- 安装包：Android ARM64 独立 QA 包已构建，版本为1.8.14（85），调试签名和设备读回摘要均已核对。本批工作暂无新版正式四平台包。
- 真机：Pixel 独立 QA 包实装并通过系统分享保存合成备忘。Windows 测试对端绑定端口返回 `WinError 10013`。Pixel 本机回环收到 HTTP 200 后拒绝了缺少格式版本的合成数据；覆盖诊断包前后均已保全，恢复原 QA 包并普通重开后，业务字段和受保护文件保持。修正数据前设备已断开，差异界面实机和双实体联调仍待验。

### 11月18日续行

- 源码：首页显示产品图标，紧凑分类移除重复栏头，既有平台图标资源同步更新。内容管理增加扫描容量，旧开发目录改走安全迁移流程，导出历史保留未来格式和新导出记录。主动局域网同步显示有差异的事项数。
- 自动化：Windows Flutter 3.44.9 定向147项通过，全项目静态分析无问题。核对16个 iOS 图标尺寸与无透明通道、5种 Android 图标密度及10种 Windows ICO 尺寸。
- 安装包：构建并核对 Android ARM64 独立 QA 包，源码快照在桌面旧目录迁移改动之前。iPhone 单独基于公开85源码 `116d7f203987cdab9e0ded5c48883cbade451043` 构建，同一个 iPhone 既有验收身份的主包和 Live Activity 扩展均为 1.8.14（85），已读回归档及 IPA 摘要。 [iPhone 构建与附件](https://github.com/yarnway/dontforget/actions/runs/44222688321)
- 真机：Pixel 独立 QA 包首次验证导出清除时，短提示未被系统界面树捕获。结果改为页面持续显示后，保全并覆盖独立 QA 包，核对重开字段。复验通过系统文件选择器导出、取消清除、确认清除、显示结果、文件摘要保持、冷启动历史为空及无附件时扫描显示 0 B。合成验收应用和测试导出文件保留，设备回到原桌面。Windows 新版覆盖和 iPhone 安装均待验。

### 此前记录

- 11月18日源码：导出记录支持从单条或多条记录进入清除确认，确认期间新增的导出记录受到并发保护。语音产品源码保留现有按分片索引组装规则。
- 11月18日自动化：Windows Flutter 3.44.9 的导出记录、数据保护面板、实时识别和首页录音共70项通过，变更文件静态分析通过。
- 11月18日安装包：85 QA分片诊断 APK 基于发行运行时，仅在隔离 QA 身份中加记录索引、分片时间、字节数及文字长度的诊断。无新版正式包，导出记录清除尚未实装验收。
- 11月18日真机：Pixel 单次播放旧测试样本并用真实麦克风录制，单个腾讯实时会话上传350720字节，与本地 PCM 相同长度。两个稳态分片分别为索引0（1.520至3.660秒，7个字符）和索引1（3.660至5.680秒，9个字符）；最终编辑器16个字符，各样本关键词出现一次。此轮未复现重复，84历史重复仍待归因。两次同签名 QA 覆盖前均保全数据，已恢复原85 QA APK并普通重开。提醒58条、媒体10条、设置1条和27个受保护文件保持，唯一业务快照差异为验收操作保留的合成转写草稿。正式及用户语音应用沿用各自原安装身份，设备已回到原桌面。
- 已完成：精简当前台账；阶段46移除，深度故障／硬件穷举与非核心功能／分发扩展退出主线；历史证据完整归档，基本数据与升级门禁保留。
- 已完成：build85分享草稿组合态与仅备忘命令边界修复、最终回归和四平台包核对、Windows两轮运行中保全覆盖、双Android84→85保全、最终包签名与签名块外完整字节一致核对、独立分享真机保存与发行。
- 已补验：Pixel重新连接后，最新保护备份→实际覆盖最终发行ARM64→普通重开，全字段及安全项保持，手机APK摘要与公开包一致；原QA最新58／10／1字段及27个媒体／加密偏好文件保持，用户语音84身份和记录保留。关于页显示85，首次网络错误保留，一次只读重试返回current。见[接回补验](benchmarks/android-final-apk-85-reconnect-2026-11-17.json)。
- 分层状态：1.8.14+85已发布；相关151项／0跳过，最终Linux2647通过／2跳过、Windows2632／20跳过；四平台包通过，Android最终ARM64实装及关于／更新已补验。iPhone85、Windows GUI、真实中文组合输入及完整语音／读屏仍未验，旧版本原生结果保留归属。
- 下一顺序：47日常录入／语音问题与可用设备验收→48备份记录清理和旧目录管理→49图片附件分享与局域网冲突。本版阶段50已完成，后续版本沿用必要保全交付门禁；不恢复已退出主线的专项。
