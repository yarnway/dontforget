import 'dart:io';
import '../../services/content/owned_material_activity.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../data/database_helper.dart';
import '../../l10n/data_protection_strings.dart';
import '../../providers/providers.dart';
import '../../providers/workspace_drafts_provider.dart';
import '../../services/streaming_backup_service.dart';
import '../../services/backup_file_exporter.dart';
import '../../services/backup_cache_service.dart';
import '../../services/backup_export_name.dart';
import '../../services/backup_export_history.dart';
import '../../services/recovery/runtime_gate.dart';
import '../formatters/byte_size.dart';
import '../formatters/local_date_time.dart';
import '../screens/backup_preview_screen.dart';
import 'credential_status_panel.dart';
import 'editable_text_menu.dart';
import 'ime_composition_guard.dart';

final streamingBackupServiceProvider = Provider<StreamingBackupService>(
  (_) => const StreamingBackupService(),
);
final backupFileExporterProvider = Provider<BackupFileExporter>(
  (_) => const BackupFileExporter(),
);
final backupCacheRootProvider = Provider<Future<Directory> Function()>(
  (ref) => () async {
    final owned = await ref
        .read(databaseHelperProvider)
        .notificationActionQueueDirectory;
    final namespace = sha256
        .convert(utf8.encode(owned.absolute.path))
        .toString()
        .substring(0, 24);
    return Directory(
      p.join(
        (await getTemporaryDirectory()).path,
        'dontforget-backup-cache',
        namespace,
      ),
    );
  },
);
final backupMediaRootProvider = Provider<Future<Directory> Function()>(
  (_) =>
      () async => Directory(
        p.join((await getApplicationDocumentsDirectory()).path, 'media'),
      ),
);

class PortableBackupPanel extends ConsumerStatefulWidget {
  const PortableBackupPanel({super.key});
  @override
  ConsumerState<PortableBackupPanel> createState() =>
      _PortableBackupPanelState();
}

class _PortableBackupPanelState extends ConsumerState<PortableBackupPanel> {
  late final DatabaseHelper _database;
  late final DataGeneration _generation;
  late final RuntimeRecoveryGate _runtime;
  late final RuntimeRecoveryToken _birth;
  bool _busy = false, _encrypt = true;
  bool _obscurePassword = true, _obscureRepeat = true;
  String? _result;
  String? _nameError;
  BackupProgress? _progress;
  BackupControl? _control;
  List<BackupCacheEntry>? _cache;
  final _password = TextEditingController(), _repeat = TextEditingController();
  final _name = TextEditingController();
  bool get _current =>
      mounted && _runtime.isCurrent(_birth) && _database.isCurrent(_generation);
  String t(String key) => protectionText(context, key);
  @override
  void initState() {
    super.initState();
    _database = ref.read(databaseHelperProvider);
    _generation = _database.captureGeneration();
    _runtime = ref.read(runtimeRecoveryGateProvider);
    _birth = _runtime.capture();
  }

  @override
  void dispose() {
    _control?.cancel();
    _password.clear();
    _repeat.clear();
    _password.dispose();
    _repeat.dispose();
    _name.dispose();
    super.dispose();
  }

  void _updateProgress(BackupProgress value) {
    if (_current) setState(() => _progress = value);
  }

  void _start() {
    _control = BackupControl();
    setState(() {
      _busy = true;
      _progress = null;
      _result = null;
    });
  }

  void _message(Object error) {
    if (!_current) return;
    setState(
      () => _result = t(
        error is BackupCancelled
            ? 'cancelled'
            : error is BackupPasswordException
            ? 'passwordError'
            : 'backupFailed',
      ),
    );
  }

