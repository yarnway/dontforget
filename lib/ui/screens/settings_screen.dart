import '../widgets/inline_feedback.dart';
import '../widgets/unsaved_editor_scope.dart';
import '../widgets/editable_text_menu.dart';
import '../widgets/appearance_picker.dart';
import '../widgets/input_send_mode_picker.dart';
import '../widgets/settings/lan_sync_section.dart';
import '../widgets/settings/local_engine_probe_section.dart';
import '../../data/database_helper.dart';
import '../../services/console_url_launcher.dart';
import '../../services/recovery/runtime_gate.dart';
import '../widgets/notification_permission_panel.dart';
import '../widgets/credential_status_panel.dart';
import '../widgets/portable_backup_panel.dart';
import '../widgets/content_management_panel.dart';
import '../widgets/workspace_frame.dart';
import '../../l10n/content_management_strings.dart';
import '../../l10n/data_protection_strings.dart';
import '../../services/notification_diagnostics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/providers.dart';
import '../../services/llm_service.dart';
import '../../models/model_provider.dart';
import '../../models/settings.dart';
import '../../l10n/app_localizations.dart';
import 'backup_preview_screen.dart';
import 'ai_profiles_screen.dart';
import 'speech_settings_screen.dart';
import '../../l10n/preferences_strings.dart';
import '../../l10n/speech_recognition_strings.dart';

export '../../services/console_url_launcher.dart';
export '../../models/model_provider.dart';

part 'settings_screen_sections.dart';

final notificationFailureHistoryReaderProvider =
    Provider<Future<NotificationFailureHistory> Function()>((ref) {
      final database = ref.read(databaseHelperProvider);
      return () => NotificationFailureHistory.read(database);
    });

const _ollamaPreset = ModelProvider(
  'Ollama (本地离线大模型)',
  'http://localhost:11434/v1',
  'llama3',
  l10nNameKey: 'presetOllama',
);

const List<ModelProvider> _providers = [
  ModelProvider.deepSeek,
  ModelProvider.gemini,
  _ollamaPreset,
  ModelProvider('OpenAI (ChatGPT)', 'https://api.openai.com/v1', 'gpt-4o-mini'),
  ModelProvider(
    'Kimi (Moonshot)',
    'https://api.moonshot.cn/v1',
    'moonshot-v1-8k',
  ),
  ModelProvider(
    'Qwen (DashScope)',
    'https://dashscope.aliyuncs.com/compatible-mode/v1',
    'qwen-plus',
  ),
  ModelProvider('Grok (xAI)', 'https://api.x.ai/v1', 'grok-beta'),
  ModelProvider(
    'Doubao (Volcengine)',
    'https://ark.volces.com/api/v3',
    'ep-xxx',
  ),
];

enum SettingsArea { ai, notifications, sync }

/// Advanced pages reuse the existing save/recovery logic. Null retains the
/// legacy full editor for compatibility with internal callers and fixtures.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.area});
  final SettingsArea? area;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

