# DontForget v1.8.27 · Android / Windows / Linux / iOS

## 本版更新

- 搜索结果会标出标题和摘要中的关键词。匹配到清单、标签或原始记录时，卡片会提示匹配位置，原始记录正文仍留在详情中。
- 首页和搜索页采用一致的状态筛选与计数。切换状态后没有结果时，点「查看全部」即可恢复匹配项，保留关键词和排序。小屏键盘弹出时，筛选栏可横向滑动。
- 修复中文输入法结束组词后偶尔漏搜、鼠标筛选后 Esc 无法退出搜索的问题。桌面卡片的快捷操作不再遮挡长标题，上传素材和命令面板的说明也更清晰。
- 改进通知权限引导和 Windows 通知状态提示，修复 Android 发行包缺少提醒图标的问题。
- 修复跨夏令时日期的提醒时间偏移。遇到格式错误的时间，应用会保留原文，避免按部分内容误设提醒。

## 下载与安装

- Windows x64 提供安装器和便携 ZIP。安装器未做 Authenticode 签名。
- Android 提供 ARM64 APK、通用 APK 和 AAB，沿用原发行证书。大多数新手机可选 ARM64 APK。
- Linux x64 提供 TAR.GZ，构建基线为 Ubuntu 24.04。
- iOS 提供未签名 IPA，需用 AltStore 个人重签。免费账户通常每 7天 需续期一次。参见 [Windows 上的 iOS 安装说明](https://github.com/yarnway/dontforget/blob/main/docs/iOS_Sideload_Windows.md)。

## 验证范围

Build 120 本地候选已完成 [Windows 运行中覆盖与重开](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/windows-upgrade-120-local-2026-12-14.json) 和 [Pixel 8 Pro 同签名升级及中文搜索](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/pixel-upgrade-120-local-2026-12-14.json)。数据库结构保持不变。

Windows 自动化输入 Ctrl+F 时曾进入专注模式，实体键盘仍待复验。也可按 `/` 或点击搜索图标打开搜索。本轮尚未完成 iPhone 真机升级及各平台通知、跨设备工作流的全部实测。
