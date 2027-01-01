import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/utils/sahabat_plugin_deduplicator.dart';

class _Plugin {
  const _Plugin(this.id, this.isConnected);
  final String id;
  final bool isConnected;
}

void main() {
  test('connected IDs appear once and are excluded from available', () {
    const plugins = [
      _Plugin('Supabase', true),
      _Plugin('supabase', true),
      _Plugin('GitHub', true),
      _Plugin('github', false),
      _Plugin('Google Drive', false),
      _Plugin('google_drive', false),
    ];

    final sections = deduplicateSahabatPlugins(
      plugins,
      idOf: (plugin) => plugin.id.replaceAll(' ', '_'),
      isConnected: (plugin) => plugin.isConnected,
    );

    expect(sections.connected.map((plugin) => plugin.id), ['Supabase', 'GitHub']);
    expect(sections.available.map((plugin) => plugin.id), ['Google Drive']);
  });
}
