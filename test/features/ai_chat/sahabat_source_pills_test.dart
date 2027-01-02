import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_source_pills.dart';

void main() {
  test('deduplicates host domains and rejects unsupported URLs', () {
    final entries = normalizeSahabatSources([
      {'title': 'Tempo', 'url': 'https://www.tempo.co/a'},
      {'title': 'Tempo duplicate', 'url': 'https://tempo.co/b'},
      {'title': 'CNN', 'url': 'https://www.cnnindonesia.com/news'},
      {'url': 'file:///tmp/nope'},
    ]);
    expect(entries.map((entry) => entry.domain).toList(),
        ['tempo.co', 'cnnindonesia.com']);
  });

  testWidgets('shows at most three pills plus overflow source list', (tester) async {
    final opened = <Uri>[];
    final sources = [
      {'title': 'Tempo', 'url': 'https://tempo.co/news'},
      {'title': 'CNN Indonesia', 'url': 'https://cnnindonesia.com/news'},
      {'title': 'Kompas', 'url': 'https://kompas.com/news'},
      {'title': 'Detik', 'url': 'https://detik.com/news'},
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SahabatSourcePills(
            sources: sources,
            showFavicons: false,
            onOpen: (uri) async => opened.add(uri),
          ),
        ),
      ),
    ));

    expect(find.text('tempo.co'), findsOneWidget);
    expect(find.text('cnnindonesia.com'), findsOneWidget);
    expect(find.text('kompas.com'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('detik.com'), findsNothing);

    await tester.tap(find.text('tempo.co'));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'tempo.co');

    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    expect(find.text('Semua sumber'), findsOneWidget);
    expect(find.text('Detik'), findsOneWidget);
    expect(find.text('detik.com'), findsOneWidget);
    await tester.tap(find.text('Detik'));
    await tester.pumpAndSettle();
    expect(opened.last.host, 'detik.com');
  });
}
