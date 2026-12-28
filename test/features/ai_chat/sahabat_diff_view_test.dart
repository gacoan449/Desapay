import 'package:desapay/features/ai_chat/widgets/sahabat_diff_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
 testWidgets('renders additions, removals, hunk and context', (tester) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SahabatDiffView(diff: '@@ -1,2 +1,2 @@\n keep\n-old\n+new'))));
  expect(find.text('@@ -1,2 +1,2 @@'), findsOneWidget);\n  for (final line in [' keep', '-old', '+new']) {\n   expect(find.byWidgetPredicate((widget) => widget is SelectableText && widget.data == line), findsOneWidget);\n  }
 });
 testWidgets('limits preview and expands all lines', (tester) async {
  final diff = List.generate(125, (i) => ' line ' + i.toString()).join('\n');
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: SahabatDiffView(diff: diff, previewLines: 120))));
  expect(find.text('Tampilkan semua (125 baris)'), findsOneWidget);
  await tester.tap(find.text('Tampilkan semua (125 baris)'));\n  await tester.pumpAndSettle();\n  final lastLine = find.byWidgetPredicate((widget) => widget is SelectableText && widget.data == ' line 124');\n  final listScrollable = find.descendant(of: find.byKey(const ValueKey('sahabat-diff-list')), matching: find.byType(Scrollable)).first;\n  await tester.scrollUntilVisible(lastLine, 200, scrollable: listScrollable);\n  expect(lastLine, findsOneWidget);
 });
}
