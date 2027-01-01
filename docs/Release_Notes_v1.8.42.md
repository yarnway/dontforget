# DontForget v1.8.42 · Android / Windows / Linux / iOS

本版本在录入栏新增「AI 智能计划拆解」实时识别反馈、为周循环周期计划编辑器补齐「周一至五／周六日／每天」一键星期组合与筛选框一键清空体验，同时继续推进大型界面模块的架构拆分，进一步降低核心文件复杂度并提升长期可维护性。

## 主要改进

- **录入栏「AI 智能计划拆解」实时识别反馈（`InputBottomBar`、`input_bottom_bar_sections.dart`）**
  - 在已配置 AI 服务的模式下，当录入栏检测到多科目学习计划、备考排期或周期规划类提示（复用 `LlmTaskParser.isPlanningPrompt` 且按文本／分钟级缓存，无额外重绘开销）时，桌面端工具栏实时展示「AI 智能计划拆解」轻提示胶囊，移动端同步在预览提示条清晰呈现，不再误显示「不设提醒时间」；离线纯本地模式与仅备忘模式下自动隐藏，避免误导。

- **周期计划编辑器一键星期预设与筛选框快捷清空（`TaskManagementEditor`、`TaskManagementPanel`）**
  - 在「按周循环」规则下新增「周一至五」「周六日」「每天」三枚一键快捷星期预设胶囊，点击即刻同步下方七天星期勾选项并保持有序，大幅简化学习计划与习惯周期调整；
  - 计划管理搜索框新增「清空筛选」快捷按钮；全部新增文案完整支持中／英／日三语并适配 `375×667 @ 2.0x` 大字号无障碍排版。

- **架构层大型界面模块拆分**
  - 从 1,375 行的 [planning_panel.dart](../lib/ui/widgets/planning_panel.dart) 拆离独立的周期计划编辑器 [task_management_editor.dart](../lib/ui/widgets/task_management_editor.dart)（主文件缩减 544 行至 831 行）；
  - 从 1,363 行的 [input_bottom_bar.dart](../lib/ui/widgets/input_bottom_bar.dart) 拆离录入表面、工具栏、预览条、发送／语音按钮与桌面转写预览区块 [input_bottom_bar_sections.dart](../lib/ui/widgets/input_bottom_bar_sections.dart)（主文件缩减 641 行至 722 行）。全程保持 SQLite `schema 17`、`DELETE` 回滚日志、`pubspec.lock` 及 DPAPI／Keystore／`DFBK2` 格式不变。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级，并持续剥离非移动端冗余资产。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
