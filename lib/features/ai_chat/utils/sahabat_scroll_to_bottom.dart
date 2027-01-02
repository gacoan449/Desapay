import 'package:flutter/widgets.dart';

/// Drives a single-tap scroll to the true, post-layout bottom of a lazy list.
Future<void> scrollToSahabatBottomReliably(
  ScrollController controller, {
  required bool Function() shouldContinue,
  required ValueChanged<bool> onProgrammaticScrollChanged,
  required VoidCallback onStart,
  required VoidCallback onFinish,
}) async {
  if (!controller.hasClients) return;
  onProgrammaticScrollChanged(true);
  onStart();

  try {
    final initialPosition = controller.position;
    final initialDistance =
        initialPosition.maxScrollExtent - initialPosition.pixels;

    if (initialDistance > 1800.0) {
      final nearBottom = (initialPosition.maxScrollExtent - 400.0)
          .clamp(0.0, initialPosition.maxScrollExtent)
          .toDouble();
      controller.jumpTo(nearBottom);
      await WidgetsBinding.instance.endOfFrame;
    }

    if (!controller.hasClients || !shouldContinue()) return;
    await controller.animateTo(
      controller.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );

    for (var pass = 0; pass < 3; pass++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!controller.hasClients || !shouldContinue()) return;
      final position = controller.position;
      final remaining = position.maxScrollExtent - position.pixels;
      if (remaining <= 4.0) break;
      controller.jumpTo(position.maxScrollExtent);
    }
  } finally {
    onProgrammaticScrollChanged(false);
    onFinish();
  }
}
