import 'dart:io';
import 'dart:ui' as ui;
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/providers/task_search_provider.dart';
import 'package:dont_forget/services/task_search_index.dart';
import 'package:dont_forget/ui/widgets/task_card.dart';
import 'package:dont_forget/ui/widgets/task_filter_bar.dart';
import 'package:dont_forget/ui/widgets/task_search_panel.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Index extends TaskSearchNotifier {
  _Index(this.tasks);
  List<Reminder> tasks;
  @override
  TaskSearchIndex build() => TaskSearchIndex(tasks);
  void replace(List<Reminder> tasks) =>
      state = TaskSearchIndex(tasks, previous: state);
}

void main() {
  final now = DateTime.now();
  final fixtures = [
    Reminder(
      id: 'planning',
      taskTitle: 'Plan the next release',
      quadrantLevel: 2,
      taskSummary: 'Review the checklist with the team',
      subTasks: '["Update release notes"]',
      triggerTime: now.add(const Duration(days: 1)),
      createdAt: now,
    ),
    Reminder(
      id: 'overdue',
      taskTitle: 'Send the weekly update',
      quadrantLevel: 1,
      triggerTime: now.subtract(const Duration(days: 1)),
      createdAt: now.subtract(const Duration(days: 1)),
    ),
    Reminder(
      id: 'done',
      taskTitle: 'Archive the previous release',
      quadrantLevel: 3,
      isCompleted: true,
    ),
  ];
  late _Index index;
  String query = '';
  late StateSetter rebuild;

  setUpAll(() async {
    if (const bool.fromEnvironment('UI_PREVIEW')) {
      final font = File(const String.fromEnvironment('PREVIEW_FONT'));
      final icons = File(const String.fromEnvironment('PREVIEW_ICONS'));
      for (final family in ['Ahem', 'Roboto']) {
        await (FontLoader(
          family,
        )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(icons.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  Future<void> show(
    WidgetTester tester, {
    double width = 768,
    double height = 800,
    double scale = 1,
    Brightness brightness = Brightness.light,
    String language = 'en',
    List<Reminder>? tasks,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    index = _Index(tasks ?? fixtures);
    query = '';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [taskSearchIndexProvider.overrideWith(() => index)],
        child: RepaintBoundary(
          key: const ValueKey('search-preview'),
          child: MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF7A8B8B),
                brightness: brightness,
              ),
            ),
            locale: Locale(language),
            supportedLocales: const [Locale('en'), Locale('zh'), Locale('ja')],
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              appBar: AppBar(title: const Text('DontForget')),
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return TaskSearchPanel(
                    query: query,
                    onClearQuery: () => rebuild(() => query = ''),
                    onPlayMedia: (_) {},
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> visible(WidgetTester tester) => tester
      .widgetList<TaskCard>(find.byType(TaskCard))
      .map((c) => c.task.id)
      .toList();

  testWidgets('browse, combine text and status, sort, reset and refresh data', (
    tester,
  ) async {
    await show(tester);
    expect(visible(tester), ['planning', 'overdue', 'done']);
    await tester.tap(find.byKey(const ValueKey('search-filter-pending')));
    await tester.pumpAndSettle();
    expect(visible(tester), ['planning', 'overdue']);
    rebuild(() => query = 'release checklist');
    await tester.pumpAndSettle();
    expect(visible(tester), ['planning']);
    index.replace([
      fixtures.first.copyWith(isCompleted: true),
      fixtures[1],
      fixtures[2],
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(TaskCard), findsNothing);
    expect(find.text('No matches in this status'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search-show-all')));
    await tester.pumpAndSettle();
    expect(query, 'release checklist');
    expect(visible(tester), ['planning']);
    expect(find.byKey(const ValueKey('search-show-all')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('search-reset')));
    await tester.pumpAndSettle();
    expect(query, '');
    expect(visible(tester), ['planning', 'overdue', 'done']);
    await tester.tap(find.byKey(const ValueKey('search-sort')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<TaskSearchSort>,
        'Reminder time',
      ),
    );
    await tester.pumpAndSettle();
    expect(visible(tester), ['overdue', 'planning', 'done']);
    await tester.tap(find.byKey(const ValueKey('search-sort')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<TaskSearchSort>,
        'Priority',
      ),
    );
    await tester.pumpAndSettle();
    expect(visible(tester), ['overdue', 'planning', 'done']);
    index.replace([fixtures[2]]);
    await tester.pumpAndSettle();
    expect(visible(tester), ['done']);
    index.replace([]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-reset')));
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizations(const Locale('en')).get('searchEmptyTitle')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mixed literal matches preserve text and explain hidden fields', (
    tester,
  ) async {
    const headline = 'Review [V2] release';
    const original = 'Do not display this transcript: ticket 817';
    await show(
      tester,
      tasks: [
        Reminder(
          id: 'notes',
          taskTitle: headline,
          taskSummary: 'Ask the team',
          subTasks: '["Confirm venue"]',
          sourceText: original,
          quadrantLevel: 2,
        ),
      ],
    );
    rebuild(() => query = '  [v2] VIEW review team 817 venue ');
    await tester.pumpAndSettle();
    expect(visible(tester), ['notes']);
    expect(find.text(original), findsNothing);
    expect(
      find.text('Matched in Original text · Micro habits'),
      findsOneWidget,
    );
    List<String?> highlights(String label) {
      final text = tester.widget<Text>(find.text(label));
      expect(text.semanticsLabel, label);
      return (text.textSpan! as TextSpan).children!
          .whereType<TextSpan>()
          .where((span) => span.style?.backgroundColor != null)
          .map((span) => span.text)
          .toList();
    }

    expect(highlights(headline), ['Review', '[V2]']);
    expect(highlights('Ask the team'), ['team']);
    rebuild(() => query = 'rev review');
    await tester.pumpAndSettle();
    expect(highlights(headline), ['Review']);
    rebuild(() => query = 'no such result');
    await tester.pumpAndSettle();
    expect(find.text('Try fewer keywords or reset filters.'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-show-all')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('status recovery keeps keywords and sort in a short viewport', (
    tester,
  ) async {
    await show(tester, width: 390, height: 340, language: 'zh');
    await tester.tap(find.byKey(const ValueKey('search-sort')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<TaskSearchSort>, '提醒时间优先'),
    );
    await tester.pumpAndSettle();
    rebuild(() => query = 'release');
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('task-surface-planning'));
    expect(tester.getTopLeft(first).dy, lessThan(180));
    final overdue = find.byKey(const ValueKey('search-filter-overdue'));
    await tester.ensureVisible(overdue);
    await tester.tap(overdue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-show-all')));
    await tester.pumpAndSettle();
    expect(query, 'release');
    expect(find.text('提醒时间优先'), findsOneWidget);
    expect(find.text('搜索结果 · 2'), findsOneWidget);
    expect(visible(tester).first, 'planning');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
    await tester.pumpAndSettle();
    expect(visible(tester), contains('done'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hover actions leave a stable, unobstructed long title', (
    tester,
  ) async {
    const title =
        'A long release title that wraps and keeps every action reachable';
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await show(
      tester,
      width: 750,
      tasks: [fixtures.first.copyWith(taskTitle: title)],
    );
    final heading = find.text(title);
    final before = tester.getRect(heading);
    await mouse.moveTo(before.center);
    await tester.pumpAndSettle();
    final edit = find.byKey(const ValueKey('hover-edit-planning'));
    expect(edit.hitTestable(), findsOneWidget);
    final actions = tester.getRect(
      find.byKey(const ValueKey('hover-actions-planning')),
    );
    expect(tester.getRect(heading), before);
    expect(before.right, lessThanOrEqualTo(actions.left));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(edit.hitTestable(), findsNothing);
    expect(tester.getRect(heading), before);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('priority sort reorders by quadrant ahead of reminder time', (
    tester,
  ) async {
    await show(
      tester,
      tasks: [
        Reminder(
          id: 'q2-early',
          taskTitle: 'Low urgency due soon',
          quadrantLevel: 2,
          triggerTime: now.add(const Duration(hours: 1)),
        ),
        Reminder(
          id: 'q1-later',
          taskTitle: 'Urgent due later',
          quadrantLevel: 1,
          triggerTime: now.add(const Duration(days: 2)),
        ),
        Reminder(
          id: 'q1-done',
          taskTitle: 'Completed urgent task',
          quadrantLevel: 1,
          triggerTime: now.subtract(const Duration(hours: 1)),
          isCompleted: true,
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('search-sort')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<TaskSearchSort>, 'Priority'),
    );
    await tester.pumpAndSettle();
    expect(visible(tester), ['q1-later', 'q2-early', 'q1-done']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('filter chip count updates preserve user horizontal scroll', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var count = 1;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return TaskFilterBar(
                singleRow: true,
                filters: [
                  TaskFilterChip(
                    key: const ValueKey('chip-0'),
                    label: 'First Status',
                    count: count,
                    selected: true,
                    onSelect: () {},
                  ),
                  for (var i = 1; i <= 5; i++)
                    TaskFilterChip(
                      key: ValueKey('chip-$i'),
                      label: 'Filter Option $i',
                      count: i,
                      selected: false,
                      onSelect: () {},
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final scrolledOffset = scrollable.position.pixels;
    expect(scrolledOffset, greaterThan(0));
    update(() => count = 42);
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, scrolledOffset);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ten thousand results are rendered lazily', (tester) async {
    await show(
      tester,
      tasks: List.generate(
        10000,
        (i) => Reminder(id: '$i', taskTitle: 'Task $i', quadrantLevel: 3),
      ),
    );
    expect(find.text('Search Results · 10000'), findsOneWidget);
    expect(find.byType(TaskCard).evaluate().length, lessThan(30));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final width in [375.0, 768.0, 1440.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('search layout $width ${brightness.name}', (tester) async {
        await show(tester, width: width, brightness: brightness);
        expect(tester.takeException(), isNull);
        if (width == 1440) {
          expect(tester.getSize(find.byType(CustomScrollView)).width, 1040);
        }
        if (const bool.fromEnvironment('UI_PREVIEW')) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('search-preview')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory('dist/search-preview').create(recursive: true);
            await File(
              'dist/search-preview/search-${width.toInt()}-${brightness.name}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
  for (final language in ['en', 'zh', 'ja']) {
    testWidgets('large text in a short keyboard viewport $language', (
      tester,
    ) async {
      await show(tester, width: 375, height: 350, scale: 2, language: language);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
