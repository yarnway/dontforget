# DontForget v1.8.28 · Android / Windows / Linux / iOS

## 本版更新

- 搜索支持 `#标签` 前缀直搜，匹配到标签时卡片提示精确归入标签字段；单独输入 `#` 仍按字面量搜索。
- 搜索与筛选菜单新增「优先级优先」排序（未完成优先 → 象限 1–4 → 提醒时间 → 原始顺序），中、英、日文界面同步更新。
- 合并重叠及相邻的搜索关键词高亮区间，避免重叠词被拆分成多段高亮。
- 修复小屏横向筛选栏在后台计数刷新时将滚动位置拉回选中项的问题，并补齐渲染与滚动维度安全保护。
- 抽离已完成事项多选与批量操作公共逻辑，统一工作区与搜索页的批量选择、重开、删除及忙态保护行为。
- 桌面端长期运行时按 15 分钟窗口裁剪已提示提醒键集合，避免内存持续累积；事项详情复制正文新增包含微习惯步骤；清理情境引擎日志中的残留 Emoji。

## 下载与安装

- Windows x64 提供安装器和便携 ZIP。安装器未做 Authenticode 签名。
- Android 提供 ARM64 APK、通用 APK 和 AAB，沿用原发行证书。大多数新手机可选 ARM64 APK。
- Linux x64 提供 TAR.GZ，构建基线为 Ubuntu 24.04。
- iOS 提供未签名 IPA，需用 AltStore 个人重签。免费账户通常每 7天 需续期一次。参见 [Windows 上的 iOS 安装说明](https://github.com/yarnway/dontforget/blob/main/docs/iOS_Sideload_Windows.md)。

## 验证范围

数据库结构保持 schema 17 与回滚日志模式 `[1, 1]` 不变，依赖锁文件与凭据存储格式不变。

Build 121 已完成固定 Flutter 3.44.9 静态分析、Python 门禁与 Windows 全量 Flutter 回归，并通过 [Windows 本地运行中覆盖与重开](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/windows-upgrade-121-local-2026-12-20.json)。按本轮范围，实机验收仅覆盖 Windows 与 Android（Pixel 8 Pro）；iPhone 与 macOS 不做实机测试，其制品仅作 CI 构建核验。
