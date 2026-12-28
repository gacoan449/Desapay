import 'package:desapay/features/ai_chat/widgets/sahabat_task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(List<Map<String, dynamic>> steps, {bool running = false}) =>
    MaterialApp(home: Scaffold(body: SahabatTaskCard(steps: steps, running: running)));

void main() {
  testWidgets('running step shows progress indicator', (tester) async {
    await tester.pumpWidget(_host([
      {'id': '1', 'title': 'Membaca repo', 'status': 'running'},
    ], running: true));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Membaca repo'), findsNWidgets(2));
  });

  testWidgets('done step shows success marker and server elapsed time', (tester) async {
    await tester.pumpWidget(_host([
      {'id': '1', 'title': 'Selesai', 'status': 'done', 'elapsedMs': 2400},
    ]));
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.text('2.4s'), findsOneWidget);
  });

  testWidgets('error step shows red error icon, code and hint', (tester) async {
    await tester.pumpWidget(_host([
      {'id': '1', 'title': 'Gagal membaca file', 'status': 'error',
       'code': 'FILE_NOT_FOUND', 'hint': 'Periksa path file.'},
    ]));
    final errorIcon = tester.widget<Icon>(find.byIcon(Icons.error_rounded).first);
    expect(errorIcon.color, const Color(0xFFDC2626));
    expect(find.textContaining('FILE_NOT_FOUND'), findsOneWidget);
    expect(find.textContaining('Periksa path file.'), findsOneWidget);
  });
}
