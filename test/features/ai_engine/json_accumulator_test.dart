import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_engine/streaming/json_accumulator.dart';
void main(){
 test('accumulates partial tool JSON safely',(){
  final a=JsonAccumulator();a.add('{"path":"src/');expect(a.isComplete,isFalse);
  a.add('main.dart","note":"teks \\"aman\\""}');
  expect(a.isComplete,isTrue);expect(a.tryDecodeObject()?['path'],'src/main.dart');
 });
 test('does not accept malformed JSON',(){
  final a=JsonAccumulator();a.add('{"x": ]}');expect(a.isComplete,isFalse);expect(a.tryDecodeObject(),isNull);
 });
}
