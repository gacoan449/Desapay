import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ai_engine/theme/sahabat_theme_tokens.dart';
import 'sahabat_markdown_view.dart';
import 'sahabat_source_pills.dart';

class SahabatMessageTile extends StatelessWidget {
  const SahabatMessageTile({
    super.key,
    required this.text,
    required this.isUser,
    required this.streaming,
    this.sources = const [],
    this.onOpenSource,
    this.onRegenerate,
  });

  final String text;
  final bool isUser;
  final bool streaming;
  final List<Map<String, dynamic>> sources;
  final Future<void> Function(Uri uri)? onOpenSource;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final tokens = SahabatThemeTokens.of(context);
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .82,
          ),
          child: Container(
            margin: const EdgeInsets.only(bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: tokens.userBubbleBg,
              borderRadius: BorderRadius.circular(21),
            ),
            child: Text(
              text,
              style: TextStyle(
                color: tokens.userBubbleText,
                fontSize: 15,
                height: 1.45,
                letterSpacing: -.1,
              ),
            ),
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SahabatMarkdownView(
              text: text,
              textColor: tokens.textPrimary,
              mutedColor: tokens.textSecondary,
              codeBgColor: tokens.surfaceElevated,
              borderColor: tokens.borderHairline,
              accentColor: tokens.accent,
            ),
            if (sources.isNotEmpty) ...[
              const SizedBox(height: 10),
              SahabatSourcePills(
                sources: sources,
                onOpen: onOpenSource,
              ),
            ],
            if (streaming && text.isNotEmpty) ...[
              const SizedBox(height: 5),
              SahabatTileStreamingPulse(color: tokens.accent),
            ],
            if (!streaming && text.isNotEmpty)
              Row(
                children: [
                  IconButton(
                    tooltip: 'Salin jawaban',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: text));
                      HapticFeedback.selectionClick();
                    },
                    icon: Icon(
                      Icons.copy_rounded,
                      size: 17,
                      color: tokens.textSecondary,
                    ),
                  ),
                  if (onRegenerate != null)
                    IconButton(
                      tooltip: 'Buat ulang',
                      onPressed: onRegenerate,
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class SahabatTileStreamingPulse extends StatefulWidget {
  const SahabatTileStreamingPulse({super.key, required this.color});
  final Color color;

  @override
  State<SahabatTileStreamingPulse> createState() => _SahabatTileStreamingPulseState();
}

class _SahabatTileStreamingPulseState extends State<SahabatTileStreamingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: .28, end: 1).animate(_controller),
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
      );
}
