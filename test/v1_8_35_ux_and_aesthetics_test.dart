import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/l10n/preferences_strings.dart';
import 'package:dont_forget/l10n/shortcuts_strings.dart';
import 'package:dont_forget/providers/global_capture_provider.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/keyboard_shortcuts_dialog.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _delegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizationsDelegate(),
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
const _supported = <Locale>[Locale('zh'), Locale('en'), Locale('ja')];

void main() {
  group('v1.8.35 KeyboardShortcutsDialog UX & responsive layout', () {
    testWidgets('shows macOS ⌘ keycaps vs Windows Ctrl+ keycaps and closes on Esc', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: _supported,
          localizationsDelegates: _delegates,
          theme: AppTheme.light.copyWith(platform: TargetPlatform.macOS),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => KeyboardShortcutsDialog.show(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('keyboard-shortcuts-dialog')), findsOneWidget);
      expect(find.text('⌘K'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('⌘ + / - / 0'),
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('keyboard-shortcuts-dialog')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('⌘ + / - / 0'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('keyboard-shortcuts-dialog')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly at 320px @ 2.0x text scale across zh/en/ja and dark mode', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final lang in ['zh', 'en', 'ja']) {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(lang),
            supportedLocales: _supported,
            localizationsDelegates: _delegates,
            theme: AppTheme.dark.copyWith(platform: TargetPlatform.windows),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: const Scaffold(body: KeyboardShortcutsDialog()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(shortcutsText(lang, 'title')), findsOneWidget);
        expect(find.text('Ctrl+K'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'overflow for $lang');
      }
    });
  });

  group('v1.8.35 Empty-state one-tap smart syntax starter chips', () {
    testWidgets('inserts localized syntax snippets via CaptureInputCommand and fits 320px @ 2.0x', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final inserted = <String>[];
      final cmd = CaptureInputCommand()
        ..insertSnippet = (snippet) {
          inserted.add(snippet);
          return true;
        };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [captureInputCommandProvider.overrideWithValue(cmd)],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: _supported,
            localizationsDelegates: _delegates,
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: InlineFeedback(child: child!),
            ),
            home: Scaffold(
              body: TaskWorkspaceOverview(
                reminders: const [],
                onPlayMedia: (_) {},
                activeView: 'today',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('workspace-starter-time')), findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-starter-project')), findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-starter-priority')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('workspace-starter-time')));
      await tester.tap(find.byKey(const ValueKey('workspace-starter-time')));
      await tester.pump();
      expect(inserted, ['明天 09:00 ']);

      await tester.ensureVisible(find.byKey(const ValueKey('workspace-starter-project')));
      await tester.tap(find.byKey(const ValueKey('workspace-starter-project')));
      await tester.pump();
      expect(inserted, ['明天 09:00 ', '@工作 #待办 ']);

      expect(tester.takeException(), isNull);
    });

    testWidgets('hides starter chips on short viewports to keep compact layouts clean', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(700, 420);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: _supported,
            localizationsDelegates: _delegates,
            theme: AppTheme.light,
            home: Scaffold(
              body: InlineFeedback(
                child: TaskWorkspaceOverview(
                  reminders: const [],
                  onPlayMedia: (_) {},
                  activeView: 'today',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('workspace-starter-time')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('v1.8.35 macOS vs Windows/Linux zoom hint strings', () {
    test('provides platform-native modifier labels across zh/en/ja', () {
      for (final lang in ['zh', 'en', 'ja']) {
        expect(preferencesText(lang, 'uiScaleMacHint'), contains('⌘'));
        expect(preferencesText(lang, 'uiScaleDesktopHint'), contains('Ctrl'));
      }
    });
  });
}
