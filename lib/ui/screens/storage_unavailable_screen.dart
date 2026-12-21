import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Standalone startup failure surface: deliberately outside ProviderScope.
class StorageUnavailableScreen extends StatefulWidget {
  const StorageUnavailableScreen({
    super.key,
    required this.busy,
    required this.onExit,
    this.diagnosticCode,
    this.onUsePortableDirectory,
  });
  final bool busy;
  final VoidCallback onExit;
  final String? diagnosticCode;
  final Future<void> Function()? onUsePortableDirectory;

  @override
  State<StorageUnavailableScreen> createState() =>
      _StorageUnavailableScreenState();
}

class _StorageUnavailableScreenState extends State<StorageUnavailableScreen> {
  bool _switchingPortable = false;
  String? _portableSwitchError;

  Future<void> _handlePortableSwitch() async {
    final callback = widget.onUsePortableDirectory;
    if (callback == null || _switchingPortable) return;
    setState(() {
      _switchingPortable = true;
      _portableSwitchError = null;
    });
    try {
      await callback();
    } catch (_) {
      if (mounted) {
        setState(() {
          _portableSwitchError =
              '便携数据目录初始化失败，请检查当前目录写权限。\n'
              'Unable to initialize portable folder. Check folder write permissions.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _switchingPortable = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: ThemeMode.system,
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.storage_outlined, size: 40),
                  const SizedBox(height: 20),
                  Text(
                    widget.busy ? '数据正在使用中' : '暂时无法打开本地数据',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.busy
                        ? 'Local data is in use · ローカルデータは使用中です'
                        : 'Unable to open local data · ローカルデータを開けません',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.busy
                        ? '请先退出另一份“别忘了”，再重新打开。\n'
                              'Quit the other DontForget instance, then reopen this app.\n'
                              '別の DontForget を終了してから、もう一度開いてください。'
                        : '应用已停止加载任务和安排提醒。恢复记录与回退文件已保留，请检查存储状态后重新启动；不要删除这些文件。\n'
                              'Startup is paused. Recovery evidence is preserved. Check local storage before restarting.\n'
                              '起動を一時停止しました。復旧記録は保持されています。ストレージ状態を確認して再起動してください。',
                  ),
                  if (!widget.busy &&
                      widget.diagnosticCode != null &&
                      widget.diagnosticCode!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SelectableText(
                      '诊断码 / Diagnostic code: ${widget.diagnosticCode}',
                      key: const ValueKey('storage-diagnostic-code'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: Colors.grey,
                      ),
                    ),
                  ],
                  if (_portableSwitchError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _portableSwitchError!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.red.shade700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton(
                        onPressed: _switchingPortable ? null : widget.onExit,
                        child: const Text('退出 / Exit / 終了'),
                      ),
                      if (!widget.busy &&
                          widget.onUsePortableDirectory != null)
                        OutlinedButton.icon(
                          key: const ValueKey('storage-use-portable-button'),
                          onPressed: _switchingPortable
                              ? null
                              : _handlePortableSwitch,
                          icon: _switchingPortable
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.folder_special_outlined),
                          label: const Text(
                            '改用便携目录启动 / Use Portable Folder',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
