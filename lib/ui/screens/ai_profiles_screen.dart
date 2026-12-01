import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../widgets/unsaved_editor_scope.dart';
import '../widgets/editable_text_menu.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../models/ai_profile.dart';
import '../../models/model_provider.dart';
import '../../models/settings.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/providers.dart';
import '../../data/database_helper.dart';
import '../../services/recovery/runtime_gate.dart';

/// A local draft: ordering or typing never sends a network request.
class AiProfilesScreen extends ConsumerStatefulWidget {
  const AiProfilesScreen({super.key, this.initialDraft});
  final AppSettings? initialDraft;
  @override
  ConsumerState<AiProfilesScreen> createState() => _AiProfilesScreenState();
}

class _AiProfilesScreenState extends ConsumerState<AiProfilesScreen> {
  List<AiProfile> profiles = [];
  bool fallback = false;
  List<AiProfile> _savedProfiles = [];
  bool _savedFallback = false;
  bool get _dirty =>
      fallback != _savedFallback ||
      profiles.length != _savedProfiles.length ||
      profiles.indexed.any(
        (entry) =>
            !mapEquals(entry.$2.toJson(), _savedProfiles[entry.$1].toJson()),
      );
  bool ready = false;
  late final DataGeneration generation;
  late final RuntimeRecoveryToken birth;
  bool saving = false;
  bool _showFieldErrors = false;
  final _fieldAnchors = <(String, AiProfileField), GlobalKey>{};
  String? error;
  final Map<String, int> keyRevisions = {};
  final Set<String> _visibleSecretIds = {};

  @override
  void initState() {
    super.initState();
    generation = ref.read(databaseHelperProvider).captureGeneration();
    birth = ref.read(runtimeRecoveryGateProvider).capture();
    load();
  }

  String t(String key) =>
      (Localizations.of<AppLocalizations>(context, AppLocalizations) ??
              AppLocalizations(const Locale('zh')))
          .get(key);

  void checkCurrent() {
    ref.read(runtimeRecoveryGateProvider).check(birth);
    ref.read(databaseHelperProvider).checkGeneration(generation);
  }

