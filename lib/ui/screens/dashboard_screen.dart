import '../widgets/workspace_tool_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../models/reminder.dart';
import '../../models/review_report.dart';
import '../../models/settings.dart';
import '../../models/task_statistics.dart';
import '../../providers/providers.dart';
import '../../providers/task_statistics_provider.dart';
import '../../services/recovery/runtime_gate.dart';
import '../theme/app_theme.dart';
import '../widgets/inline_feedback.dart';
import '../widgets/workspace_frame.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({
    super.key,
    this.embedded = false,
    this.onClose,
    this.onBusyChanged,
  });
  final bool embedded;
  final VoidCallback? onClose;
  final ValueChanged<bool>? onBusyChanged;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  late final RuntimeRecoveryGate _runtime;
  late final RuntimeRecoveryToken? _birth;
  bool _isLoadingReport = false;
  bool _copying = false;
  bool _reportFailed = false;
  ReviewReport? _report;
  List<Reminder>? _reportTasks;
  AppSettings? _reportSettings;

  @override
  void initState() {
    super.initState();
    _runtime = ref.read(runtimeRecoveryGateProvider);
    _birth = _runtime.paused ? null : _runtime.capture();
  }

  bool get _isCurrent => mounted && _runtime.isCurrent(_birth);

  Future<void> _generateReport() async {
    if (!_isCurrent || _isLoadingReport) return;
    final tasks = ref.read(workspaceRemindersProvider);
    final settings = ref.read(settingsProvider);
    if (tasks.isEmpty) return;
    setState(() {
      _isLoadingReport = true;
      _reportFailed = false;
    });
    widget.onBusyChanged?.call(true);
    try {
      final report = await ref
          .read(llmServiceProvider)
          .generateReview(tasks, settings, language: settings.language);
      if (!_isCurrent) return;
      if (report.content.trim().isEmpty) {
        throw const FormatException('Empty report');
      }
      setState(() {
        _report = report;
        _reportTasks = tasks;
        _reportSettings = settings;
      });
    } catch (_) {
      if (_isCurrent) setState(() => _reportFailed = true);
    } finally {
      if (_isCurrent) {
        setState(() => _isLoadingReport = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  Future<void> _copyReport() async {
    if (!_isCurrent || _copying || _report == null) return;
    final l10n = AppLocalizations.of(context);
    final source = _report!.source == ReviewReportSource.model
        ? 'reviewSourceModel'
        : 'reviewSourceLocal';
    final text = '${l10n.get(source)}\n\n${_report!.content}';
    setState(() => _copying = true);
    var message = l10n.get('reportCopied');
    var copiedOk = true;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      copiedOk = false;
      message = l10n.get('reportCopyFailed');
    }
    if (!mounted || !_isCurrent) return;
    setState(() => _copying = false);
    InlineFeedback.of(context).showSnackBar(
      SnackBar(content: Text(message)),
      tone: copiedOk ? FeedbackTone.success : FeedbackTone.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final stats = ref.watch(taskStatisticsProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final barDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);

    final body = SafeArea(
      child: WorkspacePageFrame(
        baseWidth: 1120,
        maxExpandedWidth: 1760,
        child: SingleChildScrollView(
          key: const PageStorageKey('dashboard-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.get('dashboardOverview'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.get('dashboardScope'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              if (stats.total == 0)
                _section(
                  context,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Column(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer.withValues(
                              alpha: 0.7,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.bar_chart_rounded,
                            size: 32,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.get('noTasksYet'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                LayoutBuilder(
                  builder: (context, constraints) {
                    final scale =
                        MediaQuery.textScalerOf(context).scale(14) / 14;
                    final columns =
                        constraints.maxWidth >= 540 * scale.clamp(1, 2) ? 3 : 1;
                    final width =
                        (constraints.maxWidth - 12 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _stat(
                          context,
                          l10n.get('total'),
                          stats.total,
                          Icons.checklist_rounded,
                          width,
                          badgeBackground: colors.primaryContainer,
                          badgeForeground: colors.onPrimaryContainer,
                        ),
                        _stat(
                          context,
                          l10n.get('completed'),
                          stats.completed,
                          Icons.task_alt_rounded,
                          width,
                          badgeBackground: colors.secondaryContainer,
                          badgeForeground: colors.onSecondaryContainer,
                        ),
                        _stat(
                          context,
                          l10n.get('pending'),
                          stats.pending,
                          Icons.schedule_rounded,
                          width,
                          badgeBackground: colors.tertiaryContainer,
                          badgeForeground: colors.onTertiaryContainer,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                _section(
                  context,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            l10n.get('dashboardCompletion'),
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(
                            '${stats.completionPercent}%',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: stats.completionFraction),
                        duration: barDuration,
                        curve: Curves.easeOutCubic,
                        builder: (context, value, _) => LinearProgressIndicator(
                          value: value,
                          minHeight: 8,
                          borderRadius: BorderRadius.circular(8),
                          semanticsLabel: l10n.get('dashboardCompletion'),
                          semanticsValue: '${stats.completionPercent}%',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _executionPulseSection(context, stats, l10n),
                const SizedBox(height: 20),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final categories = _categories(
                      context,
                      stats,
                      l10n,
                      barDuration,
                    );
                    final review = Consumer(
                      builder: (context, ref, _) {
                        final tasks = ref.watch(workspaceRemindersProvider);
                        final settings = ref.watch(settingsProvider);
                        final stale =
                            _report != null &&
                            (!identical(_reportTasks, tasks) ||
                                !identical(_reportSettings, settings));
                        return _review(context, l10n, settings, stale);
                      },
                    );
                    final scale =
                        MediaQuery.textScalerOf(context).scale(14) / 14;
                    if (constraints.maxWidth >= 860 && scale <= 1.3) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: categories),
                          const SizedBox(width: 20),
                          Expanded(flex: 7, child: review),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        categories,
                        const SizedBox(height: 20),
                        review,
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (widget.embedded) {
      return WorkspaceToolFrame(
        title: l10n.get('dashboardTitle'),
        icon: Icons.bar_chart_rounded,
        embedded: true,
        onClose: widget.onClose,
        canClose: !_isLoadingReport,
        body: body,
      );
    }
    final pageInset = WorkspaceFrame.horizontalInsetOf(
      context,
      page: true,
      pageBaseWidth: 1120,
      pageMaxWidth: 1760,
    );
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: canPop ? 56 + pageInset : null,
        leading: canPop
            ? Padding(
                padding: EdgeInsetsDirectional.only(start: pageInset),
                child: const BackButton(),
              )
            : null,
        titleSpacing: canPop ? null : NavigationToolbar.kMiddleSpacing + pageInset,
        title: Text(l10n.get('dashboardTitle')),
      ),
      body: body,
    );
  }

  void _drillDownToSearch(
    BuildContext context, {
    String query = '',
    String? filterName,
  }) {
    final searchCmd = ref.read(workspaceToolsCommandProvider).searchWithQuery;
    if (searchCmd == null) return;
    if (widget.embedded) {
      searchCmd(query, filterName: filterName);
      return;
    }
    final navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        searchCmd(query, filterName: filterName);
      });
    }
  }

  Widget _executionPulseSection(
    BuildContext context,
    TaskStatistics stats,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canDrillDown =
        ref.read(workspaceToolsCommandProvider).searchWithQuery != null &&
        (widget.embedded || (Navigator.maybeOf(context)?.canPop() ?? false));

    Widget pulsePill({
      required Key key,
      required IconData icon,
      required String label,
      required int count,
      required Color accent,
      VoidCallback? onTap,
    }) {
      final isDark = theme.brightness == Brightness.dark;
      final content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.15 : 0.09),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.26)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '$label · $count',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
      if (onTap == null) {
        return KeyedSubtree(key: key, child: content);
      }
      return Semantics(
        key: key,
        button: true,
        label: '$label · $count',
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: content,
          ),
        ),
      );
    }

    Widget facetChip({
      required Key key,
      required String prefix,
      required String label,
      required int count,
      required IconData icon,
      required String tooltip,
      VoidCallback? onTap,
    }) {
      final text = '$prefix$label · $count';
      if (onTap == null) {
        return Chip(
          key: key,
          avatar: Icon(icon, size: 15, color: colors.primary),
          label: Text(
            text,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        );
      }
      return Tooltip(
        message: tooltip,
        child: ActionChip(
          key: key,
          avatar: Icon(icon, size: 15, color: colors.primary),
          label: Text(
            text,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          onPressed: onTap,
        ),
      );
    }

    return _section(
      context,
      child: Column(
        key: const ValueKey('dashboard-execution-pulse'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.get('dashboardExecutionPulse'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              pulsePill(
                key: const ValueKey('dashboard-pulse-overdue'),
                icon: Icons.schedule_rounded,
                label: l10n.get('dashboardOverdueCount'),
                count: stats.overdue,
                accent: stats.overdue > 0
                    ? colors.error
                    : colors.onSurfaceVariant,
                onTap: canDrillDown && stats.overdue > 0
                    ? () => _drillDownToSearch(context, filterName: 'overdue')
                    : null,
              ),
              pulsePill(
                key: const ValueKey('dashboard-pulse-today'),
                icon: Icons.wb_sunny_outlined,
                label: l10n.get('dashboardDueTodayCount'),
                count: stats.dueToday,
                accent: colors.primary,
                onTap: canDrillDown && stats.dueToday > 0
                    ? () => _drillDownToSearch(context, filterName: 'today')
                    : null,
              ),
              pulsePill(
                key: const ValueKey('dashboard-pulse-unscheduled'),
                icon: Icons.notes_outlined,
                label: l10n.get('dashboardUnscheduledCount'),
                count: stats.unscheduledPending,
                accent: colors.tertiary,
                onTap: canDrillDown && stats.unscheduledPending > 0
                    ? () => _drillDownToSearch(context, filterName: 'pending')
                    : null,
              ),
            ],
          ),
          if (stats.topProjects.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              l10n.get('dashboardTopProjects'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in stats.topProjects)
                  facetChip(
                    key: ValueKey('dashboard-project-${entry.label}'),
                    prefix: '@',
                    label: entry.label,
                    count: entry.count,
                    icon: Icons.folder_outlined,
                    tooltip: l10n
                        .get('filterByProjectHint')
                        .replaceAll('{project}', entry.label),
                    onTap: canDrillDown
                        ? () => _drillDownToSearch(
                            context,
                            query: '@${entry.label}',
                          )
                        : null,
                  ),
              ],
            ),
          ],
          if (stats.topTags.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              l10n.get('dashboardTopTags'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in stats.topTags)
                  facetChip(
                    key: ValueKey('dashboard-tag-${entry.label}'),
                    prefix: '#',
                    label: entry.label,
                    count: entry.count,
                    icon: Icons.tag,
                    tooltip: l10n
                        .get('filterByTagHint')
                        .replaceAll('{tag}', entry.label),
                    onTap: canDrillDown
                        ? () =>
                              _drillDownToSearch(context, query: '#${entry.label}')
                        : null,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _section(BuildContext context, {required Widget child}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }

  Widget _stat(
    BuildContext context,
    String label,
    int value,
    IconData icon,
    double width, {
    required Color badgeBackground,
    required Color badgeForeground,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      width: width,
      child: MergeSemantics(
        child: _section(
          context,
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: badgeBackground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: badgeForeground, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$value',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categories(
    BuildContext context,
    TaskStatistics stats,
    AppLocalizations l10n,
    Duration barDuration,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brightness = theme.brightness;
    return _section(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.get('quadrantDist'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          for (var i = 0; i < 4; i++) ...[
            const SizedBox(height: 18),
            Builder(
              builder: (context) {
                final level = i + 1;
                final barColor = AppTheme.quadrantColor(brightness, level);
                final count = stats.categories[i];
                final fraction = count / stats.total;
                final percent = (fraction * 100).round();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          AppTheme.quadrantIcon(level),
                          size: 18,
                          color: barColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.get('cat$level'),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '$count',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$percent%',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: fraction),
                      duration: barDuration,
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => LinearProgressIndicator(
                        key: ValueKey('dashboard-cat-bar-$level'),
                        value: value,
                        minHeight: 7,
                        color: barColor,
                        backgroundColor: barColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        semanticsLabel: l10n.get('cat$level'),
                        semanticsValue: '$percent%',
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _review(
    BuildContext context,
    AppLocalizations l10n,
    AppSettings settings,
    bool stale,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasModel = settings.primaryModelSettings.apiKey.trim().isNotEmpty;
    final report = _report;
    final sourceLabel = report?.source == ReviewReportSource.model
        ? 'reviewSourceModel'
        : 'reviewSourceLocal';
    return _section(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.get('reviewTitle'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.get('aiReviewSubtitle'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          if (report != null) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.get(sourceLabel),
                  key: const ValueKey('review-source'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (report.source == ReviewReportSource.localAfterFailure)
              _notice(context, l10n.get('reviewModelUnavailable'), error: true)
            else if (report.source == ReviewReportSource.local)
              _notice(context, l10n.get('reviewLocalExplanation')),
            if (stale) _notice(context, l10n.get('reviewStale')),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.65),
                ),
              ),
              child: SelectableText(
                report.content,
                key: const ValueKey('review-content'),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
              ),
            ),
            const SizedBox(height: 16),
          ] else if (!hasModel)
            _notice(context, l10n.get('reviewLocalExplanation')),
          if (_reportFailed)
            _notice(context, l10n.get('reviewGenerationFailed'), error: true),
          if (_isLoadingReport)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  if (MediaQuery.disableAnimationsOf(context))
                    const Icon(Icons.hourglass_empty_rounded, size: 20)
                  else
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(l10n.get('generatingAiReview'))),
                ],
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('review-generate'),
                onPressed: _isLoadingReport ? null : _generateReport,
                icon: Icon(
                  report == null
                      ? Icons.auto_awesome_outlined
                      : Icons.refresh_rounded,
                  size: 18,
                ),
                label: Text(
                  l10n.get(
                    _reportFailed ||
                            report?.source ==
                                ReviewReportSource.localAfterFailure
                        ? 'reviewRetry'
                        : report != null
                        ? 'regenerateAiReview'
                        : hasModel
                        ? 'generateAiReview'
                        : 'reviewGenerateLocal',
                  ),
                ),
              ),
              if (report != null)
                OutlinedButton.icon(
                  key: const ValueKey('review-copy'),
                  onPressed: _copying ? null : _copyReport,
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: Text(l10n.get('copyReport')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _notice(BuildContext context, String text, {bool error = false}) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: error ? colors.error : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
