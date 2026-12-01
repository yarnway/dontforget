# DontForget v1.8.26 · Android / Windows / Linux / iOS

## 本版更新

- 在「设置 → AI 服务 → 多个模型与优先级」增加 DeepSeek 和 Gemini 预设。选择预设会填写服务地址和模型名，用户可为两个模型分别填写、更换 API Key。密钥保存在系统安全存储中。
- 保存模型配置时，缺项或无效地址会在对应输入框下方标红。页面定位到从上到下第一处需修改的输入框，补齐一项后对应提示即消失。
- 「界面缩放」移到偏好页底部并默认折叠。展开可调节比例或恢复 100%，桌面端可继续使用缩放快捷键。

## 下载与安装

- Windows x64 提供安装器和便携 ZIP。安装器未做 Authenticode 签名。
- Linux x64 提供 TAR.GZ，构建基线为 Ubuntu 24.04。
- Android 提供 ARM64 APK、通用 APK 和 AAB，沿用固定发行证书。
- iOS 提供未签名 IPA，需使用 AltStore 个人重签。免费账户通常每 7天 续期。[Windows 上的 iOS 安装说明](https://github.com/yarnway/dontforget/blob/main/docs/iOS_Sideload_Windows.md)

## 验证记录

- 候选分支通过 Windows 和 Linux 质量检查及五平台构建。Android 两份 APK 和 AAB 的发行签名验证通过，iOS 未签名 IPA 的主应用和两个扩展已核对。[候选构建](https://github.com/yarnway/dontforget/actions/runs/46453084638)
- Windows 使用候选包完成可见运行态覆盖并普通重开，安装文件、事项、录音、设置和 DPAPI 凭据保持一致。[Windows 回执](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/windows-upgrade-111-ci-2026-12-01.json)
- Pixel 8 Pro 完成同签名覆盖和冷重开，核对了业务记录、附件和已有云服务配置。实测缩放默认折叠、调节、恢复 100%，以及两个模型预设和 Gemini 编辑草稿。[Pixel 回执](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/pixel-upgrade-111-ci-2026-12-01.json)
