# DontForget v1.8.34 · Android / Windows / Linux / iOS

本版本聚焦全平台兼容性深度加固与运行时性能优化：引入全局分钟边界对齐共享时钟消除多路冗余定时器、持久缓存工作区统计与搜索命中结果、防护国际键盘 `AltGr` 快捷键误触发、支持全角中日标点（`＃`/`＠`/全角空格）与 Windows `CRLF` 多行清单粘贴，并加固窗口最小化／异构显示器断连时的几何与布局边界安全。

## 主要改进

- **运行时与渲染性能优化**
  - **全局分钟边界对齐共享时钟（`SharedMinuteClock`）**：统一替代工作区概览、四象限看板与搜索面板中各自独立的 3 路 `Timer.periodic` 定时器；仅在存在活跃订阅且处于前台时按整分边界（`:00.050`）精准调度，既消除倒计时与逾期标签最高 59 秒的漂移，又在后台／托盘态零唤醒以降低 CPU 与电量消耗。
  - **统计与搜索命中缓存**：`taskStatisticsProvider` 升级为绑定 `workspaceRemindersProvider` 生命周期的持久缓存（避免每次打开编辑页与看板重复全表统计）；`TaskSearchPanel` 引入按 `(index, query)` 键控的受限命中缓存，滚动与悬停不再重复扫描卡片的 7 项检索字段；`TaskCard` 为摘要去重判断增加快速相等短路路径，减少冗余正则替换与字符串分配。

- **全平台输入法、键盘与窗口兼容性加固**
  - **国际键盘 `AltGr`（`Ctrl+Alt`）与跨平台快捷键兼容**：新增 `PlatformShortcuts` 工具层，在 Windows / Linux / macOS 全局快捷键与缩放热键路径中明确排除 `AltGr` 组合态，杜绝欧洲／国际键盘布局输入特殊字符时误触搜索、新建或界面缩放。
  - **Windows `CRLF` 剪贴板与中日全角标点兼容**：`QuickReminderParser.extractChecklist` 统一归一化 `\r\n` 与 `\r` 换行符，保障从 Windows 记事本／浏览器粘贴多行列表时准确生成可勾选清单；`QuickReminderParser` 与 `TaskSearchIndex` 同步支持全角空格（`\u3000`）、全角 `＃标签` 与 `＠项目`，在中文／日文全角输入法下无需切半角即可顺畅录入与检索。
  - **异构显示器断连与极值窗口尺寸保护**：`DesktopWindowService.validateAndClamp` 过滤零面积／`NaN` 显示器工作区矩形，防止 Windows / Linux 远程桌面切换或拔除副屏时的异常几何计算；`WorkspaceFrame` 对最小化／分屏动画产生的 `<= 0` 或非有限宽度做安全兜底。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
