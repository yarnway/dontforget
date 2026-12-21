import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/notification_permission_prompt_strings.dart';
import '../formatters/notification_coverage.dart';
import '../../models/notification_schedule_status.dart';
import '../../services/notification_permission_service.dart';
import '../../services/system_notification_reader.dart';
import '../../services/windows_toast.dart';
import 'notification_permission_prompt.dart';

/// Permission checks never display an operating-system prompt. Requests are
/// explicit buttons, and returning from system settings refreshes this panel.
class NotificationPermissionPanel extends StatefulWidget {
  const NotificationPermissionPanel({
    super.key,
    this.service,
    this.userEnabled = true,
    this.onToggleEnabled,
    this.expandDetails = false,
    this.onRetryReminders,
    this.onReadScheduleStatus,
    this.onReadSystemNotifications,
    this.onOpenSystemSettings,
    this.onRefreshPolicy,
    this.windowsToastSetting = WindowsToastSetting.unknown,
    this.windowsToastEnabled,
    this.deniedAfterAttempt = false,
    this.policyBusy = false,
  });

  final NotificationPermissionService? service;
  final bool userEnabled;
  final Future<dynamic> Function(bool enabled)? onToggleEnabled;
  final bool expandDetails;
  final Future<NotificationScheduleStatus> Function()? onReadScheduleStatus;
  final Future<SystemNotificationSnapshot> Function()?
  onReadSystemNotifications;
  final Future<({int attempted, int failed})> Function()? onRetryReminders;
  final Future<bool> Function()? onOpenSystemSettings;
  final Future<void> Function()? onRefreshPolicy;
  final WindowsToastSetting windowsToastSetting;
  final bool? windowsToastEnabled;
  final bool deniedAfterAttempt;
  final bool policyBusy;

  @override
  State<NotificationPermissionPanel> createState() =>
      _NotificationPermissionPanelState();
}

