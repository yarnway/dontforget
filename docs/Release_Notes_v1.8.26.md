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

- Build 112 的静态分析、模型字段校验及全量回归通过。Windows 本地候选从 build 111 运行中覆盖并普通重开，核对安装文件、事项、录音、设置和 DPAPI 凭据。实测空密钥草稿仅在密钥行标红。[Windows build 112 回执](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/windows-upgrade-112-local-2026-12-01.json)
- Pixel 8 Pro 本地候选从 build 111 同签名覆盖至 build 112，冷重开后核对事项、附件和已有云服务配置。实测保存启用的空密钥草稿会定位到密钥行，并只在该行显示错误。[Pixel build 112 回执](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/pixel-upgrade-112-local-2026-12-01.json)
- Build 111 候选分支通过 Windows 和 Linux 质量检查及五平台构建。Android 两份 APK 和 AAB 的发行签名验证通过，iOS 未签名 IPA 的主应用和两个扩展已核对。[Build 111 候选构建](https://github.com/yarnway/dontforget/actions/runs/46453084638)
- Build 111 缩放折叠与复位、模型预设及覆盖数据保全记录见实机回执。[Windows](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/windows-upgrade-111-ci-2026-12-01.json) · [Pixel](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/pixel-upgrade-111-ci-2026-12-01.json) · [iPhone](https://github.com/yarnway/dontforget/blob/main/docs/benchmarks/iphone-upgrade-111-2026-12-01.json)
