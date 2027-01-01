import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/widgets/sahabat_composer.dart';
void main(){
 testWidgets('composer keeps one primary action and exposes plus', (tester) async {
  final controller=TextEditingController();
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SahabatComposer(controller:controller,sending:false,enabled:true,
   onSend:(){},onStop:(){},onPlus:(){},onChanged:(_){ }))));
  expect(find.byIcon(Icons.add_rounded),findsOneWidget);
  expect(find.byIcon(Icons.arrow_upward_rounded),findsOneWidget);
  expect(find.byIcon(Icons.stop_rounded),findsNothing);
  await tester.enterText(find.byType(TextField),'Halo');
  await tester.pump();
  expect(find.byIcon(Icons.arrow_upward_rounded),findsOneWidget);
 });
}
