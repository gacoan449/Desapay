import 'package:desapay/features/ai_chat/widgets/sahabat_markdown_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String text) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SahabatMarkdownView(
        text: text,
        textColor: Colors.black,
        mutedColor: Colors.grey,
        codeBgColor: Colors.black12,
        borderColor: Colors.grey,
        accentColor: Colors.blue,
      ),
    ),
  ),
);

void main() {
  testWidgets('renders h1, h2, h3 with distinct heading content', (tester) async {
    await tester.pumpWidget(_host('# Judul satu\n\n## Judul dua\n\n### Judul tiga'));
    expect(find.text('Judul satu'), findsOneWidget);
    expect(find.text('Judul dua'), findsOneWidget);
    expect(find.text('Judul tiga'), findsOneWidget);
  });

  testWidgets('renders fenced code block', (tester) async {
    await tester.pumpWidget(_host('Contoh:\n\n```dart\nfinal answer = 42;\n```'));
    expect(find.textContaining('final answer = 42;'), findsOneWidget);
  });

  testWidgets('supports incremental streaming text updates', (tester) async {
    await tester.pumpWidget(_host('## Status\n\nBagian pertama'));
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('Bagian pertama'), findsOneWidget);
    await tester.pumpWidget(_host('## Status\n\nBagian pertama dan kedua'));
    expect(find.text('Bagian pertama dan kedua'), findsOneWidget);
  });
}
