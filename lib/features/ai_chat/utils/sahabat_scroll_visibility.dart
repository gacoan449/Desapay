/// Hysteresis keeps the jump-to-bottom control from flickering near the edge.
bool resolveSahabatScrollPillVisibility({
  required bool currentlyVisible,
  required double distanceFromBottom,
}) {
  final distance = distanceFromBottom.isFinite
      ? distanceFromBottom.clamp(0.0, double.infinity).toDouble()
      : 0.0;
  if (!currentlyVisible && distance > 120.0) return true;
  if (currentlyVisible && distance <= 80.0) return false;
  return currentlyVisible;
}
