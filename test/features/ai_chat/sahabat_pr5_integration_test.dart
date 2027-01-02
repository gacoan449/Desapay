import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:desapay/features/ai_chat/widgets/sahabat_approval_card.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_composer.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_memory_manager_sheet.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_history_drawer.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_sheets.dart';
import 'package:desapay/features/ai_engine/theme/sahabat_theme_tokens.dart';
import 'package:desapay/features/ai_engine/data/sahabat_memory_client.dart';
import 'package:desapay/features/ai_engine/data/desapay_edge_provider.dart';
import 'package:desapay/features/ai_engine/state/sahabat_chat_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sahabat page integration guards', () {
    late String page;
    late String actions;
    late String pluginHub;
    late String composerSource;
    late String drawerSource;
    late String tokensSource;

    setUpAll(() {
      page = File('lib/features/ai_chat/sahabat_desapay_page.dart').readAsStringSync();
      actions = File('lib/features/ai_chat/sahabat_desapay_page_actions.dart').readAsStringSync();
      pluginHub = File('lib/features/ai_chat/sahabat_plugin_hub_page.dart').readAsStringSync();
      composerSource = File('lib/features/ai_chat/widgets/sahabat_composer.dart').readAsStringSync();
      drawerSource = File('lib/features/ai_chat/widgets/sahabat_history_drawer.dart').readAsStringSync();
      tokensSource = File('lib/features/ai_engine/theme/sahabat_theme_tokens.dart').readAsStringSync();
    });

    test('page stays modular and has no legacy input/output hard cap', () {
      expect(page.split('\n').length, lessThanOrEqualTo(800));
      expect(actions, isNot(contains('message.length > 4000')));
      expect(actions, isNot(contains('maxOutputTokens: 1024')));
      expect(actions, isNot(contains('detectActionSuggestion')));
      expect(actions, isNot(contains('_snack(e.toString())')));
    });

    test('smart scroll, repaint isolation and reauthorization route are rendered', () {
      expect(page, contains('RepaintBoundary'));
      expect(page, contains('Ke bawah'));
      expect(actions, contains('_userScrolledUp'));
      expect(page, contains('AnimatedBuilder'));
      expect(page, contains("tooltip: 'Buat ulang'"));
      expect(page, contains('!isStreaming'));
      expect(page, contains('SafeArea'));
      expect(composerSource, contains('minLines: 1'));
      expect(composerSource, contains('maxLines: 1'));
      expect(actions, contains('_chatController.send'));
      expect(actions, isNot(contains('http.AbortableRequest')));
      expect(page, contains('Buka Plugin Hub'));
      expect(actions, contains('reauthorization_required'));
    });

    test('editorial reply typography and approval controls stay bounded', () {
      final markdown = File('lib/features/ai_chat/widgets/sahabat_markdown_view.dart').readAsStringSync();
      final approval = File('lib/features/ai_chat/widgets/sahabat_approval_card.dart').readAsStringSync();
      expect(markdown, contains('fontSize: 16.5'));
      expect(markdown, contains('height: 1.62'));
      expect(markdown, contains('letterSpacing: -.05'));
      expect(approval, contains('minimumSize: const Size(0, 44)'));
      expect(approval, contains('maxLines: 1'));
      expect(approval, contains('Expanded('));
    });

    test('all eight approval action types have Indonesian labels and busy lock', () {
      for (final type in const [
        'create_or_update_file', 'create_pr', 'trigger_workflow', 'create_branch',
        'submit_pr_bundle', 'supabase_read_sql', 'supabase_write',
        'google_workspace_mutation',
      ]) {
        expect(actions, contains("'$type' =>"), reason: type);
      }
      expect(actions, contains('_approvalBusyIds.contains(approvalId)'));
    });

    test('three-slot AppBar, hero spacing and full-height drawer are wired', () {
      expect(page, contains('extendBodyBehindAppBar: false'));
      expect(page, contains('SahabatThemeTokens.of(context)'));
      expect(drawerSource, contains('SahabatThemeTokens.of(context)'));
      expect(pluginHub, contains('SahabatThemeTokens.of(context)'));
      expect(File('lib/features/ai_chat/widgets/sahabat_sheets.dart').readAsStringSync(), contains('SahabatThemeTokens.of(context)'));
      expect(page, contains('centerTitle: true'));
      expect(page, contains('leading: IconButton'));
      expect(page, contains('title: InkWell'));
      expect(page, isNot(contains("tooltip: 'Obrolan baru'")));
      expect(page, contains('const [SizedBox(width: 48)]'));
      expect(page, contains('EdgeInsets.fromLTRB(16, 12, 16'));
      expect(drawerSource, contains('MediaQuery.sizeOf(context).width'));
      expect(drawerSource, contains('Icons.filter_alt_outlined'));
      expect(drawerSource, contains('Icons.settings_outlined'));
      expect(drawerSource, contains("Text('Semua'"));
      expect(drawerSource, isNot(contains("label: const Text('Baru')")));
      expect(drawerSource, isNot(contains('_TonalFilterChip')));
      expect(drawerSource, contains("'Hari ini'"));
      expect(drawerSource, contains("'Kemarin'"));
    });

    test('autonomy and chat mode persist per user and restore on next load', () {
      expect(actions, contains("SharedPreferences.getInstance()"));
      expect(actions, contains("_storageKey}_autonomy_mode"));
      expect(actions, contains("_storageKey}_chat_mode"));
      expect(actions, contains("setString"));
      expect(actions, contains("_setAutonomyMode"));
      expect(actions, contains("_setChatMode"));
      expect(actions, contains("savedAutonomyMode"));
      expect(actions, contains("savedChatMode"));
    });

    test('plugin sections use stable normalized IDs and one theme', () {
      expect(pluginHub, contains('deduplicateSahabatPlugins'));
      expect(pluginHub, contains('SahabatThemeTokens.of(context)'));
      expect(pluginHub, contains("'Tersedia'"));
      expect(pluginHub, contains('Perubahan file dinonaktifkan oleh server'));
      expect(pluginHub, contains("status: 'Aktif'"));
      expect(pluginHub, isNot(contains('Pencarian web sedang dinonaktifkan')));
      expect(pluginHub, isNot(contains('Colors.black')));
      expect(pluginHub, isNot(contains('Colors.white')));
      expect(tokensSource, contains('surfaceElevated'));
      expect(tokensSource, contains('composerBg'));
      final markdown = File('lib/features/ai_chat/widgets/sahabat_markdown_view.dart').readAsStringSync();
      expect(markdown, isNot(contains('Colors.black')));
      expect(markdown, isNot(contains('Colors.white')));
      expect(markdown, contains('widget.view.textColor'));
    });
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('composer fits 360px in $brightness mode', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TextEditingController(text: 'Tes');
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: SahabatComposer(
          controller: controller, sending: false, enabled: true,
          onSend: () {}, onStop: () {}, onPlus: () {},
        ))),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      expect(tester.getSize(find.byIcon(Icons.arrow_upward_rounded)).width, greaterThan(0));
      controller.dispose();
    });
  }

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('history drawer follows $brightness surface tokens', (tester) async {
      final tokens = brightness == Brightness.dark
          ? SahabatThemeTokens.dark
          : SahabatThemeTokens.light;
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          drawer: SahabatHistoryDrawer(
            threads: const [
              {'id': 't1', 'title': 'Halo', 'updated': '2027-01-02T00:00:00.000'},
            ],
            activeThreadId: 't1',
            onSelect: (_) {},
          ),
          body: const SizedBox.expand(),
        ),
      ));
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      final drawer = tester.widget<Drawer>(find.byType(Drawer));
      expect(drawer.backgroundColor, tokens.surface);
    });
  }

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('composer + sheet keeps autonomy and mode interactive in $brightness', (tester) async {
      var autonomy = 'ask';
      var mode = 'santai';
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Builder(builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => SahabatSheets.showComposerOptions(
                context: context,
                autonomyMode: autonomy,
                chatMode: mode,
                showAgentActions: true,
                onAutonomyChanged: (value) => autonomy = value,
                onChatModeChanged: (value) => mode = value,
                onPickAttachment: () {},
                onChooseRepository: () {},
                onChooseBranch: () {},
                onOpenPlugins: () {},
              ),
              child: const Text('Open settings'),
            ),
          ),
        )),
      ));
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(find.text('Model dan konteks'), findsNothing);
      await tester.tap(find.text('Tinjau'));
      await tester.pumpAndSettle();
      expect(autonomy, 'review');
      expect(find.text('Mode obrolan'), findsOneWidget);
      await tester.tap(find.text('Coding'));
      await tester.pumpAndSettle();
      expect(mode, 'coding');
      expect(find.text('Tinjau'), findsOneWidget);
      expect(find.text('Coding'), findsOneWidget);
    });
  }

  testWidgets('approval card covers all action types and prevents double tap', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final types = const [
      'create_or_update_file', 'create_pr', 'trigger_workflow', 'create_branch',
      'submit_pr_bundle', 'supabase_read_sql', 'supabase_write',
      'google_workspace_mutation',
    ];
    for (final type in types) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: SahabatApprovalCard(
          approval: {'action_type': type, 'status': 'pending', 'payload': {'path': 'lib/main.dart'}},
          onApprove: () async {}, onReject: () async {},
        ),
      ))));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: type);
    }

    final gate = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SahabatApprovalCard(
      approval: {'action_type': 'create_pr', 'status': 'pending'},
      onApprove: () { calls++; return gate.future; },
      onReject: () async {},
    ))));
    await tester.tap(find.text('Setujui'));
    await tester.pump();
    await tester.tap(find.text('Memproses...'));
    await tester.pump();
    expect(calls, 1);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('memory sheet loads, upserts and deletes through sahabat-memory', (tester) async {
    final actions = <String>[];
    final client = SahabatMemoryClient(
      supabaseUrl: 'https://example.supabase.co',
      publishableKey: 'test-key',
      tokenProvider: () async => 'test-token',
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final action = body['action'].toString();
        actions.add(action);
        if (action == 'list') {
          return http.Response(jsonEncode({'items': [
            {'id': 'memory-1', 'content': 'Suka tampilan ringkas', 'category': 'preference'},
          ]}), 200);
        }
        if (action == 'upsert') {
          return http.Response(jsonEncode({'item': {
            'id': body['id'], 'content': body['content'], 'category': body['category'],
          }}), 200);
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SahabatMemoryManagerSheet(client: client))));
    await tester.pumpAndSettle();
    expect(find.text('Suka tampilan ringkas'), findsOneWidget);
    await tester.tap(find.byTooltip('Tambah memori'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Jangan tampilkan dark mode');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(actions, contains('upsert'));
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(actions, contains('delete'));
    client.close();
  });
  test('chat controller owns SSE deltas and terminal response state', () async {
    final provider = DesapayEdgeProvider(
      supabaseUrl: 'https://example.supabase.co',
      publishableKey: 'test-key',
      tokenProvider: () async => 'test-token',
      client: _SseMockClient(),
    );
    final controller = SahabatChatController(provider);
    await controller.send(text: 'Hai', payload: const {'message': 'Hai'}, payg: true);
    expect(controller.messages.last.content, 'Halo');
    expect(controller.messages.last.status, 'complete');
    expect(controller.lastTerminalData['remaining'], 19);
    expect(controller.lastError, isNull);
    controller.dispose();
  });

}

class _SseMockClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => http.StreamedResponse(
    Stream<List<int>>.value(utf8.encode(
      'event: delta\ndata: {"text":"Halo"}\n\n'
      'event: done\ndata: {"reply":"Halo","remaining":19}\n\n',
    )),
    200,
    headers: {'content-type': 'text/event-stream'},
  );
}
