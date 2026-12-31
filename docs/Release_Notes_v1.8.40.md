# DontForget v1.8.40 · Android / Windows / Linux / iOS

本版本围绕多科目周期学习计划与高频重复日程的日常浏览、筛选与批量微调体验进行深度打磨，并持续推进大型界面与多语模块的架构解耦，进一步提升应用易用性与代码可维护性。

## 主要改进

- **重复日程一键精简折叠与 `@项目` 快速筛选（`TaskWorkspaceProjection`、`WorkspaceSeriesFilterBar`）**
  - **精简重复日程**：在「未来」与「全部」视图中，当存在由独立周期计划（如学习备考计划、周期训练）生成的多个后续场次时，顶部自动提供一键「精简重复日程／展开全部」切换（状态自动记忆）。开启精简后每组重复系列仅展示最近一次场次，并在卡片徽章直观标注 `+N 场后续`，既让远期考试里程碑与单次安排一目了然，又保留底部完整的 60 天精确提醒调度。
  - **快速 `@项目` 筛选条**：当视图内存在带 `@项目` 标记的活跃事项时，在「未来／全部」顶部提供紧凑单行横向筛选胶囊（`全部项目` 及各 `@项目 · 数量`），一键聚焦特定备考／工作项目；无重复系列与项目时自动隐藏，保持空白与轻量工作区零视觉干扰。

- **AI 多事项预检弹窗批量提前提醒快捷档位（`CapturePreviewDialog`）**
  - 多事项拆解方案（含事项开始时间）新增「批量提前提醒」快捷胶囊（**准点 / 提前 5 分 / 提前 15 分 / 提前 30 分**），一键同步校准所有已选未来事项的提醒提前量与关联元数据，无需逐卡手动修改时间选择器。

- **架构模块化拆分与多语表解耦**
  - 将 1,665 行的 [task_detail_screen.dart](../lib/ui/screens/task_detail_screen.dart) 拆离出纯界面表单区块模块 [task_detail_sections.dart](../lib/ui/screens/task_detail_sections.dart)（主文件缩减 ~980 行），清晰分离状态／持久化与界面区块渲染；
  - 从 [task_workspace_overview.dart](../lib/ui/widgets/task_workspace_overview.dart) 抽离分组栏头与系列筛选栏至 [task_workspace_sections.dart](../lib/ui/widgets/task_workspace_sections.dart)（主文件缩减 ~215 行）；
  - 新增独立三语词典 [workspace_plan_strings.dart](../lib/l10n/workspace_plan_strings.dart)（中／英／日对齐），避免主本地化文件继续膨胀。全程保持 SQLite `schema 17`、`DELETE` 回滚日志、`pubspec.lock` 及 DPAPI／Keystore／`DFBK2` 凭据与备份格式不变。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级，并持续剥离非移动端冗余资产。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
