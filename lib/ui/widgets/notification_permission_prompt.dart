import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/notification_permission_prompt_strings.dart';
import '../../providers/providers.dart';
import 'inline_feedback.dart';

/// Non-blocking in-use prompt offering "Always allow", "Allow while using",
/// and "Allow this time" across mobile and desktop platforms.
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

  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    NotificationAccessChoice choice,
  ) async {
    final result = await ref
        .read(notificationPermissionPolicyProvider.notifier)
        .selectChoice(choice);
    if (!context.mounted) return;
    if (result.osBlocked) {
      _showFeedback(
        context,
        notificationPromptText(
          context,
          result.openedSystemSettings
              ? 'feedbackSettingsOpened'
              : 'feedbackStillBlocked',
        ),
        tone: FeedbackTone.warning,
      );
    } else if (result.requestFailed) {
      _showFeedback(
        context,
        notificationPromptText(context, 'feedbackRequestFailed'),
        tone: FeedbackTone.warning,
      );
    }
  }

  Future<void> _openSystemSettings(BuildContext context, WidgetRef ref) async {
    final opened = await ref
        .read(notificationPermissionPolicyProvider.notifier)
        .openSystemSettings();
    if (!context.mounted) return;
    if (!opened) {
      _showFeedback(
        context,
        notificationPromptText(context, 'feedbackStillBlocked'),
        tone: FeedbackTone.warning,
      );
    }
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isBlocked = policy.isOsBlocked || policy.osSettingsRequired;
    final accentColor = isBlocked ? colors.error : colors.primary;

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
              color: accentColor.withValues(alpha: 0.34),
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
                    isBlocked
                        ? Icons.notifications_off_outlined
                        : Icons.notifications_active_outlined,
                    size: 18,
                    color: accentColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      notificationPromptText(context, 'title'),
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
                      key: const ValueKey('notification-choice-dismiss'),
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
                    isBlocked ? 'promptOsBlocked' : 'promptUnconfigured',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(right: dismissible ? 8 : 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonal(
                      key: const ValueKey('notification-choice-always'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: policy.busy
                          ? null
                          : () => _select(
                              context,
                              ref,
                              NotificationAccessChoice.always,
                            ),
                      child: Text(
                        notificationPromptText(context, 'choiceAlways'),
                      ),
                    ),
                    OutlinedButton(
                      key: const ValueKey('notification-choice-while-using'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: policy.busy
                          ? null
                          : () => _select(
                              context,
                              ref,
                              NotificationAccessChoice.whileUsing,
                            ),
                      child: Text(
                        notificationPromptText(context, 'choiceWhileUsing'),
                      ),
                    ),
                    OutlinedButton(
                      key: const ValueKey('notification-choice-once'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: policy.busy
                          ? null
                          : () => _select(
                              context,
                              ref,
                              NotificationAccessChoice.allowOnce,
                            ),
                      child: Text(
                        notificationPromptText(context, 'choiceOnce'),
                      ),
                    ),
                    if (isBlocked && systemSettings.canOpenSystemSettings)
                      TextButton.icon(
                        key: const ValueKey(
                          'notification-choice-open-settings',
                        ),
                        style: TextButton.styleFrom(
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable 3-choice authorization control for [NotificationPermissionPanel].
class NotificationAccessModeSection extends StatelessWidget {
  const NotificationAccessModeSection({
    super.key,
    required this.choice,
    required this.onSelectChoice,
    this.onOpenSystemSettings,
    this.windowsToastEnabled,
    this.busy = false,
  });

  final NotificationAccessChoice choice;
  final Future<void> Function(NotificationAccessChoice choice) onSelectChoice;
  final Future<bool> Function()? onOpenSystemSettings;
  final bool? windowsToastEnabled;
  final bool busy;

  String _modeKey(NotificationAccessChoice value) => switch (value) {
    NotificationAccessChoice.always => 'modeAlways',
    NotificationAccessChoice.whileUsing => 'modeWhileUsing',
    NotificationAccessChoice.allowOnce => 'modeOnce',
    NotificationAccessChoice.unset => 'modeUnset',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Text(
          '${notificationPromptText(context, 'currentModeLabel')}: '
          '${notificationPromptText(context, _modeKey(choice))}',
          key: const ValueKey('notification-access-mode-status'),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (windowsToastEnabled != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              notificationPromptText(
                context,
                windowsToastEnabled!
                    ? 'windowsToastEnabled'
                    : 'windowsToastDisabled',
              ),
              key: const ValueKey('notification-windows-toast-status'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: windowsToastEnabled!
                    ? colors.primary
                    : colors.error,
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          notificationPromptText(context, 'modeHint'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              key: const ValueKey('notification-panel-choice-always'),
              label: Text(notificationPromptText(context, 'choiceAlways')),
              selected: choice == NotificationAccessChoice.always,
              onSelected: busy
                  ? null
                  : (_) => onSelectChoice(NotificationAccessChoice.always),
            ),
            ChoiceChip(
              key: const ValueKey('notification-panel-choice-while-using'),
              label: Text(notificationPromptText(context, 'choiceWhileUsing')),
              selected: choice == NotificationAccessChoice.whileUsing,
              onSelected: busy
                  ? null
                  : (_) => onSelectChoice(NotificationAccessChoice.whileUsing),
            ),
            ChoiceChip(
              key: const ValueKey('notification-panel-choice-once'),
              label: Text(notificationPromptText(context, 'choiceOnce')),
              selected: choice == NotificationAccessChoice.allowOnce,
              onSelected: busy
                  ? null
                  : (_) => onSelectChoice(NotificationAccessChoice.allowOnce),
            ),
            if (onOpenSystemSettings != null)
              OutlinedButton.icon(
                key: const ValueKey('notification-panel-open-settings'),
                onPressed: busy ? null : () => onOpenSystemSettings!(),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(
                  notificationPromptText(context, 'openSystemSettings'),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
