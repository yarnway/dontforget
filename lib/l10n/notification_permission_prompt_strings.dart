import 'package:flutter/material.dart';

import '../services/windows_toast.dart';
import 'app_localizations.dart';

String notificationPromptText(BuildContext context, String key) {
  final language = AppLocalizations.of(context).locale.languageCode;
  return notificationPromptTextForLocale(language, key);
}

String notificationPromptTextForLocale(String languageCode, String key) {
  final values = _strings[key];
  if (values == null) return key;
  final index = languageCode == 'zh'
      ? 0
      : languageCode == 'ja'
      ? 2
      : 1;
  return values[index];
}

String notificationPlatformGuideKey(
  TargetPlatform? platform, {
  WindowsToastSetting windowsSetting = WindowsToastSetting.unknown,
}) {
  if (platform == TargetPlatform.windows) {
    return switch (windowsSetting) {
      WindowsToastSetting.disabledForUser => 'guideWindowsUser',
      WindowsToastSetting.disabledForApplication => 'guideWindowsApp',
      WindowsToastSetting.disabledByGroupPolicy => 'guideWindowsPolicy',
      WindowsToastSetting.disabledByManifest => 'guideWindowsManifest',
      WindowsToastSetting.enabled ||
      WindowsToastSetting.unknown => 'guideWindows',
    };
  }
  return switch (platform) {
    TargetPlatform.android => 'guideAndroid',
    TargetPlatform.iOS => 'guideIOS',
    TargetPlatform.macOS => 'guideMacOS',
    _ => 'guideGeneric',
  };
}

