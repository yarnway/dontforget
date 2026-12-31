part of 'settings_screen.dart';

/// Visual form sections for [SettingsScreen], separated from state lifecycle,
/// credential persistence, and backup/save actions.
extension _SettingsScreenSections on _SettingsScreenState {
  List<Widget> _buildSettingsBodySections(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme colors,
  ) => [
    if (!_ready && _loadError == null)
      LinearProgressIndicator(semanticsLabel: l10n.get('loading')),
    if (_loadError != null)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  l10n.get(_loadError!),
                  style: TextStyle(color: colors.error),
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('settings-load-retry'),
              onPressed: _load,
              child: Text(l10n.get('retry')),
            ),
          ],
        ),
      ),
    if (widget.area == null) ...[
      AppearancePicker(
        value: _selectedAppearance,
        onChanged: !_ready || _isSaving
            ? null
            : (value) {
                _updateState(() => _selectedAppearance = value);
                _draftChanged();
              },
      ),
      const SizedBox(height: 20),
      InputSendModePicker(
        value: _selectedSendMode,
        onChanged: !_ready || _isSaving
            ? null
            : (value) {
                _updateState(() => _selectedSendMode = value);
                _draftChanged();
              },
      ),
      const SizedBox(height: 20),
    ],
    if (widget.area == null || widget.area == SettingsArea.ai) ...[
      Card.outlined(
        child: ListTile(
          key: const ValueKey('settings-speech'),
          leading: const Icon(Icons.record_voice_over_outlined),
          title: Text(speechText(l10n.locale.languageCode, 'title')),
          subtitle: Text(speechText(l10n.locale.languageCode, 'provider')),
          trailing: const Icon(Icons.chevron_right),
          onTap: !_ready || _isSaving
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SpeechSettingsScreen(),
                  ),
                ),
        ),
      ),
      const SizedBox(height: 20),
      Card.outlined(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('settings-model-profiles'),
          leading: const Icon(Icons.swap_vert),
          title: Text(l10n.get('aiProfilesEntry')),
          trailing: const Icon(Icons.chevron_right),
          onTap: !_ready || _isSaving ? null : _openModelProfiles,
        ),
      ),
    ],
    if (widget.area == null) ...[
      const SizedBox(height: 20),
      Card.outlined(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('settings-content-management'),
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text(contentText(context, 'title')),
          trailing: const Icon(Icons.chevron_right),
          onTap: _isSaving || !_ready
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => Scaffold(
                      appBar: AppBar(title: Text(contentText(context, 'title'))),
                      body: const ContentManagementPanel(),
                    ),
                  ),
                ),
        ),
      ),
    ],
    if (widget.area == null || widget.area == SettingsArea.ai) ...[
      const SizedBox(height: 20),
      CredentialStatusPanel(onRetry: _reloadCredentials, allowRemove: false),
    ],
    if (widget.area == null) ...[
      const SizedBox(height: 20),
      Card.outlined(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('settings-data-protection'),
          leading: const Icon(Icons.enhanced_encryption_outlined),
          title: Text(protectionText(context, 'title')),
          trailing: const Icon(Icons.chevron_right),
          onTap: _isSaving || !_ready ? null : _openDataProtection,
        ),
      ),
    ],
    if (widget.area == null || widget.area == SettingsArea.ai) ...[
      ValueListenableBuilder<AiExtractionStatus?>(
        valueListenable: ref.watch(llmServiceProvider).lastExtraction,
        builder: (context, status, _) => status == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Text(
                  status.label == null
                      ? l10n.get('aiProfilesAllFailed')
                      : '${l10n.get('aiProfilesLast').replaceAll('{name}', status.label!)}${status.usedFallback ? ' · ${l10n.get('aiProfilesUsedFallback')}' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
      ),
      const SizedBox(height: 20),
    ],
    if (widget.area == null) ...[
      const SizedBox(height: 20),
      Card.outlined(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('settings-backup-preview'),
          leading: const Icon(Icons.fact_check_outlined),
          title: Text(l10n.get('backupPreviewTitle')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const BackupPreviewScreen(),
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
    ],
    if (widget.area == null || widget.area == SettingsArea.notifications) ...[
      _buildNotificationPermissionSection(),
      const SizedBox(height: 20),
    ],
    if (widget.area == null) ...[
      _buildLanguageSection(context, l10n),
      const SizedBox(height: 20),
    ],
    if (widget.area == null || widget.area == SettingsArea.sync) ...[
      LocalEngineProbeSection(
        enabled: _ready && !_isSaving,
        onApply: _applyLocalEngine,
      ),
      const SizedBox(height: 20),
      LanSyncSection(
        generation: _generation,
        birth: _birth,
        onBusyChanged: (busy) {
          if (mounted && _lanSyncBusy != busy) {
            _updateState(() => _lanSyncBusy = busy);
          }
        },
      ),
      const SizedBox(height: 20),
    ],
    if (widget.area == null || widget.area == SettingsArea.ai) ...[
      _buildAiConnectionSection(context, l10n, colors),
    ],
    if (widget.area == SettingsArea.ai) ...[
      const SizedBox(height: 20),
      LocalEngineProbeSection(
        enabled: _ready && !_isSaving,
        onApply: _applyLocalEngine,
      ),
    ],
    if (widget.area == null || widget.area == SettingsArea.ai) ...[
      const SizedBox(height: 24),
    ],
    if (widget.area == null) ...[
      Text(
        l10n.get('backupDescription'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 16),
    ],
  ];

  Widget _buildNotificationPermissionSection() => Consumer(
    builder: (context, ref, _) {
      final policy = ref.watch(notificationPermissionPolicyProvider);
      final systemSettings = ref.read(systemNotificationSettingsProvider);
      return NotificationPermissionPanel(
        userEnabled: policy.userEnabled,
        onToggleEnabled: (enabled) => ref
            .read(notificationPermissionPolicyProvider.notifier)
            .setEnabled(enabled),
        windowsToastSetting: policy.windowsToastSetting,
        windowsToastEnabled: policy.windowsToastEnabled,
        deniedAfterAttempt: policy.deniedAfterAttempt,
        policyBusy: policy.busy,
        onRefreshPolicy: () => ref
            .read(notificationPermissionPolicyProvider.notifier)
            .refreshOsStatus(),
        onOpenSystemSettings: systemSettings.canOpenSystemSettings
            ? () => ref
                  .read(notificationPermissionPolicyProvider.notifier)
                  .openSystemSettings()
            : null,
        onReadSystemNotifications: ref
            .read(notificationServiceProvider)
            .readSystemNotifications,
        onReadScheduleStatus: ref.read(
          notificationScheduleStatusReaderProvider,
        ),
        onRetryReminders: () =>
            ref.read(remindersProvider.notifier).retryNotificationDelivery(),
      );
    },
  );

  Widget _buildLanguageSection(BuildContext context, AppLocalizations l10n) =>
      _section(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.language_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.get('language'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              decoration: InputDecoration(
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              key: ValueKey('settings-language-$_ready'),
              initialValue: _selectedLang,
              items: const [
                DropdownMenuItem(value: 'zh', child: Text('简体中文')),
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'ja', child: Text('日本語')),
              ],
              onChanged: (val) {
                if (val != null) {
                  _updateState(() {
                    _selectedLang = val;
                    _dirty = _captureDraft() != _savedDraft;
                  });
                }
              },
            ),
          ],
        ),
      );

  Widget _buildAiConnectionSection(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme colors,
  ) => _advancedConnection(
    Container(
      padding: const EdgeInsets.all(16),
      decoration: widget.area == null
          ? BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.outlineVariant),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.memory_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.get('llmConfigTitle'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: Icon(
                  Icons.bolt_rounded,
                  size: 15,
                  color: colors.primary,
                ),
                label: Text(
                  l10n.get('quickDeepSeek'),
                  style: const TextStyle(fontSize: 12),
                ),
                side: BorderSide(color: colors.primary.withValues(alpha: 0.4)),
                onPressed: () => _onProviderChanged(_providers[0]),
              ),
              ActionChip(
                avatar: Icon(
                  Icons.auto_awesome,
                  size: 15,
                  color: colors.tertiary,
                ),
                label: Text(
                  l10n.get('quickGemini'),
                  style: const TextStyle(fontSize: 12),
                ),
                side: BorderSide(color: colors.tertiary.withValues(alpha: 0.4)),
                onPressed: () => _onProviderChanged(_providers[1]),
              ),
              ActionChip(
                avatar: Icon(
                  Icons.download_for_offline_rounded,
                  size: 15,
                  color: colors.secondary,
                ),
                label: Text(
                  l10n.get('ollamaLocal'),
                  style: const TextStyle(fontSize: 12),
                ),
                side: BorderSide(
                  color: colors.secondary.withValues(alpha: 0.4),
                ),
                onPressed: () => _onProviderChanged(_providers[2]),
              ),
            ],
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ModelProvider>(
            isExpanded: true,
            decoration: InputDecoration(
              labelText: l10n.get('presetProvider'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            initialValue: _selectedProvider,
            items: [
              DropdownMenuItem(
                value: null,
                child: Text(l10n.get('customProvider')),
              ),
              ..._providers.map(
                (p) => DropdownMenuItem(
                  value: p,
                  child: Text(
                    p.localizedName(l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: _onProviderChanged,
          ),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('settings-api-key'),
            contextMenuBuilder: buildEditableTextMenu,
            controller: _apiKeyController,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            decoration: InputDecoration(
              labelText: l10n.get('apiKey'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              suffixIcon: IconButton(
                key: const ValueKey('settings-api-key-toggle'),
                tooltip: l10n.get(
                  _obscureApiKey ? 'showApiKey' : 'hideApiKey',
                ),
                icon: Icon(
                  _obscureApiKey
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
                onPressed: () =>
                    _updateState(() => _obscureApiKey = !_obscureApiKey),
              ),
            ),
            obscureText: _obscureApiKey,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 13,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n.get('openOfficialSite'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _buildConsoleLinkChip(
                      'DeepSeek',
                      'https://platform.deepseek.com/api_keys',
                    ),
                    _buildConsoleLinkChip(
                      'Google AI Studio',
                      'https://aistudio.google.com/app/apikey',
                    ),
                    _buildConsoleLinkChip(
                      'OpenAI',
                      'https://platform.openai.com/api-keys',
                    ),
                    _buildConsoleLinkChip(
                      'Moonshot (Kimi)',
                      'https://platform.moonshot.cn/console/api-keys',
                    ),
                    _buildConsoleLinkChip(
                      l10n.get('consoleQwen'),
                      'https://bailian.console.aliyun.com/',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('settings-base-url'),
            contextMenuBuilder: buildEditableTextMenu,
            controller: _baseUrlController,
            onChanged: (value) {
              final normalized = value.trim();
              if (normalized != _lastNormalizedBaseUrl) {
                _lastNormalizedBaseUrl = normalized;
                _apiKeyController.clear();
              }
            },
            decoration: InputDecoration(
              labelText: l10n.get('baseUrl'),
              helperText: l10n.get('aiProfilesUrlHint'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('settings-model-name'),
            contextMenuBuilder: buildEditableTextMenu,
            controller: _modelNameController,
            decoration: InputDecoration(
              labelText: l10n.get('modelNameLabel'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
