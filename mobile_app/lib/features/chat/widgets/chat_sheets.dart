import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../models/chat_models.dart';

/// Selected option inside the `+` composer sheet.
enum NeoComposerSheetAction {
  uploadDocument,
  uploadPhotoOrCamera,
  aiModelSettings,
}

/// Opens the Obsidian-and-Amber `+` action modal bottom sheet with three options:
/// Upload Document, Upload Photo / Camera, and AI Model Settings.
Future<NeoComposerSheetAction?> showNeoComposerMenuSheet(
  BuildContext context, {
  required String activeModelLabel,
}) {
  return showModalBottomSheet<NeoComposerSheetAction>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    sheetAnimationStyle: NeoMotion.sheetAnimationStyle,
    builder: (BuildContext sheetContext) {
      return _NeoSheetShell(
        title: 'NEO Assistant Actions',
        subtitle: 'Attach files or tune the active AI model',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _SheetActionTile(
              icon: Icons.description_outlined,
              title: 'Upload Document (PDF / TXT / DOC)',
              subtitle: 'Pick a document from your device to summarize or analyze',
              onTap: () => Navigator.of(sheetContext)
                  .pop(NeoComposerSheetAction.uploadDocument),
            ),
            const SizedBox(height: 10),
            _SheetActionTile(
              icon: Icons.photo_camera_outlined,
              title: 'Upload Photo / Camera',
              subtitle: 'Take a fresh photo or choose an image from your gallery',
              onTap: () => Navigator.of(sheetContext)
                  .pop(NeoComposerSheetAction.uploadPhotoOrCamera),
            ),
            const SizedBox(height: 10),
            _SheetActionTile(
              icon: Icons.tune_rounded,
              title: 'AI Model Settings',
              subtitle: 'Active model: $activeModelLabel',
              onTap: () => Navigator.of(sheetContext)
                  .pop(NeoComposerSheetAction.aiModelSettings),
            ),
          ],
        ),
      );
    },
  );
}

/// Lets the user choose between Camera or Photo Gallery for `image_picker`.
Future<ImageSource?> showNeoImageSourceSheet(BuildContext context) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: NeoMotion.sheetAnimationStyle,
    builder: (BuildContext sheetContext) {
      return _NeoSheetShell(
        title: 'Upload Photo / Camera',
        subtitle: 'Select where to pick your image from',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _SheetActionTile(
              icon: Icons.camera_alt_outlined,
              title: 'Take Photo',
              subtitle: 'Capture a photo directly with your camera',
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            const SizedBox(height: 10),
            _SheetActionTile(
              icon: Icons.photo_library_outlined,
              title: 'Choose from Gallery',
              subtitle: 'Pick an existing image from your device photos',
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
          ],
        ),
      );
    },
  );
}

/// Opens the AI Model Settings selector bottom sheet allowing switching or removing/clearing
/// the active model selection without offline downloads.
Future<void> showNeoModelSettingsSheet(
  BuildContext context, {
  required String? selectedModelId,
  required ValueChanged<String?> onSelectModel,
  VoidCallback? onOpenSmartSchedule,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    sheetAnimationStyle: NeoMotion.sheetAnimationStyle,
    builder: (BuildContext sheetContext) {
      final ColorScheme colorScheme = Theme.of(sheetContext).colorScheme;
      final TextTheme textTheme = Theme.of(sheetContext).textTheme;
      final bool isDark = Theme.of(sheetContext).brightness == Brightness.dark;
      final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;
      final bool hasCustomSelection =
          selectedModelId != null && selectedModelId.trim().isNotEmpty;

      return _NeoSheetShell(
        title: 'AI Model Settings',
        subtitle: 'Switch active backend model or clear your override',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ...kNeoAiModelOptions.map((NeoAiModelOption option) {
              final bool isSelected = selectedModelId == option.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: isSelected
                      ? accent.withValues(alpha: isDark ? 0.14 : 0.10)
                      : (isDark
                          ? NeoColors.darkSurfaceContainer
                          : colorScheme.surfaceContainerLow),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      onSelectModel(option.id);
                      Navigator.of(sheetContext).pop();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected
                              ? accent.withValues(alpha: 0.78)
                              : colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: isSelected
                                ? accent
                                : colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  option.label,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  option.description,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: hasCustomSelection
                    ? () {
                        onSelectModel(null);
                        Navigator.of(sheetContext).pop();
                      }
                    : null,
                icon: const Icon(Icons.layers_clear_rounded, size: 18),
                label: Text(
                  hasCustomSelection
                      ? 'Remove Active Model (Use Server Default)'
                      : 'Using Server Default Model',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      hasCustomSelection ? colorScheme.error : colorScheme.onSurfaceVariant,
                  side: BorderSide(
                    color: hasCustomSelection
                        ? colorScheme.error.withValues(alpha: 0.55)
                        : colorScheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            if (onOpenSmartSchedule != null) ...<Widget>[
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Health & Wellness',
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _SheetActionTile(
                icon: Icons.bedtime_outlined,
                title: 'Smart Schedule',
                subtitle: 'Bedtime reminders, health routines & optional sleep lock',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onOpenSmartSchedule();
                },
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _NeoSheetShell extends StatefulWidget {
  const _NeoSheetShell({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  State<_NeoSheetShell> createState() => _NeoSheetShellState();
}

class _NeoSheetShellState extends State<_NeoSheetShell> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          decoration: BoxDecoration(
            color: isDark ? NeoColors.darkSurfaceLow : colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: accent.withValues(alpha: isDark ? 0.35 : 0.25),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                blurRadius: 28,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  const NeoEmblemView(
                    size: 32,
                    glowIntensity: 0.14,
                    showBorder: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.title,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.subtitle,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  child: widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;

    return Material(
      color: isDark
          ? NeoColors.darkSurfaceContainer
          : colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Icon(icon, size: 20, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
