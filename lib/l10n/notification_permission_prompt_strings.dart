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
    '开启系统通知',
    'Enable notifications',
    '通知を有効にする',
  ],
  'titleDenied': [
    '系统通知未开启',
    'Notifications are off',
    '通知がオフです',
  ],
  'titleExactAlarm': [
    '精确提醒未开启',
    'Exact alarms off',
    '正確なアラームがオフ',
  ],
  'titlePresentationDegraded': [
    '通知可能被静音或隐藏',
    'Alerts may be muted',
    '通知が消音中の可能性',
  ],
  'bodyNeedAllow': [
    '开启后才能按时收到事项提醒。',
    'Allow notifications so reminders arrive on time.',
    'リマインダーを時間通りに受け取るには通知を許可してください。',
  ],
  'bodyDeniedMobile': [
    '请在系统设置中开启通知权限：',
    'Turn on notifications in System Settings:',
    'システム設定から通知をオンにしてください：',
  ],
  'bodyDeniedWindows': [
    '请在 Windows 设置中开启通知：',
    'Turn on notifications in Windows Settings:',
    'Windows 設定から通知をオンにしてください：',
  ],
  'bodyExactAlarm': [
    '省电模式下定时提醒可能延迟。',
    'Battery saving may delay scheduled reminders.',
    '省電力時に通知が遅れる場合があります。',
  ],
  'bodyPresentationDegraded': [
    '横幅或提示音已关闭，建议开启以免错过。',
    'Banners or sounds are off in system settings.',
    'バナーまたはサウンドがオフです。',
  ],
  'howToEnableHeading': [
    '手动开启步骤：',
    'How to enable:',
    '有効化の手順：',
  ],
  'guideAndroid': [
    '设置 → 应用 → 别忘了 → 通知 → 开启。',
    'Settings → Apps → DontForget → Notifications → On.',
    '設定 → アプリ → DontForget → 通知 → オン。',
  ],
  'guideIOS': [
    '设置 → 通知 → 别忘了 → 允许通知。',
    'Settings → Notifications → DontForget → Allow.',
    '設定 → 通知 → DontForget → 通知を許可。',
  ],
  'guideMacOS': [
    '系统设置 → 通知 → 别忘了 → 允许通知。',
    'System Settings → Notifications → DontForget → Allow.',
    'システム設定 → 通知 → DontForget → 通知を許可。',
  ],
  'guideWindows': [
    'Windows 设置 → 系统 → 通知 → 开启总开关并允许 DontForget。',
    'Windows Settings → System → Notifications → Enable DontForget.',
    'Windows 設定 → システム → 通知 → DontForget をオン。',
  ],
  'guideWindowsUser': [
    'Windows 全局「通知」开关已关闭，请先开启。',
    'Windows global notifications are off. Turn them on in Settings.',
    'Windows 全体の通知がオフです。設定でオンにしてください。',
  ],
  'guideWindowsApp': [
    'Windows 已单独关闭 DontForget 的通知，请重新开启。',
    'Notifications are off for DontForget in Windows Settings.',
    'DontForget の通知がオフになっています。設定でオンにしてください。',
  ],
  'guideWindowsPolicy': [
    '组策略已禁用桌面通知，应用打开时仍可收到页内提醒。',
    'Blocked by Group Policy. In-app reminders still work.',
    'グループポリシーで無効化されています。アプリ内通知は動作します。',
  ],
  'guideWindowsManifest': [
    '便携版未注册系统通知通道，请使用安装版或开始菜单启动。',
    'Portable build lacks notification registration. Use the installed build.',
    'ポータブル版は通知登録がありません。インストール版をお使いください。',
  ],
  'guideGeneric': [
    '请在系统「设置 → 通知」中允许 DontForget。',
    'Allow DontForget in System Settings → Notifications.',
    'システム設定の「通知」で DontForget を許可してください。',
  ],
  'enableOneTap': [
    '允许通知',
    'Allow notifications',
    '通知を許可',
  ],
  'enableExactAlarmOneTap': [
    '开启精确提醒',
    'Allow exact alarms',
    '正確なアラームを許可',
  ],
  'enableWindowsOneTap': [
    '去系统设置开启',
    'Open Windows settings',
    'Windows 通知設定を開く',
  ],
  'openSystemSettings': [
    '打开系统通知设置',
    'Open notification settings',
    '通知設定を開く',
  ],
  'retryRequest': ['再次请求', 'Ask again', 'もう一度リクエスト'],
  'recheckStatus': ['重新检测', 'Check again', '再確認'],
  'dismissLater': [
    '稍后提醒',
    'Later',
    '後で',
  ],
  'quietIndicatorTooltip': [
    '系统通知未开启，点击开启',
    'Notifications are off, tap to enable',
    '通知がオフです。タップして有効化',
  ],
  'badgeEnabled': ['已开启', 'On', 'オン'],
  'badgeOff': ['未开启', 'Off', 'オフ'],
  'badgeMuted': ['已关闭', 'Off', 'オフ'],
  'badgeNeedsAttention': ['需优化', 'Optimize', '要確認'],
  'masterTitle': ['系统通知', 'System notifications', 'システム通知'],
  'masterSubtitleOn': [
    '已开启，按时推送提醒',
    'On, reminders will be delivered',
    'オン・時間通りに通知します',
  ],
  'masterSubtitleOff': [
    '已关闭，不再发送系统通知',
    'Off, system notifications are paused',
    'オフ・システム通知を一時停止中',
  ],
  'masterSubtitleBlocked': [
    '需在系统中允许通知权限',
    'Allow notification permission in system settings',
    'システム設定で通知を許可してください',
  ],
  'mutedNoticeHint': [
    '已关闭系统通知，可随时在上方一键开启。',
    'System notifications are off. Toggle on above anytime.',
    'システム通知はオフです。上のスイッチでいつでもオンにできます。',
  ],
  'detailsToggle': ['更多状态', 'More details', '詳細'],
  'windowsStatusEnabled': ['已开启', 'On', 'オン'],
  'windowsStatusDisabled': ['已关闭', 'Off', 'オフ'],
  'windowsStatusHint': [
    '若未看到弹窗，请检查系统通知设置。',
    'Check Windows notification settings if alerts do not appear.',
    '表示されない場合はシステム通知設定を確認してください。',
  ],
  'windowsToastEnabled': [
    'Windows 通知已开启',
    'Windows notifications on',
    'Windows 通知オン',
  ],
  'windowsToastDisabled': [
    'Windows 通知已关闭',
    'Windows notifications off',
    'Windows 通知オフ',
  ],
  'feedbackDenied': [
    '未获得通知权限，请在系统设置中开启。',
    'Permission not granted. Enable in system settings.',
    '通知権限が許可されていません。設定で有効にしてください。',
  ],
  'feedbackSettingsOpened': [
    '已打开系统设置，开启后返回即可生效。',
    'Opened settings. Return after turning notifications on.',
    '設定を開きました。オンにして戻ると反映されます。',
  ],
  'feedbackSettingsFailed': [
    '未能打开系统设置，请手动开启。',
    'Could not open settings. Please enable manually.',
    '設定を開けませんでした。手動で有効にしてください。',
  ],
};
