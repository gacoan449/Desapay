import 'package:desapay/features/ai_chat/widgets/sahabat_artifact_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
 testWidgets('renders plan checklist diff and walkthrough', (tester) async {
  final items = [
   {'type':'plan','title':'Rencana','content':'- Audit\n- Implementasi'},
   {'type':'checklist','title':'Checklist','content':'','metadata':{'items':[{'title':'Selesai','status':'done'},{'title':'Proses','status':'running'},{'title':'Nanti','status':'pending'},{'title':'Gagal','status':'error'}]}},
   {'type':'diff','title':'Diff','content':'@@ -1 +1 @@\n-old\n+new'},
   {'type':'walkthrough','title':'Ringkasan','content':'Dua file diperbarui.'},
  ];
  for(final item in items) { await tester.pumpWidget(MaterialApp(home: Scaffold(body:SahabatArtifactCard(artifact:item)))); expect(find.text(item['title'] as String), findsOneWidget); }
 });
 testWidgets('fits 360dp and 840dp+ widths', (tester) async {
  for(final width in [360.0,840.0,1024.0]) {
   await tester.binding.setSurfaceSize(Size(width,800));
   await tester.pumpWidget(const MaterialApp(home: Scaffold(body:Padding(padding:EdgeInsets.all(12),child:SahabatArtifactCard(artifact:{'type':'walkthrough','title':'Ringkasan','content':'Perubahan selesai.'})))));
   expect(tester.takeException(), isNull);
  }
  await tester.binding.setSurfaceSize(null);
 });
}
