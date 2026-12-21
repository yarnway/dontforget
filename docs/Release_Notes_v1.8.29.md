# DontForget v1.8.29 · Android / Windows / Linux / iOS

## 本版更新

- 简化「通知与提醒」页面：新增系统通知总开关（默认开启，一键开启或关闭；关闭时暂停系统通知与桌面弹窗且首页零打扰，开启时自动请求系统权限并在需要时引导前往系统设置）。
- 移除「通知与提醒」页面中的「通知自检」面板，将调度数量、系统通知计数与重新安排操作收进默认折叠的「更多状态」，减少页面干扰与冗余信息。
- 全面精简中、英、日文通知提示、授权说明与恢复指引，去掉技术性冗长文案，并优化窄屏大字号下的自适应排版与无障碍标签。
- 设置列表中的「通知与提醒」状态徽章同步区分「已开启 / 已关闭 / 未开启 / 需优化」。

## 下载与安装

- Windows x64 提供安装器和便携 ZIP。安装器未做 Authenticode 签名。
- Android 提供 ARM64 APK、通用 APK 和 AAB，沿用原发行证书。大多数新手机可选 ARM64 APK。
- Linux x64 提供 TAR.GZ，构建基线为 Ubuntu 24.04。
- iOS 提供未签名 IPA，需用 AltStore 个人重签。免费账户通常每 7天 需续期一次。参见 [Windows 上的 iOS 安装说明](https://github.com/yarnway/dontforget/blob/main/docs/iOS_Sideload_Windows.md)。

## 验证范围

数据库结构保持 schema 17 与回滚日志模式 `[1, 1]` 不变，依赖锁文件与凭据存储格式不变。通知开关状态仅保存于设备本地 `device-notification-policy.json`（兼容既有格式）。

按本轮范围，实机验收仅覆盖 Windows 与 Android（Pixel 8 Pro）；iPhone 与 macOS 不做实机测试，其制品仅作 CI 构建核验。
