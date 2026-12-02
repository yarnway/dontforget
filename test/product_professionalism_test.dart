import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/command_palette_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('upload material copy and l10n badges stay concise and emoji-free across locales', () {
    final emojiPattern = RegExp(
      r'[\u23F0-\u23FF\u2600-\u27BF]|[\uD83C-\uDBFF][\uDC00-\uDFFF]',
    );

    final zh = AppLocalizations(const Locale('zh'));
    expect(zh.get('uploadMaterial'), '上传素材');
    expect(zh.get('uploadMaterialDesc'), '将自动解析内容并为您创建智能待办与日程提醒');
    expect(zh.get('uploadMaterialFormats'), '支持图片、文档、PDF 与视频');
    expect(zh.get('analyzingStatus'), '解析中');

    final en = AppLocalizations(const Locale('en'));
    expect(en.get('uploadMaterial'), 'Upload Material');
    expect(en.get('uploadMaterialDesc'), isNot(contains('AI will')));

    final ja = AppLocalizations(const Locale('ja'));
    expect(ja.get('uploadMaterial'), '素材をアップロード');
    expect(ja.get('uploadMaterialDesc'), isNot(contains('AIが')));

    const auditedKeys = [
      'uploadMaterial',
      'uploadMaterialDesc',
      'uploadMaterialFormats',
      'analyzingStatus',
      'commandQuickCaptureDesc',
      'commandClearNoticesDesc',
      'commandSettingsDesc',
      'emptyTodayTitle',
      'emptyFutureTitle',
      'emptyCompletedTitle',
      'emptyAllTitle',
      'emptyMissedTitle',
      'emotionFilteredBadge',
      'promotedToQ1Badge',
      'contextWifiConnectedToast',
      'managerRole',
      'decomposerRole',
      'schedulerRole',
    ];
    for (final locale in const [Locale('en'), Locale('zh'), Locale('ja')]) {
      final loc = AppLocalizations(locale);
      for (final key in auditedKeys) {
        final value = loc.get(key);
        expect(value, isNot(equals(key)), reason: 'Missing $key in ${locale.languageCode}');
        expect(
          emojiPattern.hasMatch(value),
          isFalse,
          reason: 'Unexpected inline emoji in ${locale.languageCode}.$key: $value',
        );
      }
    }
  });

  test('AppTheme defines cohesive scrollbar, progress, text button, and list tile themes', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      expect(theme.scrollbarTheme.radius, const Radius.circular(999));
      expect(theme.progressIndicatorTheme.strokeCap, StrokeCap.round);
      expect(theme.textButtonTheme.style?.shape, isNotNull);
      expect(theme.listTileTheme.shape, isA<RoundedRectangleBorder>());
    }
  });

  testWidgets('CommandPaletteDialog uses left-aligned search input cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('en'), Locale('zh'), Locale('ja')],
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light,
        home: Scaffold(
          body: CommandPaletteDialog(
            actions: [
              CommandPaletteAction(
                id: 'settings',
                title: '设置',
                subtitle: '偏好设置、AI 服务、通知与数据备份',
                icon: Icons.settings_outlined,
                shortcut: ',',
                onExecute: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.textAlign, TextAlign.start);
    expect(find.text('偏好设置、AI 服务、通知与数据备份'), findsOneWidget);
  });
}
