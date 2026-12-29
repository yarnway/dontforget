import 'dart:ui';

import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/services/desktop_window_service.dart';
import 'package:dont_forget/services/platform_shortcuts.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/services/shared_minute_clock.dart';
import 'package:dont_forget/services/task_search_index.dart';
import 'package:dont_forget/ui/widgets/workspace_frame.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SharedMinuteClock performance & lifecycle', () {
    test('aligns precisely to the next minute boundary with 50ms buffer', () {
      expect(
        SharedMinuteClock.delayUntilNextMinute(DateTime(2030, 5, 10, 8, 15, 0)),
        const Duration(minutes: 1, milliseconds: 50),
      );
      expect(
        SharedMinuteClock.delayUntilNextMinute(
          DateTime(2030, 5, 10, 8, 15, 42, 500),
        ),
        const Duration(seconds: 17, milliseconds: 550),
      );
    });

    test('schedules lazily only while listeners are attached and cancels on detach', () {
      var current = DateTime(2030, 5, 10, 8, 15, 30);
      final clock = SharedMinuteClock(
        now: () => current,
        observeLifecycle: false,
      );
      expect(clock.isScheduled, isFalse);

      var ticks = 0;
      void listener() => ticks++;
      clock.addListener(listener);
      expect(clock.isScheduled, isTrue);

      current = DateTime(2030, 5, 10, 8, 16, 0);
      clock.tickNow();
      expect(ticks, 1);
      expect(clock.value, current);

      clock.removeListener(listener);
      expect(clock.isScheduled, isFalse);
      clock.dispose();
    });

    test('suspends timer when backgrounded and refreshes immediately on resume', () {
      var current = DateTime(2030, 5, 10, 8, 15, 10);
      final clock = SharedMinuteClock(
        now: () => current,
        observeLifecycle: true,
      );
      var ticks = 0;
      void listener() => ticks++;
      clock.addListener(listener);
      expect(clock.isScheduled, isTrue);

      clock.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(clock.isScheduled, isFalse);

      current = DateTime(2030, 5, 10, 8, 20, 5);
      clock.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(clock.isScheduled, isTrue);
      expect(ticks, 1);
      expect(clock.value, current);

      clock.removeListener(listener);
      clock.dispose();
    });
  });

  group('PlatformShortcuts & AltGr international keyboard safety', () {
    test('excludes AltGr (Ctrl+Alt) while accepting pure Ctrl/Cmd', () {
      expect(
        PlatformShortcuts.isPrimaryCommandModifier(
          isControlPressed: true,
          isMetaPressed: false,
          isAltPressed: false,
        ),
        isTrue,
      );
      expect(
        PlatformShortcuts.isPrimaryCommandModifier(
          isControlPressed: false,
          isMetaPressed: true,
          isAltPressed: false,
        ),
        isTrue,
      );
      // AltGr on Windows/Linux reports Ctrl + Alt simultaneously -> must NOT trigger.
      expect(
        PlatformShortcuts.isPrimaryCommandModifier(
          isControlPressed: true,
          isMetaPressed: false,
          isAltPressed: true,
        ),
        isFalse,
      );
      expect(PlatformShortcuts.formatCombo(TargetPlatform.macOS, 'K'), '⌘K');
      expect(
        PlatformShortcuts.formatCombo(TargetPlatform.windows, 'K'),
        'Ctrl+K',
      );
      expect(
        PlatformShortcuts.formatCombo(TargetPlatform.linux, 'F'),
        'Ctrl+F',
      );
    });
  });

  group('Cross-platform CRLF, full-width CJK punctuation, and geometry guards', () {
    test('extractChecklist handles Windows CRLF and legacy CR line endings', () {
      final crlf = QuickReminderParser.extractChecklist(
        'Windows 粘贴清单：\r\n- 第一项\r\n- 第二项\r\n- 第三项',
      );
      expect(crlf, isNotNull);
      expect(crlf!.title, 'Windows 粘贴清单');
      expect(crlf.items, ['第一项', '第二项', '第三项']);

      final crOnly = QuickReminderParser.extractChecklist(
        'Legacy CR\r- Alpha\r- Beta',
      );
      expect(crOnly, isNotNull);
      expect(crOnly!.items, ['Alpha', 'Beta']);
    });

    test('parses and searches full-width CJK ＃tags, ＠projects, and ideographic space', () {
      const input = '整理周报　＠研发　＃周报　＃复盘　！1';
      expect(QuickReminderParser.extractProject(input), '研发');
      expect(QuickReminderParser.extractTags(input), ['周报', '复盘']);
      expect(QuickReminderParser.extractPriority(input), 1);

      final task = Reminder(
        id: 'fw-1',
        taskTitle: '整理周报',
        quadrantLevel: 1,
        detailsJson: const TaskDetails(
          project: '研发',
          tags: ['周报', '复盘'],
        ).encode(),
      );
      final index = TaskSearchIndex([task]);
      expect(index.search('＠研发　＃周报　！1').map((r) => r.id), ['fw-1']);
    });

    test('WorkspaceFrame & DesktopWindowService safely handle degenerate/NaN bounds', () {
      expect(WorkspaceFrame.widthFor(0), greaterThan(0));
      expect(WorkspaceFrame.widthFor(double.nan), greaterThan(0));
      expect(WorkspaceFrame.widthFor(double.infinity), greaterThan(0));
      expect(WorkspaceFrame.pageWidthFor(-100), 960.0);
      expect(WorkspaceFrame.taskColumnsFor(double.nan), 1);
      expect(WorkspaceFrame.taskColumnsFor(0), 1);
      expect(
        WorkspaceFrame.taskColumnsFor(1600, textScale: double.nan),
        3,
      );

      final clamped = DesktopWindowService.validateAndClamp(
        prefs: const WindowPreferences(width: 1000, height: 700, x: 50, y: 50),
        displayBounds: const [
          Rect.fromLTWH(0, 0, 0, 0),
          Rect.fromLTWH(double.nan, 0, 1920, 1080),
        ],
        primaryDisplayBounds: const Rect.fromLTWH(0, 0, 0, 0),
      );
      expect(clamped.width.isFinite && clamped.width >= 480, isTrue);
      expect(clamped.height.isFinite && clamped.height >= 360, isTrue);
      expect(clamped.x!.isFinite && clamped.y!.isFinite, isTrue);
    });
  });
}
