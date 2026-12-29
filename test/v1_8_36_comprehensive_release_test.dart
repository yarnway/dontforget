import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/l10n/data_protection_strings.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/services/platform_shortcuts.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/services/shared_minute_clock.dart';
import 'package:dont_forget/services/task_search_index.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/keyboard_shortcuts_dialog.dart';
import 'package:dont_forget/ui/widgets/portable_backup_panel.dart';
import 'package:dont_forget/ui/widgets/workspace_frame.dart';
import 'package:flutter/material.dart';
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
  group('v1.8.36 Advanced search operators & full-width colon support', () {
    final now = DateTime(2030, 6, 15, 12, 0);
    final tasks = [
      Reminder(
        id: 'overdue-1',
        taskTitle: '提交季度复盘',
        quadrantLevel: 1,
        triggerTime: DateTime(2030, 6, 15, 9, 0),
        detailsJson: const TaskDetails(project: '产品', tags: ['复盘']).encode(),
      ),
      Reminder(
        id: 'done-1',
        taskTitle: '发送周报',
        quadrantLevel: 2,
        isCompleted: true,
        triggerTime: DateTime(2030, 6, 14, 18, 0),
        detailsJson: const TaskDetails(
          project: '产品',
          checklist: [ChecklistItem('c1', '核对数据', done: true)],
        ).encode(),
      ),
      Reminder(
        id: 'todo-future',
        taskTitle: '整理设计规范',
        quadrantLevel: 3,
        isPinned: true,
        triggerTime: DateTime(2030, 6, 16, 10, 0),
      ),
      Reminder(
        id: 'memo-nodue',
        taskTitle: '买咖啡豆',
        quadrantLevel: 4,
      ),
    ];

    test('filters is:overdue, is:done, is:todo accurately with deterministic now', () {
      final index = TaskSearchIndex(tasks);
      expect(
        index.search('is:overdue', now: now).map((r) => r.id).toList(),
        ['overdue-1'],
      );
      expect(
        index.search('is:done', now: now).map((r) => r.id).toList(),
        ['done-1'],
      );
      expect(
        index.search('is:todo', now: now).map((r) => r.id).toList(),
        ['overdue-1', 'todo-future', 'memo-nodue'],
      );
      expect(
        index.search('is:todo no:due', now: now).map((r) => r.id).toList(),
        ['memo-nodue'],
      );
    });

    test('accepts CJK full-width colon (：) across all structured operators', () {
      final index = TaskSearchIndex(tasks);
      expect(TaskSearchIndex.isStructuredOperator('is：overdue'), isTrue);
      expect(TaskSearchIndex.isStructuredOperator('is：done'), isTrue);
      expect(TaskSearchIndex.isStructuredOperator('has：checklist'), isTrue);
      expect(TaskSearchIndex.isStructuredOperator('no：due'), isTrue);

      expect(
        index.search('is：overdue ＠产品', now: now).map((r) => r.id).toList(),
        ['overdue-1'],
      );
      expect(
        index.search('is：done has：checklist', now: now).map((r) => r.id).toList(),
        ['done-1'],
      );
      expect(
        index.search('is：pinned is：todo', now: now).map((r) => r.id).toList(),
        ['todo-future'],
      );
    });
  });

  group('v1.8.36 PortableBackupPanel workspace summary & accessibility', () {
    testWidgets('shows live workspace task/media summary at 320px @ 2.0x across zh/en/ja', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final lang in ['zh', 'en', 'ja']) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: Locale(lang),
              supportedLocales: _supported,
              localizationsDelegates: _delegates,
              theme: lang == 'en' ? AppTheme.dark : AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: InlineFeedback(child: child!),
              ),
              home: const Scaffold(body: PortableBackupPanel()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('backup-workspace-summary')),
          findsOneWidget,
        );
        final ctx = tester.element(find.byType(PortableBackupPanel));
        expect(find.textContaining(protectionText(ctx, 'taskCount')), findsOneWidget);
        expect(find.textContaining(protectionText(ctx, 'mediaCount')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'overflow for $lang');
      }
    });
  });

  group('v1.8.36 Cross-platform synthesis regression (v1.8.33-v1.8.36)', () {
    testWidgets('combines clock, shortcuts, parser, geometry guards, and shortcuts modal cleanly', (
      tester,
    ) async {
      // 1. SharedMinuteClock notifies on resume even with identical timestamp.
      final fixed = DateTime(2030, 6, 15, 12, 0, 0);
      final clock = SharedMinuteClock(now: () => fixed, observeLifecycle: true);
      var notifications = 0;
      void listener() => notifications++;
      clock.addListener(listener);
      clock.didChangeAppLifecycleState(AppLifecycleState.paused);
      clock.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(notifications, 1);
      clock.removeListener(listener);
      clock.dispose();

      // 2. PlatformShortcuts cross-platform formatting & AltGr exclusion.
      expect(PlatformShortcuts.formatCombo(TargetPlatform.macOS, 'F'), '⌘F');
      expect(PlatformShortcuts.formatCombo(TargetPlatform.windows, 'F'), 'Ctrl+F');
      expect(
        PlatformShortcuts.isPrimaryCommandModifier(
          isControlPressed: true,
          isMetaPressed: false,
          isAltPressed: true,
        ),
        isFalse,
      );

      // 3. QuickReminderParser relative days + CRLF checklist + full-width CJK.
      final checklist = QuickReminderParser.extractChecklist(
        '迭代核验\r\n- 校验检索算子\r\n- 校验备份摘要',
      );
      expect(checklist?.items, ['校验检索算子', '校验备份摘要']);
      expect(QuickReminderParser.extractProject('复盘　＠核心'), '核心');

      // 4. WorkspaceFrame degenerate guards.
      expect(WorkspaceFrame.taskColumnsFor(double.nan), 1);
      expect(WorkspaceFrame.widthFor(0), greaterThan(0));

      // 5. KeyboardShortcutsDialog includes new search operator guidance.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: _supported,
          localizationsDelegates: _delegates,
          theme: AppTheme.light.copyWith(platform: TargetPlatform.windows),
          home: const Scaffold(body: KeyboardShortcutsDialog()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('is:overdue / has:media'),
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('keyboard-shortcuts-dialog')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('is:overdue / has:media'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
