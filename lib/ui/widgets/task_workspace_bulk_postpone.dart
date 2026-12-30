import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/reminder.dart';
import '../../services/quick_reminder_parser.dart';
import '../formatters/local_date_time.dart';
import '../theme/app_theme.dart';

/// Pure eligibility filters and responsive preset picker for bulk postponing
/// overdue ordinary reminders.
abstract final class WorkspaceBulkPostpone {
  static bool isEligibleOverdue(Reminder row, DateTime now) =>
      !row.isCompleted &&
      !row.details.paused &&
      row.triggerTime != null &&
      row.triggerTime!.isBefore(now) &&
      row.details.kind != 'medication' &&
      !(row.details.kind == 'departure' && row.details.planId != null);

  static List<Reminder> eligibleInList(Iterable<Reminder> items, DateTime now) =>
      [
        for (final row in items)
          if (isEligibleOverdue(row, now)) row,
      ];

  static List<Reminder> eligibleInSection(
    List<Object> rows,
    String sectionKey,
    DateTime now,
  ) {
    final result = <Reminder>[];
    var inSection = false;
    for (final row in rows) {
      if (row is ({String key, int count})) {
        if (row.key == sectionKey) {
          inSection = true;
          continue;
        }
        if (inSection) break;
      } else if (inSection && row is Reminder) {
        if (isEligibleOverdue(row, now)) result.add(row);
      }
    }
    return result;
  }

  static Future<String?> showPresetDialog(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final previewNow = DateTime.now();
    final options = <(String key, String labelKey, IconData icon, DateTime? at)>[
      (
        'in30m',
        'quickIn30m',
        Icons.timelapse_rounded,
        previewNow.add(const Duration(minutes: 30)),
      ),
      (
        'in1h',
        'quickIn1h',
        Icons.hourglass_bottom_rounded,
        previewNow.add(const Duration(hours: 1)),
      ),
      (
        'evening',
        'quickEvening',
        Icons.nightlight_outlined,
        QuickReminderParser.tonight(previewNow),
      ),
      (
        'morning',
        'quickMorning',
        Icons.wb_sunny_outlined,
        QuickReminderParser.tomorrowMorning(previewNow),
      ),
      (
        'nextMonday',
        'quickNextMonday',
        Icons.date_range_outlined,
        QuickReminderParser.nextMondayMorning(previewNow),
      ),
      ('custom', 'quickChoose', Icons.edit_calendar_outlined, null),
    ];
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        key: const ValueKey('overdue-bulk-postpone-dialog'),
        title: Text(l10n.get('bulkPostpone')),
        children: [
          for (final opt in options)
            SimpleDialogOption(
              key: ValueKey('bulk-postpone-${opt.$1}'),
              onPressed: () => Navigator.pop(dialogContext, opt.$1),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(opt.$3, size: 18, color: colors.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 2,
                        children: [
                          Text(l10n.get(opt.$2)),
                          if (opt.$4 != null)
                            Text(
                              formatLocalDateTime(opt.$4!),
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static Future<DateTime?> pickCustomTime(BuildContext context) async {
    final now = DateTime.now();
    final initial = QuickReminderParser.tomorrowMorning(now);
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (!context.mounted || pickedDate == null) return null;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!context.mounted || pickedTime == null) return null;
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
  }

  static DateTime? resolvePreset(String choice, DateTime now) => switch (choice) {
    'in30m' => now.add(const Duration(minutes: 30)),
    'in1h' => now.add(const Duration(hours: 1)),
    'evening' => QuickReminderParser.tonight(now),
    'morning' => QuickReminderParser.tomorrowMorning(now),
    'nextMonday' => QuickReminderParser.nextMondayMorning(now),
    _ => null,
  };
}
