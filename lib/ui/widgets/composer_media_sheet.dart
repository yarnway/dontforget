import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/home_controller.dart';

void showComposerMediaOptionsSheet(
  BuildContext context,
  HomeController controller,
) {
  final l10n = AppLocalizations.of(context);

  showModalBottomSheet<void>(
    context: context,
    builder: (sheetCtx) {
      final theme = Theme.of(sheetCtx);
      final colors = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final videoAccent = isDark
          ? const Color(0xFF9FB8FF)
          : const Color(0xFF3949AB);
      final options =
          <({IconData icon, Color color, String label, VoidCallback onTap})>[
            if (Platform.isAndroid || Platform.isIOS)
              (
                icon: Icons.camera_alt_outlined,
                color: colors.primary,
                label: l10n.get('takePhoto'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  controller.processImageWithSource(ImageSource.camera);
                },
              ),
            (
              icon: Icons.photo_library_outlined,
              color: colors.secondary,
              label: l10n.get('galleryPhoto'),
              onTap: () {
                Navigator.pop(sheetCtx);
                controller.processImageWithSource(ImageSource.gallery);
              },
            ),
            (
              icon: Icons.snippet_folder_outlined,
              color: colors.tertiary,
              label: l10n.get('importFile'),
              onTap: () {
                Navigator.pop(sheetCtx);
                controller.processFile();
              },
            ),
            (
              icon: Icons.video_collection_outlined,
              color: videoAccent,
              label: l10n.get('uploadVideo'),
              onTap: () {
                Navigator.pop(sheetCtx);
                controller.processVideo();
              },
            ),
          ];

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: LayoutBuilder(
            builder: (ctx, bounds) {
              final textScale = MediaQuery.textScalerOf(ctx).scale(1);
              final useGrid =
                  options.length > 3 &&
                  (bounds.maxWidth < 360 || textScale > 1.35);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: colors.outlineVariant.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Semantics(
                    header: true,
                    child: Text(
                      l10n.get('uploadMaterial'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.get('uploadMaterialDesc'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (useGrid)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            for (final opt in options.take(2))
                              Expanded(child: _MediaOptionTile(option: opt)),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            for (final opt in options.skip(2))
                              Expanded(child: _MediaOptionTile(option: opt)),
                          ],
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        for (final opt in options)
                          Expanded(child: _MediaOptionTile(option: opt)),
                      ],
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_outlined,
                        size: 14,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.get('uploadMaterialFormats'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

class _MediaOptionTile extends StatelessWidget {
  const _MediaOptionTile({required this.option});

  final ({IconData icon, Color color, String label, VoidCallback onTap}) option;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: option.label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: colors.surfaceContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colors.outlineVariant.withValues(
                alpha: isDark ? 0.42 : 0.56,
              ),
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: option.onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              constraints: const BoxConstraints(minHeight: 88),
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: option.color.withValues(
                          alpha: isDark ? 0.18 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(option.icon, color: option.color, size: 22),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      option.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: colors.onSurface,
                      ),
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
}
