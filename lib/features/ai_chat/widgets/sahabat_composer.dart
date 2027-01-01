import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ai_engine/theme/sahabat_theme_tokens.dart';

class SahabatComposer extends StatelessWidget {
  const SahabatComposer({
    super.key,
    required this.controller,
    required this.sending,
    required this.enabled,
    required this.onSend,
    required this.onStop,
    required this.onPlus,
    this.onChanged,
  });

  final TextEditingController controller;
  final bool sending;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onPlus;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = SahabatThemeTokens.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      padding: const EdgeInsets.fromLTRB(8, 6, 7, 6),
      decoration: BoxDecoration(
        color: tokens.composerBg,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: tokens.borderHairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            tooltip: 'Lampiran dan pengaturan',
            onPressed: enabled && !sending ? onPlus : null,
            style: IconButton.styleFrom(foregroundColor: tokens.textSecondary),
            icon: const Icon(Icons.add_rounded),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled && !sending,
              minLines: 1,
              maxLines: 1,
              onChanged: onChanged,
              onSubmitted: (_) => onSend(),
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(color: tokens.textPrimary, fontSize: 15),
              cursorColor: tokens.accent,
              decoration: InputDecoration(
                hintText: 'Tanya Sahabat apa saja...',
                hintStyle: TextStyle(color: tokens.textSecondary),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: IconButton.filled(
              key: ValueKey(sending),
              onPressed: sending
                  ? onStop
                  : (enabled && controller.text.trim().isNotEmpty
                      ? () {
                          HapticFeedback.selectionClick();
                          onSend();
                        }
                      : null),
              icon: Icon(
                sending ? Icons.stop_rounded : Icons.arrow_upward_rounded,
              ),
              style: IconButton.styleFrom(
                backgroundColor: sending ? tokens.danger : tokens.accent,
                foregroundColor: tokens.chipActiveText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
