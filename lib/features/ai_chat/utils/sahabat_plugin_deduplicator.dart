class SahabatPluginSections<T> {
  const SahabatPluginSections({
    required this.connected,
    required this.available,
  });

  final List<T> connected;
  final List<T> available;
}

/// De-duplicates by normalized plugin ID and never repeats a connected item
/// in the available section.
SahabatPluginSections<T> deduplicateSahabatPlugins<T>(
  Iterable<T> items, {
  required String Function(T item) idOf,
  required bool Function(T item) isConnected,
}) {
  final seenConnected = <String>{};
  final connected = <T>[];
  final allItems = items.toList(growable: false);

  for (final item in allItems) {
    final key = idOf(item).trim().toLowerCase();
    if (key.isNotEmpty && isConnected(item) && seenConnected.add(key)) {
      connected.add(item);
    }
  }

  final seenAvailable = <String>{};
  final available = <T>[];
  for (final item in allItems) {
    final key = idOf(item).trim().toLowerCase();
    if (key.isNotEmpty &&
        !isConnected(item) &&
        !seenConnected.contains(key) &&
        seenAvailable.add(key)) {
      available.add(item);
    }
  }

  return SahabatPluginSections<T>(
    connected: List<T>.unmodifiable(connected),
    available: List<T>.unmodifiable(available),
  );
}
