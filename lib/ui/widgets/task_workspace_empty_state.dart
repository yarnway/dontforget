import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/shortcuts_strings.dart';
import '../theme/app_theme.dart';

/// Calm empty-state view for workspace tabs with optional one-tap smart syntax
/// starter chips that insert templates into the capture composer.
class TaskWorkspaceEmptyState extends StatelessWidget {
  const TaskWorkspaceEmptyState({
    super.key,
    required this.view,
    required this.hasAnyTasks,
    required this.shortViewport,
    required this.onFocusCapture,
    required this.onInsertSnippet,
    required this.onSelectAll,
  });

  final String view;
  final bool hasAnyTasks;
  final bool shortViewport;
  final VoidCallback onFocusCapture;
  final ValueChanged<String> onInsertSnippet;
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final lang = loc.locale.languageCode;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.08),
                ),
              ),
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.64),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.16),
                  ),
                ),
                child: Icon(
                  view == 'today'
                      ? Icons.wb_sunny_outlined
                      : view == 'missed'
                      ? Icons.notifications_none_rounded
                      : view == 'completed'
                      ? Icons.task_alt_rounded
                      : view == 'all'
                      ? Icons.checklist_rounded
                      : Icons.event_available_outlined,
                  size: 28,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              loc.get(
                view == 'today'
                    ? 'emptyTodayTitle'
                    : view == 'missed'
                    ? 'emptyMissedTitle'
                    : view == 'completed'
                    ? 'emptyCompletedTitle'
                    : view == 'all'
                    ? 'emptyAllTitle'
                    : 'emptyFutureTitle',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                loc.get(
                  view == 'today'
                      ? 'todayEmpty'
                      : view == 'missed'
                      ? 'emptyMissed'
                      : view == 'completed'
                      ? 'completedEmpty'
                      : view == 'all'
                      ? 'allTasksEmpty'
                      : 'futureEmpty',
                ),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('workspace-empty-add'),
                  onPressed: onFocusCapture,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(loc.get('addFirstTask')),
                ),
                if (view != 'all' && hasAnyTasks)
                  TextButton(
                    onPressed: onSelectAll,
                    child: Text(loc.get('viewAll')),
                  ),
              ],
            ),
            if (!shortViewport &&
                (view == 'today' || view == 'future' || view == 'all')) ...[
              const SizedBox(height: 18),
              Text(
                shortcutsText(lang, 'starterHint'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final entry in const [
                    (
                      id: 'workspace-starter-time',
                      icon: Icons.schedule_rounded,
                      labelKey: 'starterTimeLabel',
                      snippetKey: 'starterTimeSnippet',
                    ),
                    (
                      id: 'workspace-starter-project',
                      icon: Icons.tag_rounded,
                      labelKey: 'starterProjectLabel',
                      snippetKey: 'starterProjectSnippet',
                    ),
                    (
                      id: 'workspace-starter-priority',
                      icon: Icons.priority_high_rounded,
                      labelKey: 'starterPriorityLabel',
                      snippetKey: 'starterPrioritySnippet',
                    ),
                  ])
                    ActionChip(
                      key: ValueKey(entry.id),
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(entry.icon, size: 15, color: colors.primary),
                      label: Text(shortcutsText(lang, entry.labelKey)),
                      onPressed: () =>
                          onInsertSnippet(shortcutsText(lang, entry.snippetKey)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact daily completion progress strip shown above Today's task list.
class TodayProgressStrip extends StatelessWidget {
  const TodayProgressStrip({
    super.key,
    required this.completedToday,
    required this.totalToday,
    required this.onTapCompleted,
  });

  final int completedToday;
  final int totalToday;
  final VoidCallback onTapCompleted;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final progress = totalToday <= 0
        ? 0.0
        : (completedToday / totalToday).clamp(0.0, 1.0);
    final percent = (progress * 100).round();
    final label = loc
        .get('todayProgressLabel')
        .replaceAll('{done}', '$completedToday')
        .replaceAll('{total}', '$totalToday');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: const ValueKey('today-progress-strip'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTapCompleted,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.42),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.task_alt_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$percent%',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3.5,
                    backgroundColor: colors.surfaceContainerHighest,
                    color: colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
