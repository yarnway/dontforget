import 'package:flutter/material.dart';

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

const _strings = <String, List<String>>{
  'title': ['系统通知权限', 'System notification permission', 'システム通知の権限'],
  'promptUnconfigured': [
    '为及时接收提醒，请选择本设备的通知允许方式。',
    'Choose how DontForget should deliver reminder notifications on this device.',
    'リマインダーを受け取るため、この端末での通知許可方法を選択してください。',
  ],
  'promptOsBlocked': [
    '系统通知当前未开启，请在系统弹窗中允许或前往系统通知设置启用。',
    'System notifications are currently off. Allow them when prompted or turn them on in system settings.',
    'システム通知がオフです。確認画面で許可するか、システム通知設定から有効にしてください。',
  ],
  'choiceAlways': ['始终允许', 'Always allow', '常に許可'],
  'choiceWhileUsing': ['使用时允许', 'Allow while using', '使用中のみ許可'],
  'choiceOnce': ['本次允许', 'Allow this time', '今回のみ許可'],
  'openSystemSettings': [
    '系统通知设置',
    'System notification settings',
    'システム通知設定',
  ],
  'dismissLater': [
    '稍后配置通知权限',
    'Configure notifications later',
    '後で通知を設定',
  ],
  'currentModeLabel': [
    '本设备授权方式',
    'Device notification mode',
    'この端末の通知許可方式',
  ],
  'modeUnset': ['尚未配置', 'Not configured', '未設定'],
  'modeAlways': [
    '始终允许（后台与锁屏也会提醒）',
    'Always allow (including background & tray alerts)',
    '常に許可（バックグラウンドでも通知）',
  ],
  'modeWhileUsing': [
    '使用时允许（仅应用前台活跃时提醒）',
    'Allow while using (in-app alerts only while active)',
    '使用中のみ許可（アプリ使用中のみ通知）',
  ],
  'modeOnce': [
    '本次允许（下次启动重新询问）',
    'Allow this time (ask again on next launch)',
    '今回のみ許可（次回起動時に再確認）',
  ],
  'modeHint': [
    '“始终允许”会调度系统级通知；“使用时允许”仅在应用打开使用期间提醒；“本次允许”仅对本次启动生效。',
    '"Always allow" schedules OS notifications, "Allow while using" only notifies while the app is open, and "Allow this time" asks again next launch.',
    '「常に許可」はシステム通知を使用し、「使用中のみ許可」はアプリ使用中のみ通知、「今回のみ許可」は今回の起動中のみ有効です。',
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
  'feedbackSettingsOpened': [
    '系统通知尚未开启，已尝试打开系统通知设置。开启后返回即可生效。',
    'System notifications are still off. Opened system notification settings—return after enabling them.',
    'システム通知がオフのため設定画面を開きました。有効にしてから戻ってください。',
  ],
  'feedbackStillBlocked': [
    '系统通知尚未开启，请点击“系统通知设置”手动允许本应用发送通知。',
    'System notifications are still off. Open system notification settings to allow notifications for DontForget.',
    'システム通知がオフのままです。「システム通知設定」から通知を許可してください。',
  ],
  'feedbackRequestFailed': [
    '未能弹出系统通知授权框，请前往系统通知设置检查权限。',
    'Could not open the system permission prompt. Check notification permissions in system settings.',
    'システム通知の確認画面を開けませんでした。システム通知設定を確認してください。',
  ],
};
