import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/notification_permission_prompt_strings.dart';
import '../../providers/providers.dart';
import '../../services/windows_toast.dart';
import 'inline_feedback.dart';

/// Non-blocking in-use prompt shown ONLY when system notifications are off
/// (or, when [showDeliveryTips] is true on reminder editors, when exact alarms
/// or alert/sound presentation can be improved).
class NotificationPermissionPromptBanner extends ConsumerWidget {
  const NotificationPermissionPromptBanner({
    super.key,
    this.compact = false,
    this.dismissible = true,
    this.showDeliveryTips = false,
  });

  final bool compact;
  final bool dismissible;
  final bool showDeliveryTips;

  void _showFeedback(
    BuildContext context,
    String message, {
    FeedbackTone tone = FeedbackTone.warning,
  }) {
    if (!context.mounted) return;
    final inline = InlineFeedback.maybeOf(context);
    if (inline != null) {
      inline.showSnackBar(SnackBar(content: Text(message)), tone: tone);
    } else {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _enableOneTap(BuildContext context, WidgetRef ref) async {
    final result = await ref
        .read(notificationPermissionPolicyProvider.notifier)
        .enableNotifications();
    if (!context.mounted) return;
    if (result.osBlocked && result.openedSystemSettings) {
      _showFeedback(
        context,
        notificationPromptText(context, 'feedbackSettingsOpened'),
        tone: FeedbackTone.info,
      );
    }
  }

  Future<void> _openSystemSettings(BuildContext context, WidgetRef ref) async {
    final opened = await ref
        .read(notificationPermissionPolicyProvider.notifier)
        .openSystemSettings();
    if (!context.mounted || opened) return;
    _showFeedback(
      context,
      notificationPromptText(context, 'feedbackSettingsFailed'),
      tone: FeedbackTone.warning,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = ref.watch(notificationPermissionPolicyProvider);
    if (!policy.loaded) return const SizedBox.shrink();

    final showCoreBlocked = dismissible
        ? policy.shouldShowInUseBanner
        : policy.needsPrompt;
    final showOptimization =
        !showCoreBlocked &&
        showDeliveryTips &&
        policy.needsDeliveryOptimization;

    if (!showCoreBlocked && !showOptimization) {
      return const SizedBox.shrink();
    }

    final systemSettings = ref.read(systemNotificationSettingsProvider);
    final platform = policy.osSnapshot?.platform ?? systemSettings.platform;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (showOptimization) {
      return _buildOptimizationCard(
        context,
        ref,
        policy: policy,
        systemSettings: systemSettings,
        theme: theme,
        colors: colors,
      );
    }

    final isWindowsSettingsOnly =
        platform == TargetPlatform.windows &&
        policy.osSnapshot?.canRequestNotifications != true;
    final showGuide = policy.showManualGuide;
    final accentColor = showGuide ? colors.error : colors.primary;

    return Padding(
      padding: compact
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Semantics(
        container: true,
        child: Container(
          key: const ValueKey('notification-permission-prompt'),
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
            12,
            compact ? 10 : 8,
            dismissible ? 4 : 12,
            10,
          ),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.36),
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      showGuide
                          ? Icons.notifications_off_outlined
                          : Icons.notifications_active_outlined,
                      size: 16,
                      color: accentColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      notificationPromptText(
                        context,
                        showGuide ? 'titleDenied' : 'titleNeedAllow',
                      ),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  if (policy.busy)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  if (dismissible)
                    IconButton(
                      key: const ValueKey('notification-prompt-dismiss'),
                      tooltip: notificationPromptText(context, 'dismissLater'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: policy.busy
                          ? null
                          : () => ref
                                .read(
                                  notificationPermissionPolicyProvider.notifier,
                                )
                                .dismissForSession(),
                    ),
                ],
              ),
              Padding(
                padding: EdgeInsets.only(
                  top: 4,
                  right: dismissible ? 8 : 0,
                  bottom: 8,
                ),
                child: Text(
                  notificationPromptText(
                    context,
                    !showGuide
                        ? 'bodyNeedAllow'
                        : isWindowsSettingsOnly
                        ? 'bodyDeniedWindows'
                        : 'bodyDeniedMobile',
                  ),
                  key: showGuide
                      ? const ValueKey('notification-denial-guide')
                      : null,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (showGuide)
                Padding(
                  padding: EdgeInsets.only(
                    right: dismissible ? 8 : 0,
                    bottom: 8,
                  ),
                  child: Container(
                    key: const ValueKey('notification-platform-steps'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.errorContainer.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      notificationPromptText(
                        context,
                        notificationPlatformGuideKey(
                          platform,
                          windowsSetting: policy.windowsToastSetting,
                        ),
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(right: dismissible ? 8 : 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (isWindowsSettingsOnly) ...[
                      if (systemSettings.canOpenSystemSettings &&
                          policy.windowsToastSetting !=
                              WindowsToastSetting.disabledByGroupPolicy)
                        FilledButton.tonalIcon(
                          key: const ValueKey('notification-enable-now'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: policy.busy
                              ? null
                              : () => _enableOneTap(context, ref),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: Text(
                            notificationPromptText(
                              context,
                              'enableWindowsOneTap',
                            ),
                          ),
                        ),
                      OutlinedButton.icon(
                        key: const ValueKey('notification-recheck'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: policy.busy
                            ? null
                            : () => ref
                                  .read(
                                    notificationPermissionPolicyProvider
                                        .notifier,
                                  )
                                  .refreshOsStatus(),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(
                          notificationPromptText(context, 'recheckStatus'),
                        ),
                      ),
                    ] else if (showGuide) ...[
                      if (systemSettings.canOpenSystemSettings)
                        FilledButton.tonalIcon(
                          key: const ValueKey('notification-open-settings'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: policy.busy
                              ? null
                              : () => _openSystemSettings(context, ref),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: Text(
                            notificationPromptText(
                              context,
                              'openSystemSettings',
                            ),
                          ),
                        ),
                      if (policy.canRetryOsDialog)
                        OutlinedButton(
                          key: const ValueKey('notification-enable-now'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: policy.busy
                              ? null
                              : () => _enableOneTap(context, ref),
                          child: Text(
                            notificationPromptText(context, 'retryRequest'),
                          ),
                        )
                      else
                        OutlinedButton.icon(
                          key: const ValueKey('notification-recheck'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: policy.busy
                              ? null
                              : () => ref
                                    .read(
                                      notificationPermissionPolicyProvider
                                          .notifier,
                                    )
                                    .refreshOsStatus(),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: Text(
                            notificationPromptText(context, 'recheckStatus'),
                          ),
                        ),
                    ] else
                      FilledButton.tonalIcon(
                        key: const ValueKey('notification-enable-now'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: policy.busy
                            ? null
                            : () => _enableOneTap(context, ref),
                        icon: const Icon(
                          Icons.notifications_active_outlined,
                          size: 16,
                        ),
                        label: Text(
                          notificationPromptText(context, 'enableOneTap'),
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

  Widget _buildOptimizationCard(
    BuildContext context,
    WidgetRef ref, {
    required NotificationPermissionPolicyState policy,
    required dynamic systemSettings,
    required ThemeData theme,
    required ColorScheme colors,
  }) {
    final isExact = policy.isExactAlarmBlocked;
    final accentColor = colors.tertiary;
    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('notification-optimization-prompt'),
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: accentColor.withValues(alpha: 0.36),
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  isExact
                      ? Icons.alarm_outlined
                      : Icons.notifications_paused_outlined,
                  size: 16,
                  color: accentColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    notificationPromptText(
                      context,
                      isExact
                          ? 'titleExactAlarm'
                          : 'titlePresentationDegraded',
                    ),
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              notificationPromptText(
                context,
                isExact ? 'bodyExactAlarm' : 'bodyPresentationDegraded',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (isExact)
                  FilledButton.tonalIcon(
                    key: const ValueKey('notification-enable-exact-alarm'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: policy.busy
                        ? null
                        : () => ref
                              .read(
                                notificationPermissionPolicyProvider.notifier,
                              )
                              .enableExactAlarms(),
                    icon: const Icon(Icons.alarm_on_outlined, size: 16),
                    label: Text(
                      notificationPromptText(context, 'enableExactAlarmOneTap'),
                    ),
                  )
                else if (systemSettings.canOpenSystemSettings as bool)
                  FilledButton.tonalIcon(
                    key: const ValueKey('notification-open-settings'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: policy.busy
                        ? null
                        : () => _openSystemSettings(context, ref),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(
                      notificationPromptText(context, 'openSystemSettings'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable recovery guide & direct OS settings shortcut for
/// [NotificationPermissionPanel] in Settings and Notification Repair screens.
class NotificationPermissionGuidanceSection extends StatelessWidget {
  const NotificationPermissionGuidanceSection({
    super.key,
    required this.platform,
    required this.showRecoveryGuide,
    this.windowsToastSetting = WindowsToastSetting.unknown,
    this.windowsToastEnabled,
    this.showWindowsStatusLine = true,
    this.onOpenSystemSettings,
    this.busy = false,
  });

  final TargetPlatform? platform;
  final bool showRecoveryGuide;
  final WindowsToastSetting windowsToastSetting;
  final bool? windowsToastEnabled;
  final bool showWindowsStatusLine;
  final Future<bool> Function()? onOpenSystemSettings;
  final bool busy;

  WindowsToastSetting get _effectiveWindowsSetting {
    if (windowsToastSetting != WindowsToastSetting.unknown) {
      return windowsToastSetting;
    }
    return switch (windowsToastEnabled) {
      true => WindowsToastSetting.enabled,
      false => WindowsToastSetting.disabledForUser,
      null => WindowsToastSetting.unknown,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final winSetting = _effectiveWindowsSetting;
    final effectiveWinEnabled = winSetting.isEnabled;

    if (effectiveWinEnabled == null &&
        !showRecoveryGuide &&
        onOpenSystemSettings == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showWindowsStatusLine && effectiveWinEnabled != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              notificationPromptText(
                context,
                effectiveWinEnabled
                    ? 'windowsToastEnabled'
                    : 'windowsToastDisabled',
              ),
              key: const ValueKey('notification-windows-toast-status'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: effectiveWinEnabled ? colors.primary : colors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (showRecoveryGuide)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              key: const ValueKey('notification-panel-denial-guide'),
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.error.withValues(alpha: 0.30),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    notificationPromptText(context, 'howToEnableHeading'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    notificationPromptText(
                      context,
                      notificationPlatformGuideKey(
                        platform,
                        windowsSetting: winSetting,
                      ),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (onOpenSystemSettings != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              key: const ValueKey('notification-panel-open-settings'),
              onPressed: busy ? null : () => onOpenSystemSettings!(),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(
                notificationPromptText(context, 'openSystemSettings'),
              ),
            ),
          ),
      ],
    );
  }
}
