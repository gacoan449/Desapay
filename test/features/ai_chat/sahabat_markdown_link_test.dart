import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_markdown_view.dart';

void main() {
  testWidgets('inline Markdown links show clickable label rather than raw URL', (tester) async {
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SahabatMarkdownView(
          text: 'Baca [Tempo.co](https://tempo.co/berita)',
          textColor: Colors.black,
          mutedColor: Colors.grey,
          codeBgColor: Colors.white,
          borderColor: Colors.grey,
          accentColor: Colors.blue,
          onOpenLink: (uri) async => opened = uri,
        ),
      ),
    ));
    expect(find.text('Tempo.co'), findsOneWidget);
    expect(find.text('https://tempo.co/berita'), findsNothing);
    await tester.tap(find.text('Tempo.co'));
    await tester.pumpAndSettle();
    expect(opened?.host, 'tempo.co');
  });
}
