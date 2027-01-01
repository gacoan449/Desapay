import 'package:flutter/material.dart';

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
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
              Text('Mode & penggunaan',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  )),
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
                        child: Text(entry.key,
                            style: TextStyle(color: tokens.textSecondary)),
                      ),
                      Text(entry.value,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          )),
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
    required String autonomyMode,
    required String chatMode,
    required bool showAgentActions,
    required ValueChanged<String> onAutonomyChanged,
    required ValueChanged<String> onChatModeChanged,
    required VoidCallback onPickAttachment,
    required VoidCallback onChooseRepository,
    required VoidCallback onChooseBranch,
    required VoidCallback onOpenPlugins,
    required VoidCallback onOpenModelPicker,
  }) {
    final tokens = SahabatThemeTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  MediaQuery.viewInsetsOf(sheetContext).bottom + 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SheetDragHandle(tokens: tokens),
                    const SizedBox(height: 10),
                    _SheetActionTile(
                      icon: Icons.attach_file_rounded,
                      title: 'Lampirkan file atau foto',
                      tokens: tokens,
                      onTap: () => openAction(onPickAttachment),
                    ),
                    if (showAgentActions) ...[
                      _SheetActionTile(
                        icon: Icons.folder_outlined,
                        title: 'Pilih repository',
                        tokens: tokens,
                        onTap: () => openAction(onChooseRepository),
                      ),
                      _SheetActionTile(
                        icon: Icons.account_tree_outlined,
                        title: 'Pilih branch',
                        tokens: tokens,
                        onTap: () => openAction(onChooseBranch),
                      ),
                      const SizedBox(height: 8),
                      _SegmentedSettingTile(
                        icon: Icons.tune_rounded,
                        title: 'Otonomi',
                        options: const [('ask', 'Tanya'), ('review', 'Tinjau')],
                        selectedValue: activeAutonomy,
                        tokens: tokens,
                        onSelected: (value) {
                          refreshSheet(() => activeAutonomy = value);
                          onAutonomyChanged(value);
                        },
                      ),
                    ],
                    const SizedBox(height: 8),
                    _SegmentedSettingTile(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: 'Mode obrolan',
                      options: const [('santai', 'Santai'), ('coding', 'Coding')],
                      selectedValue: activeMode,
                      tokens: tokens,
                      onSelected: (value) {
                        refreshSheet(() => activeMode = value);
                        onChatModeChanged(value);
                      },
                    ),
                    const SizedBox(height: 8),
                    _SheetActionTile(
                      icon: Icons.extension_outlined,
                      title: 'Status plugin',
                      tokens: tokens,
                      onTap: () => openAction(onOpenPlugins),
                    ),
                    _SheetActionTile(
                      icon: Icons.tune_rounded,
                      title: 'Model dan konteks',
                      tokens: tokens,
                      onTap: () => openAction(onOpenModelPicker),
                    ),
                  ],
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

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    required this.icon,
    required this.title,
    required this.tokens,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final SahabatThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(icon, color: tokens.textSecondary, size: 21),
        title: Text(
          title,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        onTap: onTap,
      );
}

class _SegmentedSettingTile extends StatelessWidget {
  const _SegmentedSettingTile({
    required this.icon,
    required this.title,
    required this.options,
    required this.selectedValue,
    required this.tokens,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final List<(String, String)> options;
  final String selectedValue;
  final SahabatThemeTokens tokens;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: tokens.textSecondary, size: 21),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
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
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selectedValue == option.$1
                                ? Colors.transparent
                                : tokens.borderHairline,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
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
