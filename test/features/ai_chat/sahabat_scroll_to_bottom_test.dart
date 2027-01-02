import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/utils/sahabat_scroll_to_bottom.dart';

void main() {
  testWidgets('one scroll action reaches the real bottom after list height grows', (tester) async {
    final controller = ScrollController();
    var itemCount = 300;
    late StateSetter rebuild;
    var programmatic = false;
    var hiddenImmediately = false;
    var finished = false;

    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return Scaffold(
            body: ListView.builder(
              controller: controller,
              itemCount: itemCount,
              itemBuilder: (context, index) => SizedBox(
                height: 42,
                child: Text('Message $index'),
              ),
            ),
          );
        },
      ),
    ));
    await tester.pump();

    final scrollFuture = scrollToSahabatBottomReliably(
      controller,
      shouldContinue: () => true,
      onProgrammaticScrollChanged: (value) => programmatic = value,
      onStart: () {
        hiddenImmediately = true;
        rebuild(() => itemCount = 340);
      },
      onFinish: () {
        programmatic = false;
        finished = true;
      },
    );

    await tester.pumpAndSettle();
    await scrollFuture;

    expect(hiddenImmediately, isTrue);
    expect(programmatic, isFalse);
    expect(finished, isTrue);
    expect(
      controller.position.maxScrollExtent - controller.position.pixels,
      lessThanOrEqualTo(4),
    );

    controller.dispose();
  });
}
