# DontForget v1.8.41 · Android / Windows / Linux / iOS

本版本将重复日程的 `+N 场后续` 徽章升级为可交互的周期计划排期概览弹窗，实现一键查阅后续场次、直达单场编辑或跳转批量管理周期计划；同时持续推进大型核心模块的架构拆分，进一步提升代码可维护性与稳定性。

## 主要改进

- **交互式 `+N 场后续` 周期计划排期概览与管理直达（`RecurringSeriesGlanceSheet`、`TaskCard`）**
  - **一键速览后续场次**：在「未来／全部」视图开启重复日程精简折叠后，点击卡片上的 `+N 场后续` 徽章即可弹出「周期计划排期概览」弹窗，直观查看该系列的循环规则、所属 `@项目`、剩余待完成总场次与最近 8 场日期／提醒时间／清单进度。
  - **直达单场编辑与批量周期管理**：弹窗内点击任意场次可直接进入该场事项详情进行查看或单独微调；点击底部「管理周期计划」按钮可一步直达 `PlanningPanel` 批量修改星期规则、起止时间、暂停或恢复整组周期计划。完整适配桌面宽屏与 `375×667 @ 2.0x` 大字号无障碍界面，中／英／日三语对齐。

- **架构层大型服务与设置界面模块化拆分**
  - 将 1,173 行的 [backup_inspector.dart](../lib/services/recovery/backup_inspector.dart) 拆离出独立隔离区校验模块 [backup_inspector_validator.dart](../lib/services/recovery/backup_inspector_validator.dart)（主文件缩减 ~478 行至 695 行），保持严格只读备份预检与取消即终止语义不变；
  - 将 1,289 行的 [settings_screen.dart](../lib/ui/screens/settings_screen.dart) 拆离出纯界面分区模块 [settings_screen_sections.dart](../lib/ui/screens/settings_screen_sections.dart)（主文件缩减 ~626 行至 663 行），清晰解耦凭据／备份保存生命周期与界面表单渲染。全程保持 SQLite `schema 17`、`DELETE` 回滚日志、`pubspec.lock` 及 DPAPI／Keystore／`DFBK2` 格式不变。

## 平台与签名说明

- **Android**：`arm64-v8a` 与通用 APK／AAB 沿用固定发行证书签名，支持同签名直接覆盖升级，并持续剥离非移动端冗余资产。
- **Windows**：提供 Inno Setup 安装包与免安装便携压缩包（原生支持 Windows 10 / 11 x64；如需便携独立数据目录，可在程序同级创建 `portable_data` 文件夹）；安装器未做商业代码签名，覆盖安装前请先确认已备份本地数据。
- **Linux**：提供 `x64` 构建包。
- **iOS**：IPA 为未签名包，需通过 AltStore 或自签工具侧载安装；个人免费 Apple ID 签名有效期为 7天，到期后需重新续签。