const _strings = <String, List<String>>{
  'titleNeedAllow': [
    '开启系统通知提醒',
    'Enable system notifications',
    'システム通知を有効にする',
  ],
  'titleDenied': [
    '系统通知权限未开启',
    'System notifications are off',
    'システム通知がオフです',
  ],
  'titleExactAlarm': [
    '建议开启精确提醒',
    'Enable exact alarms',
    '正確なアラームの許可を推奨',
  ],
  'titlePresentationDegraded': [
    '通知提醒可能被静音或隐藏',
    'Notifications may be muted or hidden',
    '通知が消音または非表示の可能性があります',
  ],
  'bodyNeedAllow': [
    '默认需要开启系统通知权限才能按时送达事项提醒，点击下方按钮一键允许。',
    'System notifications are required by default so reminders arrive on time. Allow them in one tap.',
    'リマインダーを確実に届けるため、システム通知の許可が必要です。下のボタンからワンタップで許可できます。',
  ],
  'bodyDeniedMobile': [
    '如果刚才误点了拒绝，或系统未弹出授权框，请按以下步骤手动开启：',
    "If you accidentally tapped Don't Allow or the system prompt did not appear, enable notifications manually:",
    '誤って拒否した場合や確認画面が表示されない場合は、次の手順で手動許可してください：',
  ],
  'bodyDeniedWindows': [
    'Windows 桌面通知当前处于关闭状态，请按以下提示处理后返回应用：',
    'Windows desktop notifications are currently blocked. Follow the step below and return to DontForget:',
    'Windows のデスクトップ通知がブロックされています。下の案内を確認して戻ってください：',
  ],
  'bodyExactAlarm': [
    '系统通知已开启，但精确提醒权限未打开；省电策略可能导致定时提醒延迟。',
    'Notifications are on, but exact alarms are off. Battery optimization may delay scheduled reminders.',
    '通知は有効ですが正確なアラームがオフのため、省電力機能で通知が遅れる場合があります。',
  ],
  'bodyPresentationDegraded': [
    '系统通知已允许，但当前关闭了横幅或提示音，建议在系统设置中开启以免错过提醒。',
    'Notifications are allowed, but banners or sounds are turned off. Enable them in system settings so alerts stand out.',
    '通知は許可されていますがバナーやサウンドがオフです。見逃さないようシステム設定で有効にしてください。',
  ],
  'howToEnableHeading': [
    '误点拒绝或无法弹窗？按以下步骤重新授权：',
    'Accidentally denied? How to allow notifications:',
    '誤って拒否した場合の有効化手順：',
  ],
  'guideAndroid': [
    '系统设置 → 应用 → 别忘了（DontForget）→ 通知 → 开启「所有通知」开关，返回后自动生效。',
    'Settings → Apps → DontForget → Notifications → Turn on "All notifications", then return to the app.',
    '設定 → アプリ → DontForget → 通知 → 「すべての通知」をオンにしてアプリに戻ってください。',
  ],
  'guideIOS': [
    '系统设置 → 通知 → 别忘了（DontForget）→ 开启「允许通知」（建议勾选横幅与声音），返回后自动生效。',
    'Settings → Notifications → DontForget → Turn on "Allow Notifications" (with banners & sounds), then return.',
    '設定 → 通知 → DontForget → 「通知を許可」をオンにしてアプリに戻ってください。',
  ],
  'guideMacOS': [
    '系统设置 → 通知 → 别忘了（DontForget）→ 开启「允许通知」，返回后自动生效。',
    'System Settings → Notifications → DontForget → Turn on "Allow Notifications", then return.',
    'システム設定 → 通知 → DontForget → 「通知を許可」をオンにして戻ってください。',
  ],
  'guideWindows': [
    'Windows 设置 → 系统 → 通知 → 开启顶部「通知」总开关，并在应用列表中开启「DontForget」，返回后自动生效。',
    'Windows Settings → System → Notifications → Turn on Notifications and enable DontForget, then return.',
    'Windows 設定 → システム → 通知 → 通知をオンにし、一覧で「DontForget」を有効にして戻ってください。',
  ],
  'guideWindowsUser': [
    '检测到 Windows 全局「通知」总开关已关闭。请前往 Windows 设置 → 系统 → 通知，先开启顶部总开关，返回后自动生效。',
    'Windows global notifications are turned off. Open Windows Settings → System → Notifications and turn on the main Notifications toggle.',
    'Windows の通知全体がオフです。Windows 設定 → システム → 通知 から全体の通知スイッチをオンにしてください。',
  ],
  'guideWindowsApp': [
    '检测到 Windows 已单独关闭「DontForget」的通知开关。请前往 Windows 设置 → 系统 → 通知，在应用列表中重新开启「DontForget」。',
    'Notifications are disabled specifically for DontForget. Open Windows Settings → System → Notifications and enable DontForget in the app list.',
    'DontForget の通知のみオフになっています。Windows 設定 → システム → 通知 のアプリ一覧で「DontForget」をオンにしてください。',
  ],
  'guideWindowsPolicy': [
    '当前设备受 Windows 组策略限制已禁用桌面通知，请联系系统管理员；应用打开期间仍可在应用内接收提醒。',
    'Desktop notifications are disabled by Windows Group Policy on this device. Contact your administrator; in-app reminders still work while open.',
    'この端末ではグループポリシーによりデスクトップ通知が無効化されています。アプリ使用中のアプリ内通知は引き続き動作します。',
  ],
  'guideWindowsManifest': [
    '未检测到开始菜单通知通道注册（常见于直接运行绿色便携版）。建议使用安装版或通过开始菜单快捷方式启动以启用系统弹窗。',
    'Start Menu notification registration was not detected (common in portable builds). Use the installed build or launch via the Start Menu shortcut.',
    'スタートメニューの通知登録が見つかりません（ポータブル版で発生します）。インストーラー版またはスタートメニューから起動してください。',
  ],
  'guideGeneric': [
    '请在系统「设置 → 通知」中找到 DontForget 并开启通知开关，返回后自动生效。',
    'Open System Settings → Notifications and allow notifications for DontForget, then return.',
    'システム設定の「通知」から DontForget の通知を許可して戻ってください。',
  ],
  'enableOneTap': [
    '一键允许通知',
    'Allow notifications',
    'ワンタップで通知を許可',
  ],
  'enableExactAlarmOneTap': [
    '开启精确提醒',
    'Allow exact alarms',
    '正確なアラームを許可',
  ],
  'enableWindowsOneTap': [
    '一键开启系统通知',
    'Enable Windows notifications',
    'Windows 通知設定を開く',
  ],
  'openSystemSettings': [
    '前往系统通知设置',
    'Open system notification settings',
    'システム通知設定を開く',
  ],
  'retryRequest': ['再次请求权限', 'Ask again', 'もう一度リクエスト'],
  'recheckStatus': ['重新检测', 'Check again', '再確認'],
  'dismissLater': [
    '稍后提醒开启通知',
    'Remind me later',
    '後で通知を設定',
  ],
  'quietIndicatorTooltip': [
    '系统通知未开启，点击开启',
    'System notifications are off, tap to enable',
    'システム通知がオフです。タップして有効化',
  ],
  'badgeEnabled': ['已开启', 'On', 'オン'],
  'badgeOff': ['未开启', 'Off', 'オフ'],
  'badgeNeedsAttention': ['需优化', 'Optimize', '要確認'],
  'windowsStatusEnabled': ['已开启', 'Enabled', '有効'],
  'windowsStatusDisabled': ['已关闭', 'Turned off', 'オフ'],
  'windowsStatusHint': [
    'Windows 桌面提醒通过系统通知中心送达；如未看到弹窗，请确认顶部通知总开关及专注助手设置。',
    'Windows desktop alerts are delivered via the Windows Notification Center. Check the system Notifications toggle and Do Not Disturb if alerts do not appear.',
    'Windows のデスクトップ通知は通知センター経由で届きます。表示されない場合は通知設定と応答不可モードを確認してください。',
  ],
  'windowsToastEnabled': [
    'Windows 桌面通知：已开启',
    'Windows desktop notifications: Enabled',
    'Windows デスクトップ通知：有効',
  ],
  'windowsToastDisabled': [
    'Windows 桌面通知：已在系统设置中关闭',
    'Windows desktop notifications: Turned off in Windows Settings',
    'Windows デスクトップ通知：システム設定でオフ',
  ],
  'feedbackDenied': [
    '未获得系统通知权限，请参考上方指引或点击“前往系统通知设置”开启。',
    'Notification permission was not granted. Follow the steps above or open system notification settings.',
    '通知権限が許可されていません。上の手順または「システム通知設定を開く」から有効にしてください。',
  ],
  'feedbackSettingsOpened': [
    '已打开系统通知设置，开启通知开关后返回即可自动生效。',
    'Opened system notification settings. Turn notifications on and return to DontForget.',
    'システム通知設定を開きました。通知をオンにして戻ると自動反映されます。',
  ],
  'feedbackSettingsFailed': [
    '未能自动跳转到系统通知设置，请按上方指引手动前往系统设置开启。',
    'Could not open system settings automatically. Please follow the steps above manually.',
    '設定画面を自動で開けませんでした。上の手順に沿って手動で有効にしてください。',
  ],
};
