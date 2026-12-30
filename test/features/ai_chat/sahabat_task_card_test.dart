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

  testWidgets('step renders repo and file path target chip with byte size', (tester) async {
    await tester.pumpWidget(_host([
      {
        'id': '2',
        'tool': 'github_read_file',
        'title': 'File lib/main.dart dibaca',
        'status': 'done',
        'elapsedMs': 1200,
        'bytesReturned': 2048,
        'target': {
          'repo': 'gacoan449/Desapay',
          'path': 'lib/main.dart',
          'branch': 'main',
        },
      },
    ]));
    expect(find.text('gacoan449/Desapay · lib/main.dart (main)'), findsOneWidget);
    expect(find.text('2.0 KB'), findsOneWidget);
    expect(find.byIcon(Icons.description_outlined), findsOneWidget);
  });

  testWidgets('awaiting_approval step shows amber hourglass icon', (tester) async {
    await tester.pumpWidget(_host([
      {
        'id': '3',
        'tool': 'github_create_or_update_file',
        'title': 'Menyiapkan perubahan lib/app.dart',
        'status': 'awaiting_approval',
        'ok': false,
        'target': {'repo': 'gacoan449/Desapay', 'path': 'lib/app.dart'},
      },
    ], running: true));
    final icon = tester.widget<Icon>(find.byIcon(Icons.hourglass_top_rounded));
    expect(icon.color, const Color(0xFFD97706));
    expect(find.byIcon(Icons.error_rounded), findsNothing);
  });

  testWidgets('hides duplicate raw tool name row when localized row exists', (tester) async {
    await tester.pumpWidget(_host([
      {
        'id': '1',
        'tool': 'github_list_files',
        'title': 'Folder / dibuka',
        'status': 'done',
        'target': {'repo': 'gacoan449/Desapay', 'path': '/'},
      },
      {
        'id': '2',
        'tool': 'github_list_files',
        'title': 'github_list_files',
        'status': 'done',
      },
    ]));
    expect(find.text('Folder / dibuka'), findsOneWidget);
    expect(find.text('github_list_files'), findsNothing);
    expect(find.text('1/1'), findsOneWidget);
  });
}
