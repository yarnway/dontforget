import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/routine_policy_strings.dart';
import '../../models/reminder.dart';
import '../formatters/local_date_time.dart';
import '../screens/task_detail_screen.dart';
import '../theme/app_theme.dart';
import 'planning_panel.dart';

/// Opens a concise modal overview of a folded recurring series, letting the
/// user inspect upcoming sessions, open any single occurrence, or jump straight
/// into [PlanningPanel] to edit the entire recurring rule.
Future<void> showRecurringSeriesGlanceSheet({
  required BuildContext context,
  required String planId,
  required List<Reminder> occurrences,
  required ValueChanged<String> onPlayMedia,
}) {
  if (occurrences.isEmpty) return Future<void>.value();
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _RecurringSeriesGlanceDialog(
      planId: planId,
      occurrences: occurrences,
      onPlayMedia: onPlayMedia,
    ),
  );
}

class _RecurringSeriesGlanceDialog extends StatelessWidget {
  const _RecurringSeriesGlanceDialog({
    required this.planId,
    required this.occurrences,
    required this.onPlayMedia,
  });

  static const int _previewLimit = 8;

  final String planId;
  final List<Reminder> occurrences;
  final ValueChanged<String> onPlayMedia;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lead = occurrences.first;
    final preview = occurrences.take(_previewLimit).toList(growable: false);
    final extraCount = occurrences.length - preview.length;
    final recurrenceLabel =
        lead.recurrenceDescription ?? loc.get('recurrencePeriodic');
    final project = lead.details.project.trim();

    return Dialog(
      key: const ValueKey('recurring-series-glance-dialog'),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.event_repeat_rounded,
                    size: 20,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      lead.taskTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Chip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              avatar: Icon(
                                Icons.autorenew_rounded,
                                size: 14,
                                color: colors.primary,
                              ),
                              label: Text(recurrenceLabel),
                            ),
                            Chip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              label: Text(
                                loc
                                    .get('seriesUpcomingTotal')
                                    .replaceAll(
                                      '{count}',
                                      '${occurrences.length}',
                                    ),
                                style: const TextStyle(
                                  fontFeatures: AppTheme.tabularFigures,
                                ),
                              ),
                            ),
                            if (project.isNotEmpty)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                avatar: const Icon(
                                  Icons.folder_outlined,
                                  size: 14,
                                ),
                                label: Text(project),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          loc.get('seriesTapSessionHint'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (var index = 0; index < preview.length; index++) ...[
                    if (index > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: colors.outlineVariant.withValues(alpha: 0.35),
                      ),
                    Builder(
                      builder: (context) {
                        final occ = preview[index];
                        final primaryTime = occ.eventTime ?? occ.triggerTime;
                        final showReminderLine =
                            occ.triggerTime != null &&
                            occ.eventTime != null &&
                            occ.triggerTime != occ.eventTime;
                        final steps = occ.details.checklist;
                        final doneSteps = steps.where((s) => s.done).length;
                        return ListTile(
                          key: ValueKey('series-glance-item-$index'),
                          dense: true,
                          leading: CircleAvatar(
                            radius: 13,
                            backgroundColor: index == 0
                                ? colors.primaryContainer
                                : colors.surfaceContainerHighest,
                            child: Text(
                              '${index + 1}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTheme.tabularFigures,
                                color: index == 0
                                    ? colors.onPrimaryContainer
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          title: Text(
                            primaryTime == null
                                ? loc.get('notSet')
                                : formatLocalDateTime(primaryTime),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: index == 0
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                          subtitle: showReminderLine || steps.isNotEmpty
                              ? Text(
                                  [
                                    if (showReminderLine)
                                      '${loc.get('reminderTimeShort')}: ${formatLocalDateTime(occ.triggerTime!)}',
                                    if (steps.isNotEmpty)
                                      '${loc.get('taskChecklist')} $doneSteps/${steps.length}',
                                  ].join(' · '),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontFeatures: AppTheme.tabularFigures,
                                  ),
                                )
                              : null,
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                          ),
                          onTap: () {
                            final nav = Navigator.of(context);
                            nav.pop();
                            nav.push(
                              MaterialPageRoute<void>(
                                builder: (_) => TaskDetailScreen(
                                  task: occ,
                                  onPlayMedia: occ.recordId == null
                                      ? null
                                      : () => onPlayMedia(occ.recordId!),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                  if (extraCount > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      child: Text(
                        loc
                            .get('seriesMoreBeyondPreview')
                            .replaceAll('{count}', '$extraCount'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('series-glance-close'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(loc.get('close')),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('series-glance-manage-plan'),
                    icon: const Icon(Icons.event_repeat, size: 16),
                    label: Text(routineText(context, 'manageCapturedPlan')),
                    onPressed: () {
                      final nav = Navigator.of(context);
                      nav.pop();
                      nav.push(
                        MaterialPageRoute<void>(
                          builder: (routeContext) => Scaffold(
                            appBar: AppBar(
                              title: Text(
                                routineText(routeContext, 'manageCapturedPlan'),
                              ),
                            ),
                            body: PlanningPanel(
                              initialOrdinaryId: planId,
                              onClose: () => Navigator.pop(routeContext),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
