import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ai_engine/theme/sahabat_theme_tokens.dart';

class SahabatSheets {
  static Future<void> showContext(
    BuildContext context, {
    required String tier,
    required String model,
    required int contextCount,
    required int remaining,
  }) {
    final tokens = SahabatThemeTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SheetDragHandle(tokens: tokens),
              const SizedBox(height: 18),
              Text(
                'Mode & penggunaan',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              for (final entry in {
                'Paket': tier,
                'Model': model,
                'Konteks': '$contextCount pesan',
                'Sisa harian': remaining.toString(),
              }.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.key,
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      ),
                      Text(
                        entry.value,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static Future<void> showComposerOptions({
    required BuildContext context,
    required Listenable controller,
    required String autonomyMode,
    required String chatMode,
    required String activeBranch,
    required bool showAgentActions,
    required ValueChanged<String> onAutonomyChanged,
    required ValueChanged<String> onChatModeChanged,
    required VoidCallback onPickPhoto,
    required VoidCallback onTakePhoto,
    required VoidCallback onPickFile,
    required VoidCallback onChooseRepository,
    required VoidCallback onChooseBranch,
    required VoidCallback onOpenPlugins,
  }) {
    final tokens = SahabatThemeTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      elevation: 0,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        var activeAutonomy = autonomyMode;
        var activeMode = chatMode == 'coding' ? 'coding' : 'santai';
        return StatefulBuilder(
          builder: (sheetContext, refreshSheet) {
            void openAction(VoidCallback action) {
              Navigator.of(sheetContext).pop();
              action();
            }

            final settings = ListenableBuilder(
              listenable: controller,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SegmentedSettingTile(
                    icon: Icons.swap_horiz_rounded,
                    title: 'Otonomi',
                    subtitle: activeAutonomy == 'review'
                        ? 'Saat ini: Tinjau sebelum aksi'
                        : 'Saat ini: Tanya sebelum aksi',
                    options: const [('ask', 'Tanya'), ('review', 'Tinjau')],
                    selectedValue: activeAutonomy,
                    tokens: tokens,
                    onSelected: (value) {
                      HapticFeedback.selectionClick();
                      refreshSheet(() => activeAutonomy = value);
                      onAutonomyChanged(value);
                    },
                  ),
                  const SizedBox(height: 8),
                  _SegmentedSettingTile(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'Mode obrolan',
                    subtitle: activeMode == 'coding'
                        ? 'Saat ini: Coding'
                        : 'Saat ini: Santai',
                    options: const [('santai', 'Santai'), ('coding', 'Coding')],
                    selectedValue: activeMode,
                    tokens: tokens,
                    onSelected: (value) {
                      HapticFeedback.selectionClick();
                      refreshSheet(() => activeMode = value);
                      onChatModeChanged(value);
                    },
                  ),
                  const SizedBox(height: 8),
                  _SheetActionTile(
                    icon: Icons.account_tree_outlined,
                    title: 'Branch aktif',
                    subtitle: activeBranch.isEmpty
                        ? 'Pilih branch GitHub'
                        : '$activeBranch (tap untuk ganti)',
                    tokens: tokens,
                    onTap: () => openAction(onChooseBranch),
                  ),
                  const SizedBox(height: 4),
                  _SheetActionTile(
                    icon: Icons.extension_outlined,
                    title: 'Status plugin',
                    subtitle: 'Cek koneksi tool & web search',
                    tokens: tokens,
                    onTap: () => openAction(onOpenPlugins),
                  ),
                ],
              ),
            );

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * .88,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    0,
                    10,
                    0,
                    MediaQuery.viewInsetsOf(sheetContext).bottom + 14,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SheetDragHandle(tokens: tokens),
                      const SizedBox(height: 14),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            _SheetActionCard(
                              icon: Icons.photo_outlined,
                              label: 'Foto',
                              tokens: tokens,
                              onTap: () => openAction(onPickPhoto),
                            ),
                            const SizedBox(width: 10),
                            _SheetActionCard(
                              icon: Icons.photo_camera_outlined,
                              label: 'Kamera',
                              tokens: tokens,
                              onTap: () => openAction(onTakePhoto),
                            ),
                            const SizedBox(width: 10),
                            _SheetActionCard(
                              icon: Icons.attach_file_rounded,
                              label: 'File',
                              tokens: tokens,
                              onTap: () => openAction(onPickFile),
                            ),
                            if (showAgentActions) ...[
                              const SizedBox(width: 10),
                              _SheetActionCard(
                                icon: Icons.folder_outlined,
                                label: 'Repo',
                                tokens: tokens,
                                onTap: () => openAction(onChooseRepository),
                              ),
                            ],
                            const SizedBox(width: 10),
                            _SheetActionCard(
                              icon: Icons.account_tree_outlined,
                              label: 'Branch',
                              tokens: tokens,
                              onTap: () => openAction(onChooseBranch),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: settings,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _SheetDragHandle extends StatelessWidget {
  const _SheetDragHandle({required this.tokens});
  final SahabatThemeTokens tokens;

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: tokens.textSecondary.withOpacity(.35),
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      );
}

class _SheetActionCard extends StatelessWidget {
  const _SheetActionCard({
    required this.icon,
    required this.label,
    required this.tokens,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final SahabatThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            width: 82,
            height: 82,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: tokens.textPrimary, size: 25),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    required this.icon,
    required this.title,
    required this.tokens,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final SahabatThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        minLeadingWidth: 30,
        leading: Icon(icon, color: tokens.textSecondary, size: 24),
        title: Text(
          title,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 15.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              ),
        onTap: onTap,
      );
}

class _SegmentedSettingTile extends StatelessWidget {
  const _SegmentedSettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.options,
    required this.selectedValue,
    required this.tokens,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<(String, String)> options;
  final String selectedValue;
  final SahabatThemeTokens tokens;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: tokens.textSecondary, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                for (final option in options)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: option == options.first ? 8 : 0,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        decoration: BoxDecoration(
                          color: selectedValue == option.$1
                              ? tokens.chipActiveBg
                              : tokens.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: selectedValue == option.$1
                                ? Colors.transparent
                                : tokens.borderHairline,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => onSelected(option.$1),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Center(
                              child: Text(
                                option.$2,
                                style: TextStyle(
                                  color: selectedValue == option.$1
                                      ? tokens.chipActiveText
                                      : tokens.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
}