class _NotificationPermissionPanelState
    extends State<NotificationPermissionPanel>
    with WidgetsBindingObserver {
  static const _observationTimeout = Duration(seconds: 3);
  late NotificationPermissionService _service;
  NotificationPermissionSnapshot? _snapshot;
  bool _busy = false;
  bool _refreshQueued = false;
  int _generation = 0;
  ({int attempted, int failed})? _retryResult;
  bool _retryFailed = false;
  NotificationScheduleStatus? _schedule;
  bool _scheduleFailed = false;
  SystemNotificationSnapshot? _system;
  bool _deniedAfterRequest = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? NotificationPermissionService();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_run(_service.refresh));
  }

  @override
  void didUpdateWidget(NotificationPermissionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service ||
        oldWidget.onReadSystemNotifications !=
            widget.onReadSystemNotifications) {
      _generation++;
      _busy = false;
      _refreshQueued = false;
      _snapshot = null;
      _schedule = null;
      _scheduleFailed = false;
      _system = null;
      _retryResult = null;
      _retryFailed = false;
      _deniedAfterRequest = false;
      _service = widget.service ?? NotificationPermissionService();
      unawaited(_run(_service.refresh));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_busy) {
      _refreshQueued = true;
    } else {
      unawaited(_run(_service.refresh));
    }
  }

  Future<void> _run(
    Future<NotificationPermissionSnapshot> Function() operation, {
    bool isExplicitRequest = false,
  }) async {
    if (_busy) return;
    final generation = _generation;
    setState(() {
      _busy = true;
      // Manual retry feedback describes that attempt, not the current queue.
      // A later refresh may follow a successful automatic retry.
      _retryResult = null;
      _retryFailed = false;
    });
    final result = await operation();
    if (!mounted || generation != _generation) return;
    await _readObservations(generation, result.canRequestNotifications);
    if (!mounted || generation != _generation) return;
    final isBlocked =
        result.canRequestNotifications &&
        result.authorization.status == NotificationPermissionStatus.notEnabled;
    setState(() {
      _snapshot = result;
      _deniedAfterRequest = isExplicitRequest
          ? isBlocked
          : (isBlocked && _deniedAfterRequest);
      _busy = false;
    });
    if (_refreshQueued) {
      _refreshQueued = false;
      unawaited(_run(_service.refresh));
    }
    if (isExplicitRequest && mounted && widget.onRefreshPolicy != null) {
      unawaited(widget.onRefreshPolicy!());
    }
  }

  Future<void> _retryReminders() async {
    final retry = widget.onRetryReminders;
    if (_busy || retry == null) return;
    final generation = _generation;
    setState(() {
      _busy = true;
      _retryResult = null;
      _retryFailed = false;
    });
    ({int attempted, int failed})? result;
    var failed = false;
    try {
      result = await retry();
    } catch (_) {
      failed = true;
    }
    if (!mounted || generation != _generation) return;
    await _readObservations(
      generation,
      _snapshot?.canRequestNotifications ?? false,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _retryResult = result;
      _retryFailed = failed;
      _busy = false;
    });
    if (_refreshQueued) {
      _refreshQueued = false;
      unawaited(_run(_service.refresh));
    }
  }

  Future<void> _readSchedule(int generation, {required bool supported}) async {
    final read = widget.onReadScheduleStatus;
    if (read == null || !supported) return;
    NotificationScheduleStatus? value;
    var failed = false;
    try {
      value = await read().timeout(_observationTimeout);
    } catch (_) {
      failed = true;
    }
    if (!mounted || generation != _generation) return;
    _schedule = value;
    _scheduleFailed = failed;
  }

  Future<void> _readObservations(int generation, bool supported) =>
      Future.wait([
        _readSchedule(generation, supported: supported),
        _readSystem(generation, supported: supported),
      ]);

  Future<void> _readSystem(int generation, {required bool supported}) async {
    final read = widget.onReadSystemNotifications;
    if (read == null || !supported) return;
    SystemNotificationSnapshot value;
    try {
      value = await read().timeout(_observationTimeout);
    } catch (_) {
      value = SystemNotificationSnapshot(supported: true);
    }
    if (!mounted || generation != _generation) return;
    _system = value;
  }

  String _statusKey(NotificationPermissionStatus status) => switch (status) {
    NotificationPermissionStatus.granted => 'notificationPermissionGranted',
    NotificationPermissionStatus.provisional =>
      'notificationPermissionProvisional',
    NotificationPermissionStatus.notEnabled =>
      'notificationPermissionNotEnabled',
    NotificationPermissionStatus.unknown => 'notificationPermissionUnknown',
    NotificationPermissionStatus.unsupported =>
      'notificationPermissionUnsupported',
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final snapshot = _snapshot;
    final status = snapshot?.authorization.status;
    final canRequest = snapshot?.canRequestNotifications ?? false;
    final effectiveWindowsSetting =
        widget.windowsToastSetting != WindowsToastSetting.unknown
        ? widget.windowsToastSetting
        : switch (widget.windowsToastEnabled) {
            true => WindowsToastSetting.enabled,
            false => WindowsToastSetting.disabledForUser,
            null => WindowsToastSetting.unknown,
          };
    final isMuted = !widget.userEnabled;
    final useWindowsDesktopStatus =
        !canRequest && effectiveWindowsSetting != WindowsToastSetting.unknown;
    final isPositive = !isMuted &&
        (useWindowsDesktopStatus
            ? effectiveWindowsSetting == WindowsToastSetting.enabled
            : status == NotificationPermissionStatus.granted);
    final isBlocked = !isMuted &&
        (useWindowsDesktopStatus
            ? effectiveWindowsSetting.isBlocked
            : (canRequest && status == NotificationPermissionStatus.notEnabled));
    final isWarning =
        !isMuted &&
        !isBlocked &&
        status == NotificationPermissionStatus.provisional;
    final pillBackground = isMuted
        ? colors.surfaceContainerHighest
        : isBlocked
        ? colors.errorContainer.withValues(alpha: 0.78)
        : isPositive
        ? colors.primaryContainer.withValues(alpha: 0.78)
        : isWarning
        ? colors.tertiaryContainer.withValues(alpha: 0.78)
        : colors.surfaceContainerHighest;
    final pillForeground = isMuted
        ? colors.onSurfaceVariant
        : isBlocked
        ? colors.onErrorContainer
        : isPositive
        ? colors.onPrimaryContainer
        : isWarning
        ? colors.onTertiaryContainer
        : colors.onSurfaceVariant;
    final statusText = isMuted
        ? notificationPromptText(context, 'badgeMuted')
        : useWindowsDesktopStatus
        ? notificationPromptText(
            context,
            effectiveWindowsSetting == WindowsToastSetting.enabled
                ? 'windowsStatusEnabled'
                : 'windowsStatusDisabled',
          )
        : l10n.get(
            status == null
                ? 'notificationPermissionChecking'
                : _statusKey(status),
          );
    final masterSubtitle = isMuted
        ? notificationPromptText(context, 'masterSubtitleOff')
        : isBlocked
        ? notificationPromptText(context, 'masterSubtitleBlocked')
        : notificationPromptText(context, 'masterSubtitleOn');
    final hasDetails =
        !isMuted &&
        canRequest &&
        (widget.onReadScheduleStatus != null ||
            widget.onReadSystemNotifications != null ||
            widget.onRetryReminders != null);
    final retryResult = _retryResult;
    final retryMessage = _retryFailed
        ? l10n.get('notificationRetryFailed')
        : retryResult == null
        ? null
        : l10n
              .get(
                retryResult.failed > 0
                    ? 'notificationRetryPartial'
                    : retryResult.attempted == 0
                    ? 'notificationRetryEmpty'
                    : 'notificationRetryFinished',
              )
              .replaceAll('{failed}', '${retryResult.failed}')
              .replaceAll('{total}', '${retryResult.attempted}');
    final controlsBusy = _busy || widget.policyBusy;
    return Card(
      key: const ValueKey('notification-permission-panel'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  isMuted
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_outlined,
                  color: isMuted ? colors.onSurfaceVariant : colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    notificationPromptText(context, 'masterTitle'),
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.onToggleEnabled != null)
                  Semantics(
                    container: true,
                    label: notificationPromptText(context, 'masterTitle'),
                    child: Switch.adaptive(
                      key: const ValueKey('notification-master-toggle'),
                      value: widget.userEnabled,
                      onChanged: controlsBusy
                          ? null
                          : (next) async {
                              await widget.onToggleEnabled!(next);
                              if (mounted) {
                                await _run(_service.refresh);
                              }
                            },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: pillBackground,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusText,
                      key: const ValueKey('notification-permission-status'),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: pillForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Text(
                  masterSubtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                IconButton(
                  key: const ValueKey('notification-permission-refresh'),
                  tooltip: l10n.get('notificationPermissionRefresh'),
                  visualDensity: VisualDensity.compact,
                  onPressed: controlsBusy
                      ? null
                      : () async {
                          await _run(_service.refresh);
                          if (mounted && widget.onRefreshPolicy != null) {
                            await widget.onRefreshPolicy!();
                          }
                        },
                  icon: controlsBusy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                ),
              ],
            ),
            if (isMuted) ...[
              const SizedBox(height: 8),
              Text(
                notificationPromptText(context, 'mutedNoticeHint'),
                key: const ValueKey('notification-muted-hint'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else ...[
              if (useWindowsDesktopStatus && isBlocked)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    notificationPromptText(context, 'windowsStatusHint'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (snapshot?.authorization.alertsEnabled == false ||
                  snapshot?.authorization.soundsEnabled == false)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    notificationPromptText(
                      context,
                      'bodyPresentationDegraded',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              NotificationPermissionGuidanceSection(
                platform: snapshot?.platform,
                windowsToastSetting: effectiveWindowsSetting,
                windowsToastEnabled: widget.windowsToastEnabled,
                showWindowsStatusLine: false,
                showRecoveryGuide:
                    (canRequest &&
                        status == NotificationPermissionStatus.notEnabled) ||
                    widget.deniedAfterAttempt ||
                    _deniedAfterRequest ||
                    effectiveWindowsSetting.isBlocked,
                onOpenSystemSettings: isBlocked
                    ? widget.onOpenSystemSettings
                    : null,
                busy: controlsBusy,
              ),
              if ((snapshot?.supportsExactAlarms ?? false) &&
                  snapshot!.exactAlarms !=
                      NotificationPermissionStatus.granted) ...[
                const Divider(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${l10n.get('notificationExactAlarmTitle')}: '
                          '${l10n.get(_statusKey(snapshot.exactAlarms))}',
                          key: const ValueKey('notification-exact-alarm-status'),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Text(
                          notificationPromptText(context, 'bodyExactAlarm'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                    FilledButton.tonal(
                      key: const ValueKey('notification-exact-alarm-request'),
                      onPressed: controlsBusy
                          ? null
                          : () => _run(
                              _service.requestExactAlarms,
                              isExplicitRequest: true,
                            ),
                      child: Text(
                        notificationPromptText(
                          context,
                          'enableExactAlarmOneTap',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (snapshot?.requestFailed ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n.get('notificationPermissionRequestFailed'),
                    style: TextStyle(color: colors.error),
                  ),
                ),
              if (canRequest &&
                  status != NotificationPermissionStatus.granted) ...[
                const SizedBox(height: 10),
                FilledButton.tonal(
                  key: const ValueKey('notification-permission-request'),
                  onPressed: controlsBusy
                      ? null
                      : () => _run(
                          _service.requestNotifications,
                          isExplicitRequest: true,
                        ),
                  child: Text(
                    notificationPromptText(context, 'enableOneTap'),
                  ),
                ),
              ],
              if (hasDetails) ...[
                const SizedBox(height: 8),
                ExpansionTile(
                  key: const ValueKey('notification-advanced-details'),
                  initiallyExpanded: widget.expandDetails,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 4, bottom: 4),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(
                    notificationPromptText(context, 'detailsToggle'),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  children: [
                    if (widget.onReadScheduleStatus != null) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _scheduleFailed
                                ? l10n.get('notificationScheduleUnavailable')
                                : _schedule == null
                                ? l10n.get('notificationScheduleChecking')
                                : l10n
                                      .get('notificationScheduleSummary')
                                      .replaceAll(
                                        '{upcoming}',
                                        '${_schedule!.upcoming}',
                                      )
                                      .replaceAll(
                                        '{submitted}',
                                        '${_schedule!.submitted}',
                                      )
                                      .replaceAll(
                                        '{attention}',
                                        '${_schedule!.needsAttention}',
                                      )
                                      .replaceAll(
                                        '{cancellations}',
                                        '${_schedule!.cancellations}',
                                      ),
                            key: const ValueKey('notification-schedule-status'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                      if (_schedule?.capacity != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              formatNotificationCoverage(l10n, _schedule!),
                              key: const ValueKey('notification-schedule-window'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                      if ((_schedule?.policyPaused ?? 0) > 0)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              l10n
                                  .get('notificationSchedulePaused')
                                  .replaceAll(
                                    '{count}',
                                    '${_schedule!.policyPaused}',
                                  ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                      if ((_schedule?.overdueUnconfirmed ?? 0) > 0)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              l10n
                                  .get('notificationScheduleOverdue')
                                  .replaceAll(
                                    '{count}',
                                    '${_schedule!.overdueUnconfirmed}',
                                  ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                    ],
                    if (widget.onReadSystemNotifications != null) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _busy || _system == null
                              ? l10n.get('notificationSystemChecking')
                              : l10n
                                    .get('notificationSystemSummary')
                                    .replaceAll(
                                      '{pending}',
                                      '${_system!.pending?.length ?? '—'}',
                                    )
                                    .replaceAll(
                                      '{retained}',
                                      '${_system!.retained?.length ?? '—'}',
                                    ),
                          key: const ValueKey('notification-system-status'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (!_busy && (_system?.retained?.isNotEmpty ?? false))
                        Semantics(
                          container: true,
                          explicitChildNodes: true,
                          child: ExpansionTile(
                            key: const ValueKey('notification-system-retained'),
                            internalAddSemanticForOnTap: true,
                            tilePadding: EdgeInsets.zero,
                            title: Text(
                              l10n.get('notificationSystemRetainedTitles'),
                            ),
                            children: [
                              for (final entry in _system!.retained!.take(3))
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    entry.title?.trim().isNotEmpty == true
                                        ? entry.title!
                                        : l10n.get(
                                            'notificationSystemUntitled',
                                          ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                    if (retryMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              retryMessage,
                              key: const ValueKey('notification-retry-result'),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color:
                                        _retryFailed ||
                                            (retryResult?.failed ?? 0) > 0
                                        ? colors.error
                                        : colors.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    if (widget.onRetryReminders != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton(
                          key: const ValueKey('notification-reminders-retry'),
                          onPressed: controlsBusy ? null : _retryReminders,
                          child: Text(l10n.get('notificationRetryReminders')),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
