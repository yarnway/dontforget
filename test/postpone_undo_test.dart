import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/ordinary_series.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/offline_management_harness.dart';
import 'support/real_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final overdue in [true, false]) {
    testWidgets(
      'independent date postpone Undo restores ${overdue ? 'overdue' : 'future'} occurrence',
      (tester) async {
        final h = OfflineManagementHarness();
        final now = DateTime.now();
        final due = now.add(Duration(minutes: overdue ? -5 : 30));
        late Reminder original, neighbor;
        await tester.runAsync(() async {
          await h.create();
          await h.notifier.saveOrdinarySeries(
            Reminder(
              id: 'series',
              taskTitle: 'Synthetic reminder',
              quadrantLevel: 2,
              triggerTime: due,
              eventTime: due.add(const Duration(minutes: 20)),
              isRecurring: true,
              recurrenceRule: 'daily',
              detailsJson: const TaskDetails(tags: ['test']).encode(),
            ),
            h.database.captureGeneration(),
            now: due.subtract(const Duration(minutes: 1)),
          );
          final dates =
              (await h.rows()).where(OrdinarySeries.isOccurrence).toList()
                ..sort((a, b) => a.id.compareTo(b.id));
          original = dates.first;
          neighbor = dates[1];
        });
        addTearDown(() async => h.dispose());
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.container,
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: const [
                Locale('en'),
                Locale('zh'),
                Locale('ja'),
              ],
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light,
              builder: (context, child) => InlineFeedback(child: child!),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    final current = ref
                        .watch(remindersProvider)
                        .firstWhere((r) => r.id == original.id);
                    return TaskCard(task: current, onPlayMedia: () {});
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final strings = AppLocalizations.of(
          tester.element(find.byType(TaskCard)),
        );
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(PopupMenuItem<String>),
            matching: find.text(strings.get('quickPostpone')),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('task-postpone-60')));
        final undo = find.text(strings.get('undo'));
        await pumpUntilRealIo(
          tester,
          () => undo.evaluate().isNotEmpty,
          reason: 'postpone persisted and Undo shown',
        );
        await tester.pump(const Duration(milliseconds: 180));
        final saved = (await tester.runAsync(() => h.row(original.id)))!;
        expect(saved.triggerTime!.isAfter(now), isTrue);
        expect(saved.triggerTime!.isAfter(original.triggerTime!), isTrue);
        h.notifications.cancelled.clear();
        h.notifications.scheduled.clear();

        await tester.tap(undo);
        await pumpUntilRealIo(tester, () {
          final current = h.container
              .read(remindersProvider)
              .firstWhere((r) => r.id == original.id);
          return current.triggerTime == original.triggerTime ||
              find
                  .text(strings.get('reminderUpdateFailed'))
                  .evaluate()
                  .isNotEmpty ||
              find
                  .text(strings.get('reminderOccurrenceChanged'))
                  .evaluate()
                  .isNotEmpty;
        }, reason: 'Undo completed or reported a failure');
        final restored = (await tester.runAsync(() => h.row(original.id)))!;
        expect(restored.triggerTime, original.triggerTime);
        expect(restored.eventTime, original.eventTime);
        expect(
          restored.details.data['scheduled_at'],
          original.details.data['scheduled_at'],
        );
        expect(restored.noticeRevision, saved.noticeRevision + 1);
        expect(
          restored.toJson(),
          original.copyWith(noticeRevision: saved.noticeRevision + 1).toJson(),
        );
        expect(
          (await tester.runAsync(() => h.row(neighbor.id)))!.toJson(),
          neighbor.toJson(),
        );
        if (overdue) {
          expect(h.notifications.cancelled, contains(original.id));
          expect(h.notifications.scheduled, isNot(contains(original.id)));
        } else {
          expect(h.notifications.scheduled, contains(original.id));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  group('transaction-scoped postpone Undo', () {
    late OfflineManagementHarness h;
    setUp(() async {
      h = OfflineManagementHarness();
      await h.create();
    });
    tearDown(() async => h.dispose());

    Future<Reminder> seed({
      bool recurring = false,
      bool overdue = false,
    }) async {
      final due = DateTime.now().add(Duration(minutes: overdue ? -5 : 30));
      final row = Reminder(
        id: 'fixture',
        taskTitle: 'Test',
        quadrantLevel: 2,
        triggerTime: due,
        eventTime: due.add(const Duration(minutes: 20)),
        timeOrigin: ReminderTimeOrigin.aiSuggested,
        isRecurring: recurring,
        recurrenceRule: recurring ? 'daily' : 'none',
        detailsJson: const TaskDetails(
          data: {'reminder_lead_minutes': 20},
        ).encode(),
      );
      await h.seed(row);
      return h.row(row.id);
    }

    Future<ReminderActionResult> postpone(Reminder row) {
      final now = DateTime.now();
      return h.notifier.postponeReminderForGeneration(
        row,
        now.add(const Duration(hours: 2)),
        h.database.captureGeneration(),
        now: now,
      );
    }

    test(
      'second postpone invalidates first receipt; undo restores snoozed anchors, origin and history',
      () async {
        final original = await seed(recurring: true, overdue: true);
        final first = await postpone(original);
        final snoozed = first.reminder!;
        expect(snoozed.recurrenceAnchorTime, original.triggerTime);
        expect(snoozed.snoozedAt, isNotNull);
        final now = DateTime.now();
        final second = await h.notifier.postponeReminderForGeneration(
          snoozed,
          snoozed.triggerTime!.add(const Duration(hours: 1)),
          h.database.captureGeneration(),
          now: now,
        );
        final twice = second.reminder!;
        expect(
          (await h.notifier.undoPostpone(first.postponeUndo!)).accepted,
          isFalse,
        );
        expect((await h.row(original.id)).toJson(), twice.toJson());
        final undo = await h.notifier.undoPostpone(second.postponeUndo!);
        final restored = snoozed.copyWith(
          noticeRevision: twice.noticeRevision + 1,
        );
        expect(undo.accepted, isTrue);
        expect((await h.row(original.id)).toJson(), restored.toJson());
        expect(
          (await h.notifier.undoPostpone(second.postponeUndo!)).accepted,
          isFalse,
        );
        expect(
          (await h.notifier.undoPostpone(first.postponeUndo!)).accepted,
          isFalse,
        );
        await h.close();
        await h.open();
        expect((await h.row(original.id)).toJson(), restored.toJson());
      },
    );

    test(
      'concurrent edit invalidates receipt and stale input cannot postpone',
      () async {
        final original = await seed();
        final first = await postpone(original);
        final snoozed = first.reminder!;
        final edited = await h.notifier.updateReminder(
          snoozed.copyWith(taskTitle: 'New title'),
          baseline: snoozed,
        );
        final latest = edited.reminder!;
        expect(
          (await h.notifier.undoPostpone(first.postponeUndo!)).accepted,
          isFalse,
        );
        expect((await postpone(snoozed)).accepted, isFalse);
        expect((await h.row(original.id)).toJson(), latest.toJson());
      },
    );

    test(
      'ordinary-date generic edit still rejects a past trigger; scoped receipt succeeds',
      () async {
        final now = DateTime.now();
        final due = now.subtract(const Duration(minutes: 5));
        await h.notifier.saveOrdinarySeries(
          Reminder(
            id: 'series',
            taskTitle: 'Test',
            quadrantLevel: 2,
            triggerTime: due,
            isRecurring: true,
            recurrenceRule: 'daily',
          ),
          h.database.captureGeneration(),
          now: due.subtract(const Duration(minutes: 1)),
        );
        final dates =
            (await h.rows()).where(OrdinarySeries.isOccurrence).toList()
              ..sort((a, b) => a.id.compareTo(b.id));
        final prior = dates.first;
        final result = await postpone(prior);
        final saved = result.reminder!;
        await expectLater(
          h.notifier.updateReminder(
            saved.copyWith(triggerTime: prior.triggerTime),
            baseline: saved,
          ),
          throwsStateError,
        );
        expect((await h.row(prior.id)).toJson(), saved.toJson());
        expect(
          (await h.notifier.undoPostpone(result.postponeUndo!)).accepted,
          isTrue,
        );
        expect(
          (await h.row(prior.id)).toJson(),
          prior.copyWith(noticeRevision: saved.noticeRevision + 1).toJson(),
        );
        expect((await h.row(dates[1].id)).toJson(), dates[1].toJson());
      },
    );

    test(
      'receipt from a closed data generation cannot mutate reopened data',
      () async {
        final original = await seed();
        final result = await postpone(original);
        final saved = result.reminder!;
        await h.close();
        await h.open();
        expect(
          (await h.notifier.undoPostpone(result.postponeUndo!)).accepted,
          isFalse,
        );
        expect((await h.row(original.id)).toJson(), saved.toJson());
      },
    );

    test(
      'native cancellation failure reports a saved Undo, not failed persistence',
      () async {
        final original = await seed(overdue: true);
        final result = await postpone(original);
        h.notifications.fail = true;
        final undo = await h.notifier.undoPostpone(result.postponeUndo!);
        expect(undo.accepted, isTrue);
        expect(undo.nativeSyncFailed, isTrue);
        expect(
          (await h.row(original.id)).toJson(),
          original
              .copyWith(noticeRevision: result.reminder!.noticeRevision + 1)
              .toJson(),
        );
      },
    );
  });
}
