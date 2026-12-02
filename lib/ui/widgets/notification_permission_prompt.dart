import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/notification_permission_prompt_strings.dart';
import '../../providers/providers.dart';
import 'inline_feedback.dart';

/// Non-blocking in-use prompt shown ONLY when system notifications are off.
/// Provides one-tap permission allow, and when accidentally denied (or disabled
/// in OS settings), shows clear platform-specific recovery steps + a direct
/// button to open OS notification settings.
class NotificationPermissionPromptBanner extends ConsumerWidget {
  const NotificationPermissionPromptBanner({
    super.key,
    this.compact = false,
    this.dismissible = true,
  });

  final bool compact;
  final bool dismissible;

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
    final shouldShow = dismissible
        ? policy.shouldShowInUseBanner
        : policy.needsPrompt;
    if (!policy.loaded || !shouldShow) {
      return const SizedBox.shrink();
    }

    final systemSettings = ref.read(systemNotificationSettingsProvider);
    final platform = policy.osSnapshot?.platform ?? systemSettings.platform;
    final isWindowsSettingsOnly =
        platform == TargetPlatform.windows &&
        policy.osSnapshot?.canRequestNotifications != true;
    final showGuide = policy.showManualGuide;

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
                  Icon(
                    showGuide
                        ? Icons.notifications_off_outlined
                        : Icons.notifications_active_outlined,
                    size: 18,
                    color: accentColor,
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
                padding: EdgeInsets.only(right: dismissible ? 8 : 0, bottom: 8),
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
                        notificationPlatformGuideKey(platform),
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
                      if (systemSettings.canOpenSystemSettings)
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
}

/// Reusable recovery guide & direct OS settings shortcut for
/// [NotificationPermissionPanel] in Settings and Notification Repair screens.
class NotificationPermissionGuidanceSection extends StatelessWidget {
  const NotificationPermissionGuidanceSection({
    super.key,
    required this.platform,
    required this.showRecoveryGuide,
    this.windowsToastEnabled,
    this.onOpenSystemSettings,
    this.busy = false,
  });

  final TargetPlatform? platform;
  final bool showRecoveryGuide;
  final bool? windowsToastEnabled;
  final Future<bool> Function()? onOpenSystemSettings;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (windowsToastEnabled == null &&
        !showRecoveryGuide &&
        onOpenSystemSettings == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (windowsToastEnabled != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              notificationPromptText(
                context,
                windowsToastEnabled!
                    ? 'windowsToastEnabled'
                    : 'windowsToastDisabled',
              ),
              key: const ValueKey('notification-windows-toast-status'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: windowsToastEnabled! ? colors.primary : colors.error,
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
                      notificationPlatformGuideKey(platform),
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
