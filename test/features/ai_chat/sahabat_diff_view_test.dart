import 'package:desapay/features/ai_chat/widgets/sahabat_diff_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders additions, removals, hunk and context', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SahabatDiffView(diff: '@@ -1,2 +1,2 @@\n keep\n-old\n+new'),
      ),
    ));

    expect(find.text('@@ -1,2 +1,2 @@'), findsOneWidget);
    for (final line in [' keep', '-old', '+new']) {
      expect(
        find.byWidgetPredicate(
          (widget) => widget is SelectableText && widget.data == line,
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('limits preview and expands all lines', (tester) async {
    final diff = List.generate(125, (i) => ' line ${i}').join('\n');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SahabatDiffView(diff: diff, previewLines: 120),
      ),
    ));

    expect(find.text('Tampilkan semua (125 baris)'), findsOneWidget);
    await tester.tap(find.text('Tampilkan semua (125 baris)'));
    await tester.pumpAndSettle();

    final lastLine = find.byWidgetPredicate(
      (widget) => widget is SelectableText && widget.data == ' line 124',
    );
    final listScrollable = find.descendant(
      of: find.byKey(const ValueKey('sahabat-diff-list')),
      matching: find.byType(Scrollable),
    ).first;
    await tester.scrollUntilVisible(
      lastLine,
      200,
      scrollable: listScrollable,
    );
    expect(lastLine, findsOneWidget);
  });
}