typedef _SettingsDraft = ({
  String key,
  String url,
  String model,
  String language,
  AppAppearance appearance,
  InputSendMode inputSendMode,
});

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late _SettingsDraft _savedDraft;
  late final DataGeneration _generation;
  late final RuntimeRecoveryToken _birth;
  bool _ready = false, _dirty = false;
  String? _loadError;

  _SettingsDraft _captureDraft() => (
    key: _apiKeyController.text,
    url: _baseUrlController.text,
    model: _modelNameController.text,
    language: _selectedLang,
    appearance: _selectedAppearance,
    inputSendMode: _selectedSendMode,
  );

  void _draftChanged() {
    final dirty = _captureDraft() != _savedDraft;
    if (mounted && dirty != _dirty) setState(() => _dirty = dirty);
  }

  void _checkCurrent() {
    ref.read(databaseHelperProvider).checkGeneration(_generation);
    ref.read(runtimeRecoveryGateProvider).check(_birth);
  }

  ModelProvider? _matchProvider(AppSettings settings) {
    for (final provider in _providers) {
      if (provider.defaultBaseUrl == settings.baseUrl &&
          provider.defaultModel == settings.requestModelName) {
        return provider;
      }
    }
    return null;
  }

  Future<void> _load() async {
    if (_loadError != null && mounted) {
      setState(() => _loadError = null);
    }
    try {
      await ref.read(settingsProvider.notifier).ready;
      if (!mounted) return;
      _checkCurrent();
      final current = ref.read(settingsProvider);
      _apiKeyController.text = current.apiKey;
      _baseUrlController.text = current.baseUrl;
      _lastNormalizedBaseUrl = current.baseUrl.trim();
      _modelNameController.text = current.modelName;
      setState(() {
        _selectedLang = current.language;
        _selectedAppearance = current.appearance;
        _selectedSendMode = current.inputSendMode;
        _selectedProvider = _matchProvider(current);
        _savedDraft = _captureDraft();
        _dirty = false;
        _loadError = null;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loadError = 'aiProfilesUnavailable');
    }
  }

  late TextEditingController _apiKeyController;
  late TextEditingController _baseUrlController;
  late TextEditingController _modelNameController;
  String _lastNormalizedBaseUrl = '';
  String _selectedLang = 'zh';
  AppAppearance _selectedAppearance = AppAppearance.system;
  InputSendMode _selectedSendMode = InputSendMode.enter;
  ModelProvider? _selectedProvider;
  bool _obscureApiKey = true;
  bool _lanSyncBusy = false;

  bool get _syncCurrent =>
      mounted &&
      ref.read(databaseHelperProvider).isCurrent(_generation) &&
      ref.read(runtimeRecoveryGateProvider).isCurrent(_birth);

  @override
  void initState() {
    super.initState();
    _generation = ref.read(databaseHelperProvider).captureGeneration();
    _birth = ref.read(runtimeRecoveryGateProvider).capture();
    final settings = ref.read(settingsProvider);
    _apiKeyController = TextEditingController(text: settings.apiKey);
    _baseUrlController = TextEditingController(text: settings.baseUrl);
    _lastNormalizedBaseUrl = settings.baseUrl.trim();
    _modelNameController = TextEditingController(text: settings.modelName);
    _selectedLang = settings.language;
    _selectedAppearance = settings.appearance;
    _selectedSendMode = settings.inputSendMode;
    _selectedProvider = _matchProvider(settings);
    _savedDraft = _captureDraft();
    for (final controller in [
      _apiKeyController,
      _baseUrlController,
      _modelNameController,
    ]) {
      controller.addListener(_draftChanged);
    }
    if (widget.area == SettingsArea.notifications) {
      _ready = true;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _apiKeyController.removeListener(_draftChanged);
    _baseUrlController.removeListener(_draftChanged);
    _modelNameController.removeListener(_draftChanged);
    _apiKeyController.clear();
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _modelNameController.dispose();
    super.dispose();
  }

  void _onProviderChanged(ModelProvider? provider) {
    if (provider == null) return;
    if (_baseUrlController.text.trim() != provider.defaultBaseUrl) {
      _apiKeyController.clear();
    }
    _baseUrlController.text = provider.defaultBaseUrl;
    _lastNormalizedBaseUrl = provider.defaultBaseUrl;
    _modelNameController.text = provider.defaultModel;
    if (provider == _ollamaPreset) {
      _apiKeyController.text = 'ollama';
    }
    setState(() {
      _selectedProvider = provider;
      _dirty = _captureDraft() != _savedDraft;
    });
  }

  Future<void> _openModelProfiles() async {
    if (!_ready || _isSaving) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AiProfilesScreen(
          initialDraft: _modelDraft(ref.read(settingsProvider)),
        ),
      ),
    );
    if (!mounted || saved != true) return;
    try {
      _checkCurrent();
    } catch (_) {
      return;
    }
    final current = ref.read(settingsProvider);
    _apiKeyController.text = current.apiKey;
    _baseUrlController.text = current.baseUrl;
    _lastNormalizedBaseUrl = current.baseUrl.trim();
    _modelNameController.text = current.modelName;
    setState(() {
      _selectedProvider = _matchProvider(current);
      // The nested editor saved models only; other preferences remain drafts.
      _savedDraft = (
        key: current.apiKey,
        url: current.baseUrl,
        model: current.modelName,
        language: current.language,
        appearance: current.appearance,
        inputSendMode: current.inputSendMode,
      );
      _dirty = _captureDraft() != _savedDraft;
    });
  }

  Future<void> _reloadCredentials() async {
    if (_dirty) {
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(protectionText(context, 'retryDirty'))),
        tone: FeedbackTone.warning,
      );
      return;
    }
    _checkCurrent();
    await ref.read(settingsProvider.notifier).reloadCredentials();
    if (!mounted) return;
    _checkCurrent();
    await _load();
  }

  Future<void> _openDataProtection() async {
    if (_dirty) {
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(protectionText(context, 'retryDirty'))),
        tone: FeedbackTone.warning,
      );
      return;
    }
    _checkCurrent();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(protectionText(context, 'title'))),
          body: const PortableBackupPanel(),
        ),
      ),
    );
    if (!mounted) return;
    try {
      _checkCurrent();
      await _load();
    } catch (_) {}
  }

  bool _isSaving = false;
  bool _isBackingUp = false;

  Future<void> _backupNow() async {
    if (_isBackingUp || !_syncCurrent) return;
    setState(() => _isBackingUp = true);
    var messageKey = 'backupSuccess';
    var ok = true;
    try {
      _checkCurrent();
      await ref.read(databaseHelperProvider).createMirrorBackup();
    } catch (_) {
      ok = false;
      messageKey = 'backupFailed';
    }
    if (!mounted) return;
    setState(() => _isBackingUp = false);
    if (!_syncCurrent) return;
    InlineFeedback.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).get(messageKey))),
      tone: ok ? FeedbackTone.success : FeedbackTone.error,
    );
  }

  AppSettings _modelDraft(AppSettings settings) {
    final profiles = settings.effectiveProfiles.toList();
    final changed =
        _apiKeyController.text.trim() != settings.apiKey ||
        _baseUrlController.text.trim() != settings.baseUrl ||
        _modelNameController.text.trim() != settings.modelName;
    var primary = profiles.indexWhere((p) => p.enabled);
    if (primary < 0 && changed && profiles.isNotEmpty) primary = 0;
    if (primary >= 0 && changed) {
      profiles[primary] = profiles[primary].copyWith(
        enabled: _apiKeyController.text.trim().isNotEmpty,
        settings: profiles[primary].settings.copyWith(
          apiKey: _apiKeyController.text.trim(),
          baseUrl: _baseUrlController.text.trim(),
          modelName: _modelNameController.text.trim(),
        ),
      );
    }
    return settings.copyWith(
      aiProfiles: profiles,
      apiKey: _apiKeyController.text.trim(),
      baseUrl: _baseUrlController.text.trim(),
      modelName: _modelNameController.text.trim(),
      language: _selectedLang,
      appearance: _selectedAppearance,
      inputSendMode: _selectedSendMode,
    );
  }

  Future<bool> _saveSettings() async {
    if (_isSaving || !_ready) return false;
    setState(() => _isSaving = true);
    final settings = ref.read(settingsProvider);
    final newSettings = _modelDraft(settings);
    final clearedApiKey =
        settings.apiKey.trim().isNotEmpty && newSettings.apiKey.isEmpty;
    try {
      _checkCurrent();
      await ref.read(settingsProvider.notifier).updateSettings(newSettings);
      if (!mounted) return false;
      _checkCurrent();
      _savedDraft = _captureDraft();
      _dirty = false;
      if (clearedApiKey) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).get('settingsApiKeyClearedHint'),
            ),
          ),
          tone: FeedbackTone.info,
        );
      }
      return true;
    } catch (_) {
      if (mounted) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).get('settingsSaveFailed'),
            ),
          ),
          tone: FeedbackTone.error,
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  bool _isOpeningConsole = false;

  Future<void> _openConsoleUrl(String url) async {
    if (_isOpeningConsole) return;
    setState(() => _isOpeningConsole = true);
    try {
      final opened = await ref.read(consoleUrlLauncherProvider).open(url);
      if (!mounted || opened) return;
      final l10n = AppLocalizations.of(context);
      var copying = false;
      var copyFailed = false;
      final copied = await showDialog<bool>(
        context: context,
        builder: (_) => StatefulBuilder(
          builder: (dialogContext, updateDialog) => AlertDialog(
            title: Text(l10n.get('consoleOpenFallbackTitle')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.get('consoleOpenFallbackHint')),
                  const SizedBox(height: 12),
                  SelectableText(
                    url,
                    key: const ValueKey('console-fallback-url'),
                  ),
                  if (copyFailed) ...[
                    const SizedBox(height: 12),
                    Text(
                      l10n.get('linkCopyFailed'),
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.get('close')),
              ),
              FilledButton.icon(
                onPressed: copying
                    ? null
                    : () async {
                        updateDialog(() => copying = true);
                        try {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } catch (_) {
                          if (dialogContext.mounted) {
                            updateDialog(() {
                              copying = false;
                              copyFailed = true;
                            });
                          }
                        }
                      },
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: Text(l10n.get('copyLink')),
              ),
            ],
          ),
        ),
      );
      if (copied == true && mounted) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('linkCopied'))),
          tone: FeedbackTone.success,
        );
      }
    } finally {
      if (mounted) setState(() => _isOpeningConsole = false);
    }
  }

  void _applyLocalEngine(LocalInferenceEndpoint endpoint) {
    if (!endpoint.hasListedModel) return;
    final l10n = AppLocalizations.of(context);
    _baseUrlController.text = endpoint.url;
    _modelNameController.text = endpoint.recommendedModel!.trim();
    _apiKeyController.text = 'ollama';
    setState(() {
      _selectedProvider = null;
      _dirty = _captureDraft() != _savedDraft;
    });

    InlineFeedback.of(context).hideCurrentSnackBar();
    InlineFeedback.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        content: Text('${l10n.get('appliedLocalEngine')} (${endpoint.name})'),
      ),
      tone: FeedbackTone.success,
    );
  }

  Widget _buildConsoleLinkChip(String label, String url) {
    return Semantics(
      link: true,
      child: ActionChip(
        onPressed: _isOpeningConsole ? null : () => _openConsoleUrl(url),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        avatar: Icon(
          Icons.arrow_outward,
          size: 14,
          color: Theme.of(context).colorScheme.primary,
        ),
        label: Text(label),
      ),
    );
  }

  Widget _section({required Widget child}) => Card.outlined(
    child: Padding(padding: const EdgeInsets.all(20), child: child),
  );

  Widget _advancedConnection(Widget child) => widget.area == null
      ? child
      : Card.outlined(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: const ValueKey('settings-advanced-connection'),
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.tune),
            title: Text(
              preferencesText(
                AppLocalizations.of(context).locale.languageCode,
                'connection',
              ),
            ),
            children: [child],
          ),
        );

  void _updateState(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final settingsInset = WorkspaceFrame.horizontalInsetOf(
      context,
      page: true,
      pageBaseWidth: 880,
      pageMaxWidth: 1480,
    );
    return UnsavedEditorScope(
      dirty: _dirty,
      busy:
          _isSaving ||
          _isBackingUp ||
          _lanSyncBusy ||
          (!_ready && _loadError == null),
      onSave: _saveSettings,
      builder: (context, save, exit) => Scaffold(
        extendBodyBehindAppBar: false,
        appBar: AppBar(
          leadingWidth: 56 + settingsInset,
          leading: Padding(
            padding: EdgeInsetsDirectional.only(start: settingsInset),
            child: BackButton(onPressed: exit),
          ),
          title: Text(
            widget.area == null
                ? l10n.get('settings')
                : preferencesText(l10n.locale.languageCode, widget.area!.name),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
          ),
          elevation: 0,
          backgroundColor: Colors.transparent,
        ),
        bottomNavigationBar:
            widget.area == SettingsArea.notifications ||
                (widget.area == SettingsArea.sync && !_dirty)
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
                  top: false,
                  child: WorkspacePageFrame(
                    baseWidth: 880,
                    maxExpandedWidth: 1480,
                    alignment: Alignment.center,
                    heightFactor: 1,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        12 + MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      child: Row(
                        children: [
                          if (widget.area == null)
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isBackingUp ? null : _backupNow,
                                icon: const Icon(
                                  Icons.backup_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  l10n.get('backupNow'),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          if (widget.area == null) const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed:
                                  !_ready ||
                                      _isSaving ||
                                      (widget.area != null && !_dirty)
                                  ? null
                                  : save,
                              child: Text(l10n.get('save')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        body: ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            child: WorkspacePageFrame(
              baseWidth: 880,
              maxExpandedWidth: 1480,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                children: _buildSettingsBodySections(context, l10n, colors),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