  Future<void> _export() async {
    if (!_current || _busy) return;
    if ([
      _name,
      if (_encrypt) ...[_password, _repeat],
    ].any((controller) {
      final range = controller.value.composing;
      return range.isValid && !range.isCollapsed;
    })) {
      setState(() => _result = t('confirmInput'));
      return;
    }
    final String filename;
    try {
      filename = BackupExportName.resolve(_name.text);
      setState(() => _nameError = null);
    } on FormatException catch (error) {
      setState(
        () => _nameError = t(
          error.message == 'name_too_long'
              ? 'backupNameTooLong'
              : 'backupNameInvalid',
        ),
      );
      return;
    }
    String? password;
    if (_encrypt) {
      try {
        StreamingBackupService.validatePassword(_password.text);
        if (_password.text != _repeat.text) {
          throw const BackupPasswordException();
        }
        password = _password.text;
      } catch (_) {
        setState(() => _result = t('passwordMismatch'));
        return;
      }
    }
    FocusScope.of(context).unfocus();
    _start();
    BackupFile? backup;
    try {
      final root = await ref.read(backupCacheRootProvider)();
      if (!_current) return;
      backup = await ref
          .read(streamingBackupServiceProvider)
          .createFile(
            _database,
            _generation,
            root,
            password: password,
            control: _control,
            isCurrent: () => _current,
            onProgress: _updateProgress,
          );
      if (!_current) return;
      _control!.check();
      final location = await ref
          .read(backupFileExporterProvider)
          .save(backup.file, filename);
      if (!_current) return;
      if (location == null) {
        setState(() => _result = t('cancelled'));
        return;
      }
      final details = {
        'name': filename,
        'at': backup.createdAt.toIso8601String(),
        'location': location,
        'media': backup.mediaCount,
        'missing': backup.missingMedia.length,
        'encrypted': backup.encrypted,
        'format': 2,
      };
      var recorded = true;
      try {
        final store = ref.read(workspaceDraftsProvider.notifier);
        final previous = await store.readPersistedKey('lastPortableBackup');
        if (!_current) return;
        await store.compareAndPut(
          'lastPortableBackup',
          previous,
          BackupExportHistory.prepend(details, previous),
        );
      } catch (_) {
        recorded = false;
      }
      if (_current) {
        setState(() => _result = recorded ? t('saved') : t('savedUnrecorded'));
      }
    } catch (error) {
      _message(error);
    } finally {
      if (backup != null) {
        try {
          await const BackupCacheService().release(backup.file);
        } catch (_) {}
      }
      password = null;
      if (mounted) {
        _password.clear();
        _repeat.clear();
      }
      if (_current) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<String?> _askPassword({String? errorMessage}) => showDialog<String>(
    context: context,
    builder: (_) => _RestoreBackupPasswordDialog(errorMessage: errorMessage),
  );
  Future<void> _restore() async {
    if (!_current || _busy) return;
    _start();
    String? password;
    File? preparedSnapshot;
    var openedPreview = false;
    try {
      final chosen = await FilePicker.pickFile(dialogTitle: t('import'));
      if (!_current || chosen?.path == null) return;
      final source = File(chosen!.path!),
          service = ref.read(streamingBackupServiceProvider);
      final needsPassword = await service.needsPassword(source);
      if (!_current) return;
      final root = await ref.read(backupMediaRootProvider)();
      if (!_current) return;
      String? passwordError;
      late File snapshot;
      while (true) {
        if (needsPassword) {
          password = await _askPassword(errorMessage: passwordError);
          if (!_current || password == null) return;
        }
        _control!.check();
        try {
          // Single-pass prepareRestore authenticates every AES-GCM frame,
          // checks every attachment SHA-256, and runs BackupInspector once
          // without repeating the 600,000-iteration PBKDF2 key derivation.
          snapshot = await service.prepareRestore(
            source,
            root,
            password: password,
            control: _control,
            isCurrent: () => _current,
            onProgress: _updateProgress,
          );
          break;
        } on BackupPasswordException {
          if (!needsPassword || !_current) rethrow;
          passwordError = t('passwordError');
          if (_current) {
            setState(() => _progress = null);
          }
        }
      }
      preparedSnapshot = snapshot;
      if (!mounted || !_current) return;
      // Password is no longer needed once the private, verified restore copy exists.
      password = null;
      openedPreview = true;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BackupPreviewScreen(
            pickPath: () => Future.value(snapshot.path),
            inspectOnOpen: true,
            sourceDisplayName: chosen.name,
          ),
        ),
      );
    } catch (error) {
      _message(error);
    } finally {
      if (preparedSnapshot != null) {
        OwnedMaterialActivity.release(preparedSnapshot);
        // If this panel was disposed/superseded before opening preview, remove
        // the freshly extracted import-* directory immediately instead of
        // stranding up to 2 GiB on disk for the 24h cleanup retention window.
        if (!openedPreview) {
          try {
            final dir = preparedSnapshot.parent;
            if (await dir.exists()) {
              await dir.delete(recursive: true);
            }
          } catch (_) {}
        }
      }
      password = null;
      if (_current) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _inspectCache() async {
    if (!_current || _busy) return;
    _start();
    try {
      final root = await ref.read(backupCacheRootProvider)();
      final entries = await const BackupCacheService().inspect(root);
      if (_current) setState(() => _cache = entries);
    } catch (error) {
      _message(error);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _clearCache() async {
    if (!_current || _busy || _cache == null || _cache!.isEmpty) return;
    final entries = List<BackupCacheEntry>.from(_cache!);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('cacheConfirm')),
        content: Text(
          '${entries.length} · ${_size(entries.fold<int>(0, (n, e) => n + e.bytes))}\n${t('cacheHint')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('cacheClear')),
          ),
        ],
      ),
    );
    if (!_current || confirm != true) return;
    _start();
    try {
      final root = await ref.read(backupCacheRootProvider)();
      await const BackupCacheService().clearSelected(
        root,
        entries,
        isCurrent: () => _current,
      );
      if (_current) setState(() => _cache = []);
    } catch (_) {
      if (_current) setState(() => _result = t('cacheChanged'));
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _showDetails(String title, String text) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: SelectableText(text)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('close')),
        ),
      ],
    ),
  );

  Future<void> _showHistory(
    List<Map<String, dynamic>> entries,
    Object? expected,
  ) async {
    if (!_current || _busy) return;
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('backup-history-dialog'),
        title: Text(t('backupHistory')),
        content: SizedBox(
          width: 560,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .6,
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final name = entry['name'] as String? ?? t('backupTitle');
                return ListTile(
                  key: ValueKey('backup-history-entry-$index'),
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  title: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    formatLocalDateTime(DateTime.parse(entry['at'] as String)),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _showDetails(
                    t('backupLocation'),
                    '$name\n${entry['location']}',
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          if (BackupExportHistory.supportsEditing(expected))
            TextButton(
              key: const ValueKey('backup-history-clear'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(t('backupHistoryClear')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('close')),
          ),
        ],
      ),
    );
    if (!mounted || !_current || _busy || clear != true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('backupHistoryClear')),
        content: Text(t('backupHistoryClearHint')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('cancel')),
          ),
          TextButton(
            key: const ValueKey('backup-history-confirm-clear'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('backupHistoryConfirmClear')),
          ),
        ],
      ),
    );
    if (!_current || _busy || confirmed != true) return;
    setState(() => _busy = true);
    var message = 'backupHistoryCleared';
    try {
      await ref
          .read(workspaceDraftsProvider.notifier)
          .compareAndPut('lastPortableBackup', expected, null);
    } catch (_) {
      message = 'backupHistoryClearFailed';
    } finally {
      if (_current) {
        setState(() {
          _busy = false;
          _result = t(message);
        });
      }
    }
  }

  static String _size(int value) => formatByteSize(value, fractionDigits: 1);
  @override
  Widget build(BuildContext context) {
    final raw = ref.watch(
      workspaceDraftsProvider.select((d) => d['lastPortableBackup']),
    );
    // Read already-mounted workspace providers without triggering lazy
    // RemindersNotifier / NotificationService startup in isolated contexts.
    final taskTotal = ref.exists(remindersProvider)
        ? ref.watch(remindersProvider.select((list) => list.length))
        : null;
    final mediaTotal = ref.exists(mediaRecordsProvider)
        ? ref.watch(mediaRecordsProvider.select((list) => list.length))
        : null;
    final history = BackupExportHistory.read(raw);
    final last = history.firstOrNull;
    final lastAt = last == null ? null : DateTime.tryParse('${last['at']}');
    final daysSinceBackup = lastAt == null
        ? null
        : DateTime.now().difference(lastAt.toLocal()).inDays;
    final backupRecencyLabel = daysSinceBackup == null
        ? t('backupNeverExported')
        : daysSinceBackup <= 0
        ? t('backupToday')
        : t('backupDaysAgo').replaceAll('{days}', '$daysSinceBackup');
    final backupStale = daysSinceBackup == null || daysSinceBackup >= 14;
    final colors = Theme.of(context).colorScheme;
    Widget summaryChip(IconData icon, String text, {bool highlight = false}) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: highlight
                ? colors.secondaryContainer.withValues(alpha: 0.72)
                : colors.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: highlight
                    ? colors.onSecondaryContainer
                    : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: highlight
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
    Widget card(Key key, List<Widget> children) => Card.outlined(
      key: key,
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
    final name = last == null
        ? null
        : BackupExportName.display(last['name']) ??
              BackupExportName.fromLocation(last['location'] as String) ??
              t('backupTitle');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const CredentialStatusPanel(),
        const SizedBox(height: 16),
        card(const ValueKey('backup-main-card'), [
          Row(
            children: [
              Expanded(
                child: Text(
                  t('backupTitle'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const ValueKey('backup-help'),
                tooltip: t('backupHelp'),
                onPressed: _busy
                    ? null
                    : () => _showDetails(t('backupHelp'), t('backupHint')),
                icon: const Icon(Icons.info_outline_rounded),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            key: const ValueKey('backup-workspace-summary'),
            spacing: 8,
            runSpacing: 6,
            children: [
              if (taskTotal != null)
                summaryChip(
                  Icons.checklist_rounded,
                  '${t('taskCount')} $taskTotal',
                ),
              if (mediaTotal != null)
                summaryChip(
                  Icons.attach_file_rounded,
                  '${t('mediaCount')} $mediaTotal',
                ),
              summaryChip(
                backupStale
                    ? Icons.shield_outlined
                    : Icons.verified_user_outlined,
                backupRecencyLabel,
                highlight: !backupStale,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('backup-name'),
            controller: _name,
            enabled: !_busy,
            maxLength:
                BackupExportName.maxCharacters +
                BackupExportName.extension.length,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: t('backupName'),
              hintText: t('backupNameAuto'),
              counterText: '',
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            key: const ValueKey('backup-encryption'),
            contentPadding: EdgeInsets.zero,
            title: Text(t('encrypt')),
            value: _encrypt,
            onChanged: _busy
                ? null
                : (v) => setState(() {
                    _encrypt = v;
                    _password.clear();
                    _repeat.clear();
                  }),
          ),
          if (_encrypt) ...[
            Text(
              t('passwordHint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('backup-password'),
              controller: _password,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              contextMenuBuilder: buildEditableTextMenu,
              textInputAction: TextInputAction.next,
              enabled: !_busy,
              maxLength: 1024,
              decoration: InputDecoration(
                labelText: t('password'),
                suffixIcon: IconButton(
                  key: const ValueKey('backup-password-toggle'),
                  tooltip: t(_obscurePassword ? 'showPassword' : 'hidePassword'),
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('backup-password-repeat'),
              controller: _repeat,
              obscureText: _obscureRepeat,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              contextMenuBuilder: buildEditableTextMenu,
              textInputAction: TextInputAction.done,
              onSubmitted: _busy ? null : (_) => _export(),
              enabled: !_busy,
              maxLength: 1024,
              decoration: InputDecoration(
                labelText: t('passwordAgain'),
                suffixIcon: IconButton(
                  key: const ValueKey('backup-password-repeat-toggle'),
                  tooltip: t(_obscureRepeat ? 'showPassword' : 'hidePassword'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _obscureRepeat = !_obscureRepeat),
                  icon: Icon(
                    _obscureRepeat
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('backup-export'),
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.save_alt),
            label: Text(t('export')),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('backup-import'),
            onPressed: _busy ? null : _restore,
            icon: const Icon(Icons.restore),
            label: Text(t('import')),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _progress?.fraction,
              semanticsLabel: t('backupProgress'),
            ),
            if (_progress != null)
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(t(_progress!.stage)),
              ),
            TextButton(
              key: const ValueKey('backup-cancel'),
              onPressed: () => _control?.cancel(),
              child: Text(t('cancel')),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 12),
            Semantics(
              container: true,
              liveRegion: true,
              child: SelectableText(
                _result!,
                key: const ValueKey('backup-result'),
              ),
            ),
          ],
        ]),
        if (last != null) ...[
          const SizedBox(height: 16),
          card(const ValueKey('backup-last-card'), [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t('lastBackup'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey('backup-location'),
                  tooltip: t('backupLocation'),
                  onPressed: _busy
                      ? null
                      : () => _showDetails(
                          t('backupLocation'),
                          '$name\n${last['location']}',
                        ),
                  icon: const Icon(Icons.folder_open_outlined),
                ),
              ],
            ),
            Text(
              name!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              key: const ValueKey('backup-last-name'),
            ),
            const SizedBox(height: 8),
            Text(
              formatLocalDateTime(DateTime.parse(last['at'] as String)),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                if (last['encrypted'] is bool)
                  Text(
                    t(
                      last['encrypted'] == true
                          ? 'encryptedBackup'
                          : 'plainBackup',
                    ),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                if (last['media'] is int && (last['media'] as int) >= 0)
                  Text('${t('mediaCount')}: ${last['media']}'),
                if (last['missing'] is int && (last['missing'] as int) > 0)
                  Text(
                    '${t('missingMedia')}: ${last['missing']}',
                    style: TextStyle(color: colors.error),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('backup-history'),
                onPressed: _busy ? null : () => _showHistory(history, raw),
                icon: const Icon(Icons.history_rounded),
                label: Text('${t('backupHistory')} (${history.length})'),
              ),
            ),
          ]),
        ],
        const SizedBox(height: 16),
        card(const ValueKey('backup-cache-card'), [
          Text(t('cache'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(t('cacheHint'), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              TextButton(
                key: const ValueKey('backup-cache-inspect'),
                onPressed: _busy ? null : _inspectCache,
                child: Text(t('cacheCheck')),
              ),
              if (_cache != null && _cache!.isNotEmpty)
                TextButton(
                  key: const ValueKey('backup-cache-clear'),
                  onPressed: _busy ? null : _clearCache,
                  child: Text(t('cacheClear')),
                ),
            ],
          ),
          if (_cache != null)
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                _cache!.isEmpty
                    ? t('cacheEmpty')
                    : '${_cache!.length} · ${_size(_cache!.fold<int>(0, (n, e) => n + e.bytes))}',
              ),
            ),
        ]),
      ],
    );
  }
}

class _RestoreBackupPasswordDialog extends StatefulWidget {
  const _RestoreBackupPasswordDialog({this.errorMessage});
  final String? errorMessage;
  @override
  State<_RestoreBackupPasswordDialog> createState() =>
      _RestoreBackupPasswordDialogState();
}

class _RestoreBackupPasswordDialogState
    extends State<_RestoreBackupPasswordDialog> {
  final _controller = TextEditingController();
  bool _obscure = true;
  @override
  void dispose() {
    _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (isImeComposing(_controller)) return;
    Navigator.pop(context, _controller.text);
  }

  @override
  Widget build(BuildContext context) {
    String t(String k) => protectionText(context, k);
    return AlertDialog(
      title: Text(t('unlock')),
      content: TextField(
        key: const ValueKey('restore-password'),
        controller: _controller,
        autofocus: true,
        obscureText: _obscure,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        contextMenuBuilder: buildEditableTextMenu,
        maxLength: 1024,
        decoration: InputDecoration(
          labelText: t('password'),
          errorText: widget.errorMessage,
          suffixIcon: IconButton(
            key: const ValueKey('restore-password-toggle'),
            tooltip: t(_obscure ? 'showPassword' : 'hidePassword'),
            onPressed: () => setState(() => _obscure = !_obscure),
            icon: Icon(
              _obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(t('continue')),
        ),
      ],
    );
  }
}