  Future<void> load() async {
    try {
      await ref.read(settingsProvider.notifier).ready;
      if (!mounted) return;
      checkCurrent();
      final stored = ref.read(settingsProvider);
      final AppSettings settings = widget.initialDraft ?? stored;
      setState(() {
        _savedProfiles = stored.effectiveProfiles.toList();
        _savedFallback = stored.aiFallbackEnabled;
        profiles = settings.effectiveProfiles.toList();
        fallback = settings.aiFallbackEnabled;
        ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => error = t('aiProfilesUnavailable'));
    }
  }

  void change(int index, AiProfile value) => setState(() {
    profiles[index] = value;
    error = null;
  });

  void changeUrl(int index, String value) {
    final profile = profiles[index];
    final url = value.trim();
    final sameOrigin = profile.settings.baseUrl.trim() == url;
    if (!sameOrigin && profile.settings.apiKey.isNotEmpty) {
      keyRevisions[profile.id] = (keyRevisions[profile.id] ?? 0) + 1;
    }
    change(
      index,
      profile.copyWith(
        settings: profile.settings.copyWith(
          baseUrl: url,
          apiKey: sameOrigin ? profile.settings.apiKey : '',
        ),
      ),
    );
  }

  void move(int index, int offset) => setState(() {
    final item = profiles.removeAt(index);
    profiles.insert(index + offset, item);
  });

  void addProfile({ModelProvider? preset}) => setState(() {
    final defaults = AppSettings.defaults();
    final profile = AiProfile(
      id: const Uuid().v4(),
      label:
          preset?.name ??
          t(
            'aiProfilesNameDefault',
          ).replaceAll('{n}', '${profiles.length + 1}'),
      settings: preset == null
          ? defaults
          : defaults.copyWith(
              baseUrl: preset.defaultBaseUrl,
              modelName: preset.defaultModel,
            ),
      enabled: false,
    );
    final placeholder = preset == ModelProvider.deepSeek
        ? profiles.indexWhere(isDefaultPlaceholder)
        : -1;
    if (placeholder < 0) {
      profiles.add(profile);
    } else {
      profiles[placeholder] = profile;
    }
    error = null;
  });

  bool isDefaultPlaceholder(AiProfile profile) =>
      profile.id == 'primary' &&
      profile.label == 'Primary' &&
      !profile.enabled &&
      profile.settings.apiKey.isEmpty &&
      profile.settings.baseUrl == ModelProvider.deepSeek.defaultBaseUrl &&
      profile.settings.modelName == ModelProvider.deepSeek.defaultModel;

  bool canAddPreset(ModelProvider preset) =>
      ready &&
      !saving &&
      profiles.length < 16 &&
      !profiles.any((profile) {
        final saved = profile.settings;
        return !isDefaultPlaceholder(profile) &&
            saved.baseUrl.trim().replaceFirst(RegExp(r'/+$'), '') ==
                preset.defaultBaseUrl &&
            saved.requestModelName == preset.defaultModel;
      });

  Future<bool> save() async {
    if (saving || !ready) return false;
    final incomplete = profiles
        .where((p) => p.enabled && !p.isConfigured)
        .firstOrNull;
    if (incomplete != null) {
      final firstField = AiProfileField.values
          .where((kind) => !incomplete.isFieldValid(kind))
          .firstOrNull;
      setState(() {
        _showFieldErrors = true;
        error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (firstField == null) return;
        final target =
            _fieldAnchors[(incomplete.id, firstField)]?.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 180),
            alignment: 0.15,
          );
        }
      });
      return false;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      checkCurrent();
      final current = ref.read(settingsProvider);
      final enabled = profiles.where((p) => p.enabled);
      final primary = enabled.isEmpty ? null : enabled.first.settings;
      await ref
          .read(settingsProvider.notifier)
          .updateSettings(
            current.copyWith(
              aiProfiles: profiles,
              aiFallbackEnabled: fallback,
              apiKey: primary?.apiKey ?? '',
              baseUrl: primary?.baseUrl ?? current.baseUrl,
              modelName: primary?.modelName ?? current.modelName,
            ),
          );
      if (mounted) {
        checkCurrent();
        _savedProfiles = profiles.toList();
        _savedFallback = fallback;
        return true;
      }
      return false;
    } catch (_) {
      if (mounted) {
        setState(() {
          error = t('aiProfilesSaveFailed');
        });
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedEditorScope(
    dirty: ready && _dirty,
    busy: saving || (!ready && error == null),
    onSave: save,
    savedResult: true,
    builder: (context, onSave, exit) => Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: exit),
        title: Text(t('aiProfilesTitle')),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: SizedBox(
            width: 760,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: FilledButton(
                onPressed: saving || !ready ? null : onSave,
                child: Text(
                  saving ? t('aiProfilesSaving') : t('aiProfilesSave'),
                ),
              ),
            ),
          ),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!ready && error == null) const LinearProgressIndicator(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('aiProfilesFallback')),
                  subtitle: Text(t('aiProfilesFallbackHint')),
                  value: fallback,
                  onChanged: saving || !ready
                      ? null
                      : (value) => setState(() => fallback = value),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final preset in [
                      ModelProvider.deepSeek,
                      ModelProvider.gemini,
                    ])
                      OutlinedButton.icon(
                        onPressed: canAddPreset(preset)
                            ? () => addProfile(preset: preset)
                            : null,
                        icon: const Icon(Icons.add),
                        label: Text(
                          t(
                            'aiProfilesAddPreset',
                          ).replaceAll('{name}', preset.name),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                for (var index = 0; index < profiles.length; index++)
                  profileCard(index),
                OutlinedButton.icon(
                  onPressed: saving || !ready || profiles.length >= 16
                      ? null
                      : addProfile,
                  icon: const Icon(Icons.add),
                  label: Text(t('aiProfilesAdd')),
                ),
                const SizedBox(height: 12),
                Text(t('aiProfilesStorage')),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget profileCard(int index) {
    final profile = profiles[index];
    return Card(
      key: ValueKey(profile.id),
      margin: const EdgeInsets.only(bottom: 20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t('aiProfilesPriority').replaceAll('{n}', '${index + 1}'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Semantics(
                  label:
                      '${t('aiProfilesPriority').replaceAll('{n}', '${index + 1}')} ${profile.label}'
                          .trim(),
                  child: Switch(
                    value: profile.enabled,
                    onChanged: saving || !ready
                        ? null
                        : (value) => change(
                            index,
                            profiles[index].copyWith(enabled: value),
                          ),
                  ),
                ),
                IconButton(
                  tooltip: t('aiProfilesUp'),
                  onPressed: saving || index == 0
                      ? null
                      : () => move(index, -1),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  tooltip: t('aiProfilesDown'),
                  onPressed: saving || index == profiles.length - 1
                      ? null
                      : () => move(index, 1),
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  tooltip: t('aiProfilesRemove'),
                  onPressed: saving || profiles.length == 1
                      ? null
                      : () => setState(() => profiles.removeAt(index)),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
              ],
            ),
            field(
              profile,
              AiProfileField.name,
              t('aiProfilesName'),
              profile.label,
              (v) => change(index, profiles[index].copyWith(label: v)),
            ),
            field(
              profile,
              AiProfileField.url,
              t('aiProfilesUrl'),
              profile.settings.baseUrl,
              (v) => changeUrl(index, v),
            ),
            field(
              profile,
              AiProfileField.model,
              t('aiProfilesModel'),
              profile.settings.modelName,
              (v) {
                final current = profiles[index];
                change(
                  index,
                  current.copyWith(
                    settings: current.settings.copyWith(modelName: v.trim()),
                  ),
                );
              },
            ),
            field(
              profile,
              AiProfileField.key,
              'API Key',
              profile.settings.apiKey,
              (v) {
                final current = profiles[index];
                change(
                  index,
                  current.copyWith(
                    settings: current.settings.copyWith(apiKey: v.trim()),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget field(
    AiProfile profile,
    AiProfileField kind,
    String label,
    String value,
    ValueChanged<String> onChanged,
  ) {
    final id = profile.id;
    final fieldName = kind.name;
    final secret = kind == AiProfileField.key;
    final fieldError =
        _showFieldErrors && profile.enabled && !profile.isFieldValid(kind)
        ? t(switch (kind) {
            AiProfileField.name => 'aiProfilesNameRequired',
            AiProfileField.url =>
              value.trim().isEmpty
                  ? 'aiProfilesUrlRequired'
                  : 'aiProfilesUrlInvalid',
            AiProfileField.model => 'aiProfilesModelRequired',
            AiProfileField.key => 'aiProfilesKeyRequired',
          })
        : null;
    final secretVisible = secret && _visibleSecretIds.contains(id);
    return Padding(
      key: _fieldAnchors.putIfAbsent((id, kind), GlobalKey.new),
      padding: const EdgeInsets.only(top: 20),
      child: TextFormField(
        key: ValueKey(
          secret ? '$id/$fieldName/${keyRevisions[id] ?? 0}' : '$id/$fieldName',
        ),
        initialValue: value,
        contextMenuBuilder: buildEditableTextMenu,
        enabled: !saving,
        obscureText: secret && !secretVisible,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: !secret,
        decoration: InputDecoration(
          labelText: label,
          helperText: kind == AiProfileField.url
              ? t('aiProfilesUrlHint')
              : null,
          errorText: fieldError,
          errorMaxLines: 3,
          suffixIcon: secret
              ? IconButton(
                  tooltip: t(secretVisible ? 'hideApiKey' : 'showApiKey'),
                  icon: Icon(
                    secretVisible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                  onPressed: saving
                      ? null
                      : () => setState(() {
                          if (!_visibleSecretIds.remove(id)) {
                            _visibleSecretIds.add(id);
                          }
                        }),
                )
              : null,
          border: const OutlineInputBorder(),
        ),
        onChanged: onChanged,
      ),
    );
  }
}
