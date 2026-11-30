import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/database_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/preferences_strings.dart';
import '../../l10n/content_management_strings.dart';
import '../../l10n/data_protection_strings.dart';
import '../../models/settings.dart';
import '../../providers/providers.dart';
import '../../providers/ui_scale_provider.dart';
import '../theme/app_theme.dart';
import '../../services/recovery/runtime_gate.dart';
import '../widgets/content_management_panel.dart';
import '../widgets/global_capture_shortcut_panel.dart';
import '../widgets/inline_feedback.dart';
import '../widgets/portable_backup_panel.dart';
import '../widgets/unsaved_editor_scope.dart';
import '../widgets/workspace_frame.dart';
import 'settings_screen.dart';
import 'about_screen.dart';
import '../../l10n/about_strings.dart';

typedef _Preferences = AppPreferences;

/// Opening everyday preferences never mounts notification observers, LAN sync,
/// model probes or secret editors. Advanced work starts only after navigation.
class PreferencesScreen extends ConsumerStatefulWidget {
  const PreferencesScreen({super.key});
  @override
  ConsumerState<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends ConsumerState<PreferencesScreen> {
  late final DataGeneration _generation;
  late final RuntimeRecoveryGate _runtime;
  late final RuntimeRecoveryToken _birth;
  _Preferences _saved = (
    language: 'zh',
    appearance: AppAppearance.system,
    send: InputSendMode.enter,
  );
  late _Preferences _draft = _saved;
  bool _ready = false, _saving = false;
  String? _error;
  _Preferences _from(AppSettings s) =>
      (language: s.language, appearance: s.appearance, send: s.inputSendMode);
  bool get _dirty => _draft != _saved;
  bool get _current =>
      mounted &&
      _runtime.isCurrent(_birth) &&
      ref.read(databaseHelperProvider).isCurrent(_generation);
  void _check() {
    _runtime.check(_birth);
    ref.read(databaseHelperProvider).checkGeneration(_generation);
  }

  @override
  void initState() {
    super.initState();
    _runtime = ref.read(runtimeRecoveryGateProvider);
    _birth = _runtime.capture();
    _generation = ref.read(databaseHelperProvider).captureGeneration();
    _load();
  }

  Future<void> _load() async {
    if (_error != null && mounted) {
      setState(() => _error = null);
    }
    try {
      await ref.read(settingsProvider.notifier).ready;
      if (!_current) return;
      setState(() {
        _saved = _draft = _from(ref.read(settingsProvider));
        _ready = true;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'aiProfilesUnavailable');
    }
  }

  Future<bool> _save() async {
    if (!_current || !_ready || _saving) return false;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      _check();
      await ref
          .read(settingsProvider.notifier)
          .updatePreferences(expected: _saved, value: _draft);
      if (!_current) return false;
      _saved = _draft;
      return true;
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is PreferencesConflict
              ? 'conflict'
              : 'settingsSaveFailed';
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _open(Widget page, {bool needsCleanDraft = false}) async {
    if (!_current || !_ready || _saving) return;
    if (needsCleanDraft && _dirty) {
      final snack = SnackBar(content: Text(protectionText(context, 'retryDirty')));
      final inline = InlineFeedback.maybeOf(context);
      if (inline != null) {
        inline.showSnackBar(snack, tone: FeedbackTone.warning);
      } else {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(snack);
      }
      return;
    }
    _check();
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (!_current) return;
    setState(() {
      // Always rebuild on return so live status badges (e.g. LAN sync running)
      // refresh even when the user still has an unsaved preference draft.
      if (!_dirty) {
        _saved = _draft = _from(ref.read(settingsProvider));
      }
    });
  }

  Widget _choice<T>({
    required String id,
    required IconData icon,
    required String label,
    required T value,
    required Map<T, String> choices,
    required void Function(T) change,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: DropdownButtonFormField<T>(
      key: ValueKey(id),
      initialValue: value,
      isExpanded: true,
      itemHeight: null,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: choices.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: !_ready || _saving
          ? null
          : (v) {
              if (v != null) {
                setState(() {
                  change(v);
                  _error = null;
                });
              }
            },
    ),
  );
  Widget _entry({
    required String id,
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback action,
    String? statusBadge,
    bool statusActive = false,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 88),
      child: ListTile(
        key: ValueKey(id),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
        horizontalTitleGap: 12,
        leading: MediaQuery.textScalerOf(context).scale(14) > 18.2
            ? null
            : ExcludeSemantics(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 20, color: colors.primary),
                ),
              ),
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (statusBadge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusActive
                      ? colors.primaryContainer.withValues(alpha: 0.75)
                      : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusBadge,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusActive
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        trailing: ExcludeSemantics(
          child: Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
        ),
        onTap: !_ready || _saving ? null : action,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final aiConfigured = ref.watch(
      settingsProvider.select((s) => s.hasConfiguredExtraction),
    );
    final lanSyncRunning =
        ref.exists(lanSyncServiceProvider) &&
        ref.read(lanSyncServiceProvider).isRunning;
    String t(String key) => preferencesText(loc.locale.languageCode, key);
    final sections = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
        child: Semantics(
          header: true,
          child: Text(
            t('common'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ),
      Card.outlined(
        child: Column(
          children: [
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    constraints.maxWidth >= 720 &&
                        MediaQuery.textScalerOf(context).scale(14) <= 18.2
                    ? 3
                    : 1;
                final choices = <Widget>[
                  _choice<String>(
                    id: 'preferences-language',
                    icon: Icons.language,
                    label: loc.get('language'),
                    value: _draft.language,
                    choices: const {'zh': '简体中文', 'en': 'English', 'ja': '日本語'},
                    change: (v) => _draft = (
                      language: v,
                      appearance: _draft.appearance,
                      send: _draft.send,
                    ),
                  ),
                  _choice<AppAppearance>(
                    id: 'preferences-appearance',
                    icon: Icons.palette_outlined,
                    label: loc.get('appearanceTitle'),
                    value: _draft.appearance,
                    choices: {
                      for (final v in AppAppearance.values)
                        v: loc.get('appearance_${v.name}'),
                    },
                    change: (v) => _draft = (
                      language: _draft.language,
                      appearance: v,
                      send: _draft.send,
                    ),
                  ),
                  _choice<InputSendMode>(
                    id: 'preferences-send-mode',
                    icon: Icons.keyboard_return,
                    label: loc.get('inputSendTitle'),
                    value: _draft.send,
                    choices: {
                      for (final v in InputSendMode.values)
                        v: loc.get('inputSend_${v.name}'),
                    },
                    change: (v) => _draft = (
                      language: _draft.language,
                      appearance: _draft.appearance,
                      send: v,
                    ),
                  ),
                ];
                return Wrap(
                  children: [
                    for (final choice in choices)
                      SizedBox(
                        width: constraints.maxWidth / columns,
                        child: choice,
                      ),
                  ],
                );
              },
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Divider(height: 1),
            ),
            Consumer(
              builder: (context, ref, _) {
                final uiScale = ref.watch(uiScaleProvider);
                final notifier = ref.read(uiScaleProvider.notifier);
                final percent = (uiScale * 100).round();
                final isDefault = (uiScale - 1.0).abs() < 0.01;
                final normalScale =
                    MediaQuery.textScalerOf(context).scale(14) <= 18.2;
                final platform = Theme.of(context).platform;
                final showDesktopHint =
                    platform == TargetPlatform.windows ||
                    platform == TargetPlatform.macOS ||
                    platform == TargetPlatform.linux;
                return Padding(
                  key: const ValueKey('preferences-ui-scale'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (normalScale) ...[
                                ExcludeSemantics(
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: colors.primary.withValues(
                                        alpha: 0.09,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      Icons.zoom_in_rounded,
                                      size: 20,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      t('uiScale'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    if (showDesktopHint) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        t('uiScaleDesktopHint'),
                                        key: const ValueKey(
                                          'preferences-ui-scale-desktop-hint',
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isDefault) ...[
                            TextButton(
                              key: const ValueKey('preferences-ui-scale-reset'),
                              onPressed: notifier.reset,
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              child: Text(t('uiScaleReset')),
                            ),
                            const SizedBox(width: 4),
                          ],
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: colors.outlineVariant.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  key: const ValueKey(
                                    'preferences-ui-scale-out',
                                  ),
                                  tooltip: t('uiScaleOut'),
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 48,
                                  ),
                                  icon: const Icon(
                                    Icons.remove_rounded,
                                    size: 18,
                                  ),
                                  onPressed:
                                      uiScale <= UiScaleNotifier.minScale + 0.005
                                      ? null
                                      : () => notifier.step(-1),
                                ),
                                PopupMenuButton<double>(
                                  key: const ValueKey(
                                    'preferences-ui-scale-menu',
                                  ),
                                  tooltip: t('uiScale'),
                                  onSelected: notifier.setScale,
                                  itemBuilder: (context) => [
                                    for (final preset
                                        in UiScaleNotifier.presets)
                                      CheckedPopupMenuItem<double>(
                                        value: preset,
                                        checked:
                                            (uiScale - preset).abs() < 0.015,
                                        child: Text(
                                          '${(preset * 100).round()}%',
                                          style: const TextStyle(
                                            fontFeatures:
                                                AppTheme.tabularFigures,
                                          ),
                                        ),
                                      ),
                                  ],
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 58,
                                      minHeight: 48,
                                    ),
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                        ),
                                        child: Text(
                                          '$percent%',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontFeatures:
                                                AppTheme.tabularFigures,
                                            color: isDefault
                                                ? colors.onSurface
                                                : colors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey(
                                    'preferences-ui-scale-in',
                                  ),
                                  tooltip: t('uiScaleIn'),
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 48,
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  onPressed:
                                      uiScale >= UiScaleNotifier.maxScale - 0.005
                                      ? null
                                      : () => notifier.step(1),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
            const SizedBox(height: 6),
          ],
        ),
      ),
      if (Platform.isWindows)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: GlobalCaptureShortcutPanel(),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
        child: Semantics(
          header: true,
          child: Text(
            t('features'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final normalScale = MediaQuery.textScalerOf(context).scale(14) <= 18.2;
          final columns = !normalScale
              ? 1
              : constraints.maxWidth >= 1020
              ? 3
              : constraints.maxWidth >= 680
              ? 2
              : 1;
          final width = (constraints.maxWidth - (columns - 1) * 20) / columns;
          final entries = <Widget>[
            _entry(
              id: 'preferences-ai',
              icon: Icons.auto_awesome_outlined,
              title: t('ai'),
              description: t('aiHint'),
              statusBadge: loc.get(
                aiConfigured ? 'aiStatusConfigured' : 'aiStatusLocal',
              ),
              statusActive: aiConfigured,
              action: () => _open(const SettingsScreen(area: SettingsArea.ai)),
            ),
            _entry(
              id: 'preferences-notifications',
              icon: Icons.notifications_none,
              title: t('notifications'),
              description: t('notificationsHint'),
              action: () =>
                  _open(const SettingsScreen(area: SettingsArea.notifications)),
            ),
            _entry(
              id: 'preferences-protection',
              icon: Icons.shield_outlined,
              title: protectionText(context, 'title'),
              description: t('protectionHint'),
              action: () => _open(
                Builder(
                  builder: (routeContext) {
                    final inset = WorkspaceFrame.horizontalInsetOf(
                      routeContext,
                      page: true,
                    );
                    return Scaffold(
                      appBar: AppBar(
                        leadingWidth: 56 + inset,
                        leading: Padding(
                          padding: EdgeInsetsDirectional.only(start: inset),
                          child: const BackButton(),
                        ),
                        title: Text(protectionText(routeContext, 'title')),
                      ),
                      body: const WorkspacePageFrame(
                        child: PortableBackupPanel(),
                      ),
                    );
                  },
                ),
                needsCleanDraft: true,
              ),
            ),
            _entry(
              id: 'preferences-content',
              icon: Icons.inventory_2_outlined,
              title: contentText(context, 'title'),
              description: t('contentHint'),
              action: () => _open(
                Builder(
                  builder: (routeContext) {
                    final inset = WorkspaceFrame.horizontalInsetOf(
                      routeContext,
                      page: true,
                      pageBaseWidth: 1040,
                    );
                    return Scaffold(
                      appBar: AppBar(
                        leadingWidth: 56 + inset,
                        leading: Padding(
                          padding: EdgeInsetsDirectional.only(start: inset),
                          child: const BackButton(),
                        ),
                        title: Text(contentText(routeContext, 'title')),
                      ),
                      body: const ContentManagementPanel(),
                    );
                  },
                ),
              ),
            ),
            _entry(
              id: 'preferences-sync',
              icon: Icons.devices_outlined,
              title: t('sync'),
              description: t('syncHint'),
              statusBadge: lanSyncRunning
                  ? loc.get('syncStatusRunning')
                  : null,
              statusActive: lanSyncRunning,
              action: () =>
                  _open(const SettingsScreen(area: SettingsArea.sync)),
            ),
            _entry(
              id: 'preferences-about',
              icon: Icons.info_outline,
              title: aboutText(loc.locale.languageCode, 'title'),
              description: t('aboutHint'),
              action: () => _open(const AboutScreen()),
            ),
          ];
          if (columns == 1) {
            return Card.outlined(
              key: const ValueKey('preferences-feature-grid'),
              child: Column(
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Divider(height: 1),
                      ),
                    entries[i],
                  ],
                ],
              ),
            );
          }
          return Wrap(
            key: const ValueKey('preferences-feature-grid'),
            spacing: 20,
            runSpacing: 20,
            children: [
              for (final entry in entries)
                SizedBox(
                  width: width,
                  child: Card.outlined(child: entry),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 24),
    ];
    final pageInset = WorkspaceFrame.horizontalInsetOf(context, page: true);
    return UnsavedEditorScope(
      dirty: _dirty,
      busy: _saving || (!_ready && _error == null),
      onSave: _save,
      builder: (context, save, exit) => Scaffold(
        appBar: AppBar(
          leadingWidth: 56 + pageInset,
          leading: Padding(
            padding: EdgeInsetsDirectional.only(start: pageInset),
            child: BackButton(onPressed: exit),
          ),
          title: Text(loc.get('settings')),
        ),
        bottomNavigationBar: !_dirty
            ? null
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border(
                    top: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                child: SafeArea(
                  child: WorkspacePageFrame(
                    alignment: Alignment.center,
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      child: FilledButton.icon(
                        key: const ValueKey('preferences-save'),
                        icon: const Icon(Icons.check_rounded),
                        onPressed: _ready && !_saving ? save : null,
                        label: Text(loc.get('save')),
                      ),
                    ),
                  ),
                ),
              ),
        body: WorkspacePageFrame(
          child: ListView(
            key: const ValueKey('preferences-list'),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            children: [
              if (!_ready && _error == null) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _error == 'conflict'
                              ? t('conflict')
                              : loc.get(_error!),
                          style: TextStyle(color: colors.error),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('preferences-error-retry'),
                        onPressed: _saving
                            ? null
                            : (_ready && _error == 'settingsSaveFailed'
                                  ? save
                                  : _load),
                        child: Text(loc.get('retry')),
                      ),
                    ],
                  ),
                ),
              ...sections,
            ],
          ),
        ),
      ),
    );
  }
}
