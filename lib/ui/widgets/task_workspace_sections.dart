import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/reminder.dart';
import '../theme/app_theme.dart';
import 'task_workspace_bulk_postpone.dart';

/// Compact single-row filter strip shown in `future` and `all` views when
/// recurring series occurrences can be folded or active `@project` groups exist.
class WorkspaceSeriesFilterBar extends StatelessWidget {
  const WorkspaceSeriesFilterBar({
    super.key,
    required this.collapsibleCount,
    required this.collapseRecurringSeries,
    required this.onToggleCollapseRecurring,
    required this.projects,
    required this.selectedProject,
    required this.onSelectProject,
  });

  final int collapsibleCount;
  final bool collapseRecurringSeries;
  final VoidCallback onToggleCollapseRecurring;
  final List<({String name, int count})> projects;
  final String? selectedProject;
  final ValueChanged<String?> onSelectProject;

  @override
  Widget build(BuildContext context) {
    final showCollapse = collapsibleCount > 0 || collapseRecurringSeries;
    final showProjects = projects.isNotEmpty;
    if (!showCollapse && !showProjects) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final collapseLabel = collapseRecurringSeries && collapsibleCount > 0
        ? loc
              .get('expandRecurringSeriesCount')
              .replaceAll('{count}', '$collapsibleCount')
        : collapsibleCount > 0
        ? loc
              .get('collapseRecurringSeriesCount')
              .replaceAll('{count}', '$collapsibleCount')
        : loc.get('collapseRecurringSeries');

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (showCollapse)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: FilterChip(
                  key: const ValueKey('workspace-toggle-collapse-series'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  showCheckmark: false,
                  selected: collapseRecurringSeries,
                  avatar: Icon(
                    collapseRecurringSeries
                        ? Icons.unfold_more_rounded
                        : Icons.compress_rounded,
                    size: 15,
                    color: collapseRecurringSeries
                        ? colors.onSecondaryContainer
                        : colors.primary,
                  ),
                  label: Text(
                    collapseLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontFeatures: AppTheme.tabularFigures,
                    ),
                  ),
                  onSelected: (_) => onToggleCollapseRecurring(),
                ),
              ),
            if (showProjects) ...[
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  key: const ValueKey('workspace-project-filter-all'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  showCheckmark: false,
                  selected: selectedProject == null,
                  label: Text(
                    loc.get('allProjectsFilter'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onSelected: (_) => onSelectProject(null),
                ),
              ),
              for (final project in projects)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    key: ValueKey('workspace-project-filter-${project.name}'),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    showCheckmark: false,
                    selected: selectedProject == project.name,
                    avatar: Icon(
                      Icons.folder_outlined,
                      size: 14,
                      color: selectedProject == project.name
                          ? colors.onSecondaryContainer
                          : colors.primary,
                    ),
                    label: Text(
                      '${project.name} · ${project.count}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                    onSelected: (_) => onSelectProject(
                      selectedProject == project.name ? null : project.name,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Section divider header for grouped workspace views (`today` / `future`).
class WorkspaceSectionHeader extends StatelessWidget {
  const WorkspaceSectionHeader({
    super.key,
    required this.sectionKey,
    required this.count,
    required this.contentWidth,
    required this.rows,
    required this.now,
    required this.bulkPostponing,
    required this.onBulkPostpone,
    this.onOpenLearning,
  });

  final String sectionKey;
  final int count;
  final double contentWidth;
  final List<Object> rows;
  final DateTime now;
  final bool bulkPostponing;
  final ValueChanged<List<Reminder>> onBulkPostpone;
  final VoidCallback? onOpenLearning;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    if (sectionKey == 'todayReview' && onOpenLearning != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onOpenLearning,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                Icon(
                  Icons.auto_stories_outlined,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.get('learningQueueTitle'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.primary,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final (icon, accent) = switch (sectionKey) {
      'todayUrgent' => (Icons.notifications_active_outlined, colors.error),
      'todayPinned' => (Icons.push_pin_outlined, colors.primary),
      'todayOverdue' => (Icons.schedule_rounded, colors.error),
      'captureInbox' => (Icons.inbox_outlined, colors.tertiary),
      'futureTomorrow' => (Icons.wb_sunny_outlined, colors.primary),
      'futureThisWeek' => (Icons.date_range_outlined, colors.primary),
      'futureLater' => (Icons.event_note_outlined, colors.onSurfaceVariant),
      _ => (Icons.today_outlined, colors.primary),
    };
    final supportsBulkPostpone =
        sectionKey == 'todayOverdue' ||
        sectionKey == 'todayUrgent' ||
        sectionKey == 'todayPinned';
    final eligibleOverdue = supportsBulkPostpone && !bulkPostponing
        ? WorkspaceBulkPostpone.eligibleInSection(rows, sectionKey, now)
        : const <Reminder>[];
    final showBulkPostpone = eligibleOverdue.length >= 2;
    final bulkButtonKey = switch (sectionKey) {
      'todayUrgent' => const ValueKey('urgent-bulk-postpone'),
      'todayPinned' => const ValueKey('pinned-bulk-postpone'),
      _ => const ValueKey('overdue-bulk-postpone'),
    };
    final headerTitle = Row(
      mainAxisSize: showBulkPostpone ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 14, color: accent),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: contentWidth * .55),
          child: Text(
            loc.get(sectionKey),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 1.5),
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTheme.tabularFigures,
            ),
          ),
        ),
        if (!showBulkPostpone) ...[
          const SizedBox(width: 10),
          Expanded(
            child: Divider(
              height: 1,
              thickness: 0.75,
              color: colors.outlineVariant.withValues(alpha: 0.36),
            ),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: showBulkPostpone
          ? SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  headerTitle,
                  TextButton.icon(
                    key: bulkButtonKey,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => onBulkPostpone(eligibleOverdue),
                    icon: const Icon(Icons.snooze_outlined, size: 16),
                    label: Text(loc.get('bulkPostpone')),
                  ),
                ],
              ),
            )
          : headerTitle,
    );
  }
}
