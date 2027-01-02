import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_markdown_view.dart';

void main() {
  testWidgets('Markdown links display labels only and open the exact external URL', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SahabatMarkdownView(
            text: 'Kunjungi [OpenAI](https://openai.com/research).',
            textColor: const Color(0xFF202124),
            mutedColor: const Color(0xFF667085),
            codeBgColor: const Color(0xFFF1F3F4),
            borderColor: const Color(0xFFE5E7EB),
            accentColor: const Color(0xFF2563EB),
            onOpenLink: (uri) async => opened.add(uri),
          ),
        ),
      ),
    ));

    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.text('https://openai.com/research'), findsNothing);
    expect(find.text('[OpenAI](https://openai.com/research)'), findsNothing);

    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), 'https://openai.com/research');
  });
}
