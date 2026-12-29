import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Gives the workspace and secondary pages a responsive width and column count
/// while the window is maximized, resized, rotated, or restored.
class WorkspaceFrame extends StatelessWidget {
  const WorkspaceFrame({super.key, required this.child});

  final Widget child;

  static double widthFor(double availableWidth) {
    if (!availableWidth.isFinite || availableWidth <= 0) {
      return AppTheme.workspaceMaxWidth;
    }
    const compactWidth = AppTheme.workspaceMaxWidth;
    if (availableWidth <= compactWidth) return availableWidth;
    // Scale smoothly across 1440p, 1080p, 2K, and 4K monitors.
    return math.min(
      2180.0,
      compactWidth + (availableWidth - compactWidth) * .75,
    );
  }

  /// Responsive width for settings, detail readers/editors, and management pages.
  /// Keeps compact/standard windows at a comfortable 960px reading width while
  /// expanding smoothly on maximized desktop and large displays.
  static double pageWidthFor(
    double availableWidth, {
    double baseWidth = 960.0,
    double maxExpandedWidth = 1680.0,
  }) {
    if (!availableWidth.isFinite || availableWidth <= 0) return baseWidth;
    if (availableWidth <= baseWidth) return availableWidth;
    const expandThreshold = 1200.0;
    if (availableWidth <= expandThreshold) return baseWidth;
    return math.min(
      maxExpandedWidth,
      baseWidth + (availableWidth - expandThreshold) * 0.72,
    );
  }

  /// Horizontal inset between the Scaffold edge and the centered content frame.
  static double horizontalInsetOf(
    BuildContext context, {
    bool page = false,
    double pageBaseWidth = 960.0,
    double pageMaxWidth = 1680.0,
  }) {
    final media = MediaQuery.of(context);
    final available = math.max(0.0, media.size.width - media.padding.horizontal);
    final target = page
        ? pageWidthFor(
            available,
            baseWidth: pageBaseWidth,
            maxExpandedWidth: pageMaxWidth,
          )
        : widthFor(available);
    return math.max(0.0, (available - target) / 2);
  }

  /// Adaptive multi-column count for task card lists and search results.
  /// Collapses back to 1 column on restored/compact windows and phone portrait,
  /// expands to 2 columns on maximized laptops / short phone landscape, and
  /// expands to 3 columns on >= 1080p / 2K / 4K large monitors.
  static int taskColumnsFor(
    double contentWidth, {
    double viewportHeight = 900.0,
    double textScale = 1.0,
  }) {
    if (!contentWidth.isFinite || contentWidth <= 0) return 1;
    final safeScale = textScale.isFinite ? textScale : 1.0;
    final safeHeight = viewportHeight.isFinite ? viewportHeight : 900.0;
    final normalizedScale = safeScale.clamp(1.0, 1.6);
    final effectiveWidth = contentWidth / normalizedScale;
    if (safeHeight < 520.0 && effectiveWidth >= 700.0) {
      return 2;
    }
    if (effectiveWidth >= 1540.0) return 3;
    if (effectiveWidth >= 1080.0) return 2;
    return 1;
  }

  static double widthLimitOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WorkspaceWidth>()?.value ??
      AppTheme.workspaceMaxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = widthFor(constraints.maxWidth);
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: _WorkspaceWidth(value: width, child: child),
      );
    },
  );
}

/// Centers secondary page content and bottom bars along [WorkspaceFrame.pageWidthFor].
class WorkspacePageFrame extends StatelessWidget {
  const WorkspacePageFrame({
    super.key,
    required this.child,
    this.baseWidth = 960.0,
    this.maxExpandedWidth = 1680.0,
    this.alignment = Alignment.topCenter,
    this.heightFactor,
  });

  final Widget child;
  final double baseWidth;
  final double maxExpandedWidth;
  final AlignmentGeometry alignment;
  final double? heightFactor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = WorkspaceFrame.pageWidthFor(
        constraints.maxWidth,
        baseWidth: baseWidth,
        maxExpandedWidth: maxExpandedWidth,
      );
      return Align(
        alignment: alignment,
        heightFactor: heightFactor,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: child,
        ),
      );
    },
  );
}

class _WorkspaceWidth extends InheritedWidget {
  const _WorkspaceWidth({required this.value, required super.child});

  final double value;

  @override
  bool updateShouldNotify(_WorkspaceWidth oldWidget) =>
      value != oldWidget.value;
}
