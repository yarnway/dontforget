# DontForget v1.8.32 · Android / Windows / Linux / iOS

本版本聚焦商业级稳定性、数据安全性与跨平台兼容性深度加固：涵盖崩溃日志隐私脱敏与发布态界面容错边界、Windows 关机／注销优雅落盘、多显示器与任务栏工作区坐标适配、便携模式注册表隔离、AI 单模型瞬断重试与精确错误诊断，以及跨平台附件文件名与桌面快捷键焦点修复。

## 主要改进

- **桌面与系统级稳定性加固**
  - **崩溃日志隐私脱敏与发布态容错边界**：新增 `CrashLogSanitizer`，落盘 `error_log.txt` 前自动脱敏 `Bearer`/`Basic` 令牌、`sk-`/`AIza` 密钥、URL 凭据与查询参数、Windows/macOS/Linux 用户目录名，并限制堆栈行数与滑动窗口写入频率，防止渲染异常循环占满磁盘；Release 模式启用中／英／日三语 `ErrorWidget` 降级卡片，避免异常子树渲染灰块或暴露原始错误。
  - **Windows 关机／注销优雅落盘与有界退出**：原生 `WM_QUERYENDSESSION`/`WM_ENDSESSION` 在常规关机与注销场景下经 `onSessionEnd` 触发草稿、窗口边界与 SQLite 安全关闭（保留既有 Restart Manager 升级路径），`shutdownDesktopApp` 为每个退出阶段增加 4 秒超时上限，杜绝退出挂死。
  - **Windows 多显示器／任务栏工作区精确恢复**：新增原生 `EnumDisplayMonitors` + `GetMonitorInfoW` 工作区查询，支持负坐标副屏、异构分辨率（如 4K 主屏 + 1080p 副屏）按所在屏幕裁剪窗口尺寸，并避免标题栏被顶部任务栏遮挡；初始建窗亦按目标显示器工作区夹紧以兼容小屏高 DPI 笔记本。
  - **Windows 单实例唤起与便携模式隔离**：二次启动唤起已有实例时调用 `AllowSetForegroundWindow` 并以 3 秒 `SendMessageTimeoutW` 替代阻塞式 `SendMessageW`；便携运行（`portable_data` 或 `DONTFORGET_PORTABLE=1`）不再覆盖已安装版本的 `dontforget://` 协议注册；同时延续 12 月 24 日存储安全修复（绝不隐式创建 `portable_data`、不可列出的既有数据库目录失败关闭、Windows 无可写目录直入存储保护页）。
  - **Windows 通知容错**：过滤 XML 1.0 非法控制字符避免 WinRT 通知解析静默失败，优先通过 `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe` 绝对路径调用以兼容精简 `PATH` 环境。
  - **Windows 快捷键焦点自动恢复**：窗口切回前台或点击顶栏空白区域时自动恢复工作区快捷键作用域（`Ctrl+F`、`Ctrl+K`、`1`～`4`、`N`），不打断输入框与模态对话框焦点。

- **AI 服务稳定性、解析精度与跨平台兼容**
  - **本地模型并发探测**：Ollama / vLLM / llama.cpp 探测由串行改为并发执行，显著缩短检测等待，并仅展示服务实际返回的已加载模型（不再臆造默认模型 ID）。
  - **OpenAI 协议兼容与容错重试**：支持标准 OpenAI 结构化分段响应（`message.content` 数组）；单模型遇到 `429`/`502`/`503`/`504` 或瞬时断连时执行有界重试（遵循 `Retry-After` 上限并支持取消）；区分 `402` 余额不足错误码，并在 `AiRouteFailure` 单一明确根因时向用户呈现精准的中／英／日诊断提示。
  - **搜索与时间解析精度**：`@项目` 搜索改为检查全部出现位置（避免邮箱域名遮蔽后续独立 `@项目`）；拦截中文／日文口语化模糊时刻（如「明天09点30分钟后开会」「明日09時30分後会議」）误触发提醒。
  - **跨平台附件与存储卫生**：`LocalMediaStore` 与局域网同步统一净化 Windows 非法文件名字符（`<>:"|?*`）、尾随空格／句点及保留设备名（`CON`/`NUL`/`COM1` 等），保障 Android/macOS/Linux 附件跨端导入与同步到 Windows 不报错；`StorageHygieneService` 安全回收过期写入探针与偏好临时文件。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
