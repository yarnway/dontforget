import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Keep every status visible when there is room. In a short viewport leave
/// space for tasks and reveal the selected status in the horizontal strip.
class TaskFilterBar extends StatelessWidget {
  const TaskFilterBar({
    super.key,
    required this.filters,
    required this.singleRow,
  });

  final List<TaskFilterChip> filters;
  final bool singleRow;

  @override
  Widget build(BuildContext context) {
    if (!singleRow) {
      return Wrap(spacing: 6, runSpacing: 2, children: filters);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      primary: false,
      child: Row(spacing: 6, children: filters),
    );
  }
}

class TaskFilterChip extends StatefulWidget {
  const TaskFilterChip({
    required super.key,
    required this.label,
    required this.selected,
    required this.onSelect,
    this.count,
    this.attention = false,
    this.tooltip,
  });

  final String label;
  final int? count;
  final bool selected;
  final bool attention;
  final VoidCallback onSelect;
  final String? tooltip;

  @override
  State<TaskFilterChip> createState() => _TaskFilterChipState();
}

class _TaskFilterChipState extends State<TaskFilterChip> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _revealSelection();
  }

  @override
  void didUpdateWidget(TaskFilterChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) {
      _revealSelection();
    }
  }

  void _revealSelection() {
    if (!widget.selected) return;
    final scroll = Scrollable.maybeOf(context, axis: Axis.horizontal);
    if (scroll == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.selected || !scroll.mounted) return;
      final renderObject = context.findRenderObject();
      if (renderObject == null ||
          !renderObject.attached ||
          !scroll.position.hasContentDimensions) {
        return;
      }
      scroll.position.ensureVisible(renderObject, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = widget.selected;
    final alert = widget.attention && !active;
    final ink = active
        ? colors.onPrimary
        : alert
        ? colors.error
        : colors.onSurface;
    return ChoiceChip(
      selected: active,
      showCheckmark: false,
      tooltip: widget.tooltip,
      onSelected: (_) => widget.onSelect(),
      selectedColor: colors.primary,
      backgroundColor: colors.surfaceContainerLow,
      visualDensity: const VisualDensity(horizontal: -2, vertical: -1),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      labelPadding: EdgeInsets.zero,
      side: BorderSide(
        color: active
            ? colors.primary
            : alert
            ? colors.error.withValues(alpha: .42)
            : colors.outlineVariant.withValues(alpha: .54),
      ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              widget.label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: 13,
                color: ink,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (widget.count != null) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: active
                    ? colors.onPrimary.withValues(alpha: .16)
                    : alert
                    ? colors.errorContainer
                    : colors.surfaceContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '${widget.count}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: active
                      ? colors.onPrimary
                      : alert
                      ? colors.onErrorContainer
                      : colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabularFigures,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
