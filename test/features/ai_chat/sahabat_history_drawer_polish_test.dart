import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_history_drawer.dart';

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('drawer is full width with funnel filters and Settings footer in $brightness mode', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var settingsOpened = false;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          drawer: SahabatHistoryDrawer(
            threads: const [
              {'id': 'one', 'title': 'Halo', 'updated': '2027-01-02'},
            ],
            onSelect: (_) {},
            onOpenSettings: () => settingsOpened = true,
          ),
          body: const SizedBox.expand(),
        ),
      ));

      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      expect(tester.widget<Drawer>(find.byType(Drawer)).width, 360);
      expect(find.text('Semua'), findsOneWidget);
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
      expect(find.text('Perlu persetujuan'), findsNothing);
      expect(find.text('Berjalan'), findsNothing);
      expect(find.text('+ Baru'), findsNothing);

      await tester.tap(find.byTooltip('Pengaturan & status'));
      await tester.pumpAndSettle();
      expect(settingsOpened, isTrue);

      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filter riwayat'));
      await tester.pumpAndSettle();
      expect(find.text('Disematkan'), findsOneWidget);
      expect(find.text('Perlu persetujuan'), findsNothing);
      expect(find.text('Berjalan'), findsNothing);
    });
  }
}
