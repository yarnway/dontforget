import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/shortcuts_strings.dart';
import '../../services/platform_shortcuts.dart';
import '../theme/app_theme.dart';

/// Responsive, platform-aware cheat sheet for desktop keyboard shortcuts and
/// offline smart-capture syntax.
class KeyboardShortcutsDialog extends StatelessWidget {
  const KeyboardShortcutsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => const KeyboardShortcutsDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final lang = loc.locale.languageCode;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final platform = theme.platform;
    String t(String key) => shortcutsText(lang, key);
    String combo(String key) => PlatformShortcuts.formatCombo(platform, key);
    final mod = PlatformShortcuts.primaryModifier(platform);

    final sections = <({String title, IconData icon, List<(String, String)> rows})>[
      (
        title: t('sectionNav'),
        icon: Icons.explore_outlined,
        rows: [
          (combo('K'), t('cmdPalette')),
          ('${combo('F')} / /', t('searchTasks')),
          ('1 – 4', t('switchViews')),
          ('Esc', t('closeOverlay')),
        ],
      ),
      (
        title: t('sectionWorkflow'),
        icon: Icons.bolt_rounded,
        rows: [
          ('N / ${combo('N')}', t('newCapture')),
          ('F', t('focusMode')),
          ('U', t('priorityScan')),
          ('B', t('dashboard')),
          ('R / G / C', t('studyReview')),
          ('E', t('exportCsv')),
        ],
      ),
      (
        title: t('sectionSyntax'),
        icon: Icons.auto_awesome_outlined,
        rows: [
          (t('starterTimeLabel'), t('syntaxTime')),
          ('@ / # / !1', t('syntaxMeta')),
          ('is:overdue / has:media', t('syntaxOperators')),
          ('- [ ]', t('syntaxChecklist')),
          ('$mod + / - / 0', t('uiZoom')),
          (',', t('openSettings')),
          ('?', t('showHelp')),
        ],
      ),
    ];

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          key: const ValueKey('keyboard-shortcuts-dialog'),
          insetPadding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 580),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
                child: Row(
                  children: [
                    if (MediaQuery.textScalerOf(context).scale(14) <= 18.2) ...[
                      ExcludeSemantics(
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.keyboard_command_key_rounded,
                            size: 19,
                            color: colors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        t('title'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('keyboard-shortcuts-close'),
                      tooltip: loc.get('close'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                  children: [
                    Text(
                      t('subtitle'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < sections.length; i++) ...[
                      if (i > 0) const SizedBox(height: 16),
                      _ShortcutSection(
                        title: sections[i].title,
                        icon: sections[i].icon,
                        rows: sections[i].rows,
                      ),
                    ],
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

class _ShortcutSection extends StatelessWidget {
  const _ShortcutSection({
    required this.title,
    required this.icon,
    required this.rows,
  });

  final String title;
  final IconData icon;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: colors.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colors.outlineVariant.withValues(
                alpha: isDark ? 0.36 : 0.48,
              ),
            ),
          ),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: colors.outlineVariant.withValues(alpha: 0.35),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final narrow = constraints.maxWidth < 310;
                      final keycap = _ShortcutKeycap(label: rows[i].$1);
                      final desc = Text(
                        rows[i].$2,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      );
                      if (narrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            desc,
                            const SizedBox(height: 6),
                            keycap,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: desc),
                          const SizedBox(width: 12),
                          Flexible(flex: 0, child: keycap),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ShortcutKeycap extends StatelessWidget {
  const _ShortcutKeycap({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.78),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: isDark ? 0.3 : 0.08),
            offset: const Offset(0, 1.5),
            blurRadius: 0,
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          fontFeatures: AppTheme.tabularFigures,
          color: colors.onSurface,
        ),
      ),
    );
  }
}
