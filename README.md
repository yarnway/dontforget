<div align="center">

# 别忘了 · DontForget

本地优先的备忘与任务应用。随时记下想法、待办和关键细节，需要跟进的事设个提醒。

[![最新版本](https://img.shields.io/badge/release-v1.8.31-007F83)](https://github.com/yarnway/dontforget/releases/latest)
[![Build](https://github.com/yarnway/dontforget/actions/workflows/build_and_release.yml/badge.svg?branch=main)](https://github.com/yarnway/dontforget/actions/workflows/build_and_release.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.44.9-02569B?logo=flutter&logoColor=white)](https://flutter.dev)

[为什么做这个应用](#为什么做这个应用) · [下载](#下载) · [功能](#功能) · [快速开始](#快速开始) · [开发](#开发)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme-workspace-dark-112.png">
  <img src="docs/images/readme-workspace-light-112.png" alt="别忘了桌面工作区，展示事项分类、提醒时间、清单进度和底部录入栏" width="1440">
</picture>

<p align="center"><sub>v1.8.26 桌面工作区 · 示例数据</sub></p>

## 为什么做这个应用

有一段时间，我睡得少，也睡不好，感觉原本很强的记忆力明显下降。有时一个关键词都到了嘴边，却怎么也想不起来。临时想到的事、约好的时间，忙起来也容易漏掉。

我做了「别忘了」，把这些容易忘的事先记下来。一个关键词可以存成备忘，一件要做的事可以设个提醒，复杂一点的事就拆成几步。输入不方便时，我可以先录一段语音，之后再整理。这样，我能先处理眼前的事，把稍后要跟进的留给提醒。

## 下载

当前稳定版为 **v1.8.31（build 124）**。[发行说明与校验文件](https://github.com/yarnway/dontforget/releases/tag/v1.8.31)

| 平台 | 下载 | 运行基线 |
| :--- | :--- | :--- |
| Windows x64 | [安装版 EXE](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_Setup_v1.8.31.exe) · [便携版 ZIP](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_Windows_Portable_v1.8.31.zip) | Windows 10 / 11 |
| Android | [ARM64 APK（推荐）](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_Android_arm64_v1.8.31.apk) · [通用 APK](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_Android_v1.8.31.apk) | Android 7.0 / API 24 起 |
| Linux x64 | [TAR.GZ](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_Linux_x64_v1.8.31.tar.gz) | Ubuntu 24.04 基线 |
| iOS | [未签名 IPA](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_iOS_unsigned_v1.8.31.ipa) · [个人重签安装说明](docs/iOS_Sideload_Windows.md) | iOS 15+，需 AltStore 个人重签 |

大多数 64 位 Android 手机可选 ARM64 APK。其他架构可选通用 APK。Android [AAB](https://github.com/yarnway/dontforget/releases/download/v1.8.31/DontForget_Android_v1.8.31.aab) 用于应用分发。Windows 安装器未做 Authenticode 签名；便携版默认将数据保存在系统应用目录，也可在程序同级创建 `portable_data` 文件夹切换为便携独立存储。更换设备时可使用应用内备份迁移。[打包与安装说明](docs/Packaging_and_Deployment.md)

## 功能

- **随手记录**：保存文字、原声录音、图片和文件。Android 和 iOS 可接收系统分享，先保存为草稿，再查看网页或预览附件。
- **提醒与跟进**：在录入时添加提醒或用自然语言输入时间。通过分类、搜索和状态筛选找回事项，按需延后、完成、撤销或归档。复杂事项可添加清单和关联事项。
- **语音转文字**：在 Android 和 iOS 按住录音、上滑右转即可开始转写。松手后可编辑文字，并选择「发送原语音」或「发送」。清空文字后编辑框自动收起。
- **学习与复盘**：按计划分批学习词汇，查看未来七天的复习安排，按需批量改期、暂停或继续。
- **跨设备与备份**：用地址和临时配对码在局域网双向同步事项与附件，可单独处理两端差异。备份支持附件、恢复预检和可选加密。
- **可选 AI 整理**：DeepSeek 和 Gemini 预设会自动填写服务地址和模型名，填入自己的 API Key 后即可使用，也可配置 Ollama、LM Studio 等本地模型。文字、提醒和原声录音可独立使用。
- **桌面快捷操作**：Windows 支持从托盘、全局快捷键和 CLI 快速记录。通知正文可打开对应事项。应用支持中、英、日三种界面语言，手机端录音控件支持读屏。

<p align="center">
  <img src="docs/images/readme-task-mobile-112.png" alt="移动端事项详情，展示周末徒步清单和修改入口" width="240">
  <img src="docs/images/readme-study-mobile-112.png" alt="移动端学习计划，展示词汇计划及未来七天安排" width="240">
</p>
<p align="center"><sub>v1.8.26 移动布局 · 事项清单和学习计划 · 示例数据</sub></p>

<details>
<summary>查看语音转写编辑框</summary>

<p align="center"><img src="docs/images/readme-voice-mobile-112.png" alt="移动端语音转写编辑框，提供发送原语音和发送两个按钮" width="360"></p>

</details>

## 快速开始

1. **记下来**。在首页底部输入文字。可以直接保存为备忘，也可以先选提醒时间。
2. **补充细节**。用附件按钮选文件，或按住录音。打开事项详情后，点「修改」可以补充清单或调整提醒。
3. **找回并处理**。用首页筛选或关键词搜索找到事项，处理后勾选完成。误操作时可以在提示收起前撤销。
4. **带到另一台设备**。在「设置 → 设备与同步」进行局域网配对，或在「数据与安全」导出备份。

桌面端可用 <kbd>N</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> 聚焦录入，<kbd>Ctrl</kbd>/<kbd>Cmd</kbd>+<kbd>F</kbd> 搜索，<kbd>Ctrl</kbd>/<kbd>Cmd</kbd>+<kbd>K</kbd> 打开常用入口。[完整使用指南](docs/User_Guide.md)

## 数据与隐私

事项和配置使用本地 SQLite，附件保存在本机。启用云端 AI 或云端转写后，相关文字或音频会发送给所选服务。API Key 保存在系统安全存储中，导出的备份排除密钥。

备份可选择 AES-256-GCM 加密，支持单附件最多 512 MiB、总附件 2 GiB。加密设置适用于导出的备份文件。系统提醒依赖相应的通知权限。[数据保护说明](docs/P1_Data_Protection_2026-10-28.md)

## 开发

CI 使用 **Flutter 3.44.9 / Dart 3.12.2**，依赖以 `pubspec.lock` 为准。

```bash
python scripts/check_flutter_version.py --strict
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
python -m unittest discover -s scripts/tests -v
```

## 文档

| 使用 | 开发 | 版本与进度 |
| :--- | :--- | :--- |
| [用户指南](docs/User_Guide.md) | [开发指南](docs/Developer_Guide.md) | [变更日志](docs/Changelog.md) |
| [功能实现索引](docs/Planning_Implementation.md) | [架构设计](docs/Architecture_Design.md) | [v1.8.31 更新说明](docs/Release_Notes_v1.8.31.md) |
| [记录与提醒设计](docs/Recording_Reminders_Phases.md) | [打包与部署](docs/Packaging_and_Deployment.md) | [阶段台账](docs/Next_Steps_2026-11-02.md) · [发布策略](docs/Release_Policy.md) |
