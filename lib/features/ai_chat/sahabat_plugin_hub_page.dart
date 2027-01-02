import 'dart:async';
import 'dart:convert';
import 'package:app_links/app_links.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../ai_engine/theme/sahabat_theme_tokens.dart';
import 'utils/sahabat_plugin_deduplicator.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

class SahabatPluginHubPage extends StatefulWidget {
  const SahabatPluginHubPage({super.key});
  @override
  State<SahabatPluginHubPage> createState() => _SahabatPluginHubPageState();
}

class _SahabatPluginHubPageState extends State<SahabatPluginHubPage>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  bool _loading = true;
  String? _connecting;
  String? _error;
  bool _githubConnected = false;
  bool _supabaseConnected = false;
  bool _driveConnected = false;
  bool _calendarConnected = false;
  bool _gmailConnected = false;
  bool _webSearchConnected = false;
  String _webSearchStatus = 'Memeriksa status server';
  String? _githubUsername;
  String? _googleEmail;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleLink,
      onError: (Object error) {
        if (mounted) setState(() => _error = 'Tautan kembali aplikasi tidak terbaca.');
      },
    );
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) _handleLink(uri);
    }).catchError((_) {});
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSubscription?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Future<void>.delayed(const Duration(milliseconds: 650), () {
        if (mounted) _refreshStatus(showErrors: false);
      });
    }
  }

  Future<String> _token() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Silakan login kembali.');
    final token = await user.getIdToken();
    if (token == null) throw StateError('Sesi login tidak tersedia.');
    return token;
  }

  Future<Map<String, dynamic>> _call(
    String function,
    Map<String, dynamic> body, {
    String method = 'POST',
  }) async {
    final token = await _token();
    final request = http.Request(
      method,
      Uri.parse('$_supabaseUrl/functions/v1/$function'),
    );
    request.headers.addAll({
      'apikey': _supabaseKey,
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    });
    if (method != 'GET') request.body = jsonEncode(body);
    final client = http.Client();
    try {
      final streamed = await client.send(request);
      final response = await http.Response.fromStream(streamed);
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw StateError('Respons server tidak valid.');
      final data = Map<String, dynamic>.from(decoded);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = data['error']?.toString() ?? 'request_failed';
        final missing = data['missing'] is List
            ? (data['missing'] as List).map((v) => v.toString()).join(', ')
            : '';
        if (error == 'connector_not_configured') {
          final requiredSecrets = missing.isEmpty ? 'SUPABASE_OAUTH_CLIENT_ID, SUPABASE_OAUTH_CLIENT_SECRET, SUPABASE_OAUTH_REDIRECT_URI, dan secret Vault' : missing;
          throw StateError('Konektor OAuth Supabase belum dikonfigurasi. Secret diperlukan: ' + requiredSecrets);
        }
        if (error == 'connector_vault_not_configured') {
          final requiredSecrets = missing.isEmpty ? 'CONNECTOR_STORE_URL, CONNECTOR_STORE_SERVICE_ROLE_KEY, CONNECTOR_TOKEN_ENCRYPTION_KEY' : missing;
          throw StateError('Vault konektor belum dikonfigurasi. Secret diperlukan: ' + requiredSecrets);
        }
        if (error == 'server_not_configured') {
          final requiredSecrets = missing.isEmpty
              ? 'GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, GOOGLE_TOKEN_ENCRYPTION_KEY'
              : missing;
          throw StateError('Google OAuth belum dikonfigurasi. Secret diperlukan: ' + requiredSecrets);
        }
        throw StateError((data['message'] ?? error).toString());
      }
      return data;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>?> _safeCall(
    String function,
    Map<String, dynamic> body, {
    String method = 'POST',
  }) async {
    try {
      return await _call(function, body, method: method);
    } catch (_) {
      return null;
    }
  }

  Future<void> _refreshStatus({bool showErrors = true}) async {
    if (mounted) setState(() => _loading = true);
    final results = await Future.wait([
      _safeCall('supabase-user-connector', const {'action': 'status'}),
      _safeCall('github-executor', const {'action': 'status'}),
      _safeCall('google-executor', const {'action': 'status', 'service': 'drive'}),
      _safeCall('google-executor', const {'action': 'status', 'service': 'calendar'}),
      _safeCall('google-executor', const {'action': 'status', 'service': 'gmail'}),
      _safeCall('web-search', const {'action': 'status'}),
    ]);
    if (!mounted) return;
    setState(() {
      _supabaseConnected = results[0]?['connected'] == true;
      _githubConnected = results[1]?['connected'] == true;
      _githubUsername = results[1]?['username']?.toString();
      _driveConnected = results[2]?['connected'] == true;
      _calendarConnected = results[3]?['connected'] == true;
      _gmailConnected = results[4]?['connected'] == true;
      _webSearchConnected = results[5]?['connected'] == true;
      _webSearchStatus = results[5]?['status']?.toString() ?? 'Status server tidak tersedia';
      _googleEmail = results[2]?['email']?.toString() ??
          results[3]?['email']?.toString() ??
          results[4]?['email']?.toString();
      _loading = false;
      if (showErrors) _error = null;
    });
  }

  void _handleLink(Uri uri) {
    if (uri.scheme != 'desapay' || uri.host != 'oauth-callback') return;
    final provider = uri.queryParameters['provider'] ?? '';
    if (!['github', 'google_drive', 'google_calendar', 'google_gmail', 'supabase'].contains(provider)) return;
    if (uri.queryParameters['status'] == 'success') {
      if (provider == 'supabase') {
        _completeSupabaseOAuth();
      } else {
        _refreshStatus();
      }
      if (mounted) {
        final label = provider == 'github'
            ? 'GitHub'
            : provider == 'supabase'
                ? 'Supabase'
                : provider.replaceFirst('google_', 'Google ').replaceAll('_', ' ');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(label + ' berhasil terhubung.')),
        );
      }
    } else {
      final reason = uri.queryParameters['reason'] ?? 'oauth_failed';
      if (mounted) setState(() => _error = 'Koneksi ' + provider + ' gagal (' + reason + ').');
      _refreshStatus(showErrors: false);
    }
  }

  Future<void> _launchAuthorization(
    String function,
    Map<String, dynamic> body,
    String provider,
  ) async {
    if (_connecting != null) return;
    setState(() {
      _connecting = provider;
      _error = null;
    });
    try {
      final result = await _call(function, body);
      final uri = Uri.tryParse(result['url']?.toString() ?? '');
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError('URL otorisasi tidak valid.');
      }
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) throw StateError('Browser tidak dapat dibuka.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _connecting = null);
    }
  }

  Future<void> _showSupabaseInfo() async {
    final info = await _safeCall('supabase-user-connector', const {'action': 'status'});
    if (!mounted || info == null) return;
    final projects = (info['projects'] is List ? info['projects'] as List : const [])
        .whereType<Map>().map((p) => Map<String, dynamic>.from(p)).toList();
    final selected = info['project_ref']?.toString();
    showDialog<void>(context: context, builder: (ctx) {
      final tokens = SahabatThemeTokens.of(ctx);
      return AlertDialog(
      backgroundColor: tokens.surface,
      title: Text('Supabase terhubung', style: TextStyle(color: tokens.textPrimary)),
      content: Text('Proyek aktif: ${projects.firstWhere((p) => p['ref'] == selected, orElse: () => {'name': selected ?? 'Belum dipilih'})['name']}\nAutentikasi: OAuth\nAkses database: ${info['database_write'] == true ? 'Read & Write (persetujuan per perubahan)' : 'Read Only'}\nIzin selalu: ${info['write_always'] == true ? 'Aktif untuk proyek ini' : 'Nonaktif'}',
        style: TextStyle(color: tokens.textSecondary)),
      actions: [
        if (info['write_always'] == true)
          TextButton(onPressed: () async {
            Navigator.pop(ctx);
            try {
              await _call('supabase-user-connector', const {'action':'write_grant','enabled':false});
              await _refreshStatus();
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Izin selalu sudah dicabut.')));
            } catch (e) { if (mounted) setState(() => _error = e.toString()); }
          }, child: const Text('Cabut izin selalu')),

        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
        TextButton(onPressed: () async { Navigator.pop(ctx); await _chooseSupabaseProject(projects); }, child: const Text('Pilih proyek')),
        TextButton(onPressed: () async {
          Navigator.pop(ctx);
          try { await _call('supabase-user-connector', const {'action':'disconnect'}); await _refreshStatus(); }
          catch (e) { if (mounted) setState(() => _error = e.toString()); }
        }, child: const Text('Putuskan koneksi')),
      ],
    );
    });
  }

  Future<void> _completeSupabaseOAuth() async {
    await _refreshStatus();
    final info = await _safeCall('supabase-user-connector', const {'action':'status'});
    if (!mounted || info == null) return;
    final projects = (info['projects'] is List ? info['projects'] as List : const [])
        .whereType<Map>().map((p) => Map<String, dynamic>.from(p)).toList();
    if (projects.isEmpty) {
      setState(() => _error = 'OAuth berhasil, tetapi akun ini belum memiliki proyek yang dapat diakses.');
      return;
    }
    await _chooseSupabaseProject(projects);
  }

  Future<void> _chooseSupabaseProject(List<Map<String, dynamic>> projects) async {
    if (!mounted || projects.isEmpty) return;
    final selected = await showDialog<String>(context: context, builder: (ctx) {
      final tokens = SahabatThemeTokens.of(ctx);
      return AlertDialog(
      backgroundColor: tokens.surface,
      title: Text('Pilih proyek Supabase', style: TextStyle(color: tokens.textPrimary)),
      content: SizedBox(width: double.maxFinite, child: ListView(shrinkWrap: true, children: [
        for (final project in projects)
          ListTile(title: Text(project['name']?.toString() ?? project['ref'].toString(), style: TextStyle(color: tokens.textPrimary)),
            subtitle: Text(project['ref']?.toString() ?? '', style: TextStyle(color: tokens.textSecondary)),
            onTap: () => Navigator.pop(ctx, project['ref']?.toString())),
      ])),
    );
    });
    if (selected == null || !mounted) return;
    try {
      await _call('supabase-user-connector', {'action':'select_project','project_ref':selected});
      await _refreshStatus();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Proyek Supabase berhasil dipilih.')));
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
  }

  Future<void> _connectSupabase() =>
      _launchAuthorization('supabase-user-connector', const {'action':'oauth_start'}, 'supabase');

  Future<void> _connectGithub() =>
      _launchAuthorization('github-oauth-start', const {}, 'github');

  Future<void> _connectGoogle(String service) =>
      _launchAuthorization(
        'google-oauth-start',
        {'service': service},
        'google_' + service,
      );

  void _showConnectedInfo(String provider) {
    final account = provider == 'github' ? (_githubUsername ?? 'GitHub') : (_googleEmail ?? 'Google');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Akun ' + account + ' terhubung dan status telah diverifikasi server.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SahabatThemeTokens.of(context);
    final query = _search.text.trim().toLowerCase();
    final all = <_PluginItem>[
      _PluginItem(
        id: 'supabase',
        name: 'Supabase',
        description: 'Hubungkan akun Supabase dengan OAuth resmi untuk bantuan SQL, pemeriksaan, dan debugging database',
        icon: Icons.storage_rounded,
        color: const Color(0xFF3ECF8E),
        status: _supabaseConnected ? 'Terhubung' : 'Tidak aktif',
        connected: _supabaseConnected,
        loading: _connecting == 'supabase',
        action: _supabaseConnected ? _showSupabaseInfo : _connectSupabase,
      ),
      _PluginItem(
        id: 'github',
        name: 'GitHub',
        description: 'Kelola repository, file, branch, Pull Request, dan workflow',
        icon: Icons.code_rounded,
        color: const Color(0xFFB9C4D0),
        status: _githubConnected ? 'Terhubung' : 'Hubungkan',
        connected: _githubConnected,
        loading: _connecting == 'github',
        action: _githubConnected ? () => _showConnectedInfo('github') : _connectGithub,
      ),
      _PluginItem(
        id: 'google_drive',
        name: 'Google Drive',
        description: 'Baca file Google Drive. Perubahan file dinonaktifkan oleh server.',
        icon: Icons.add_to_drive_rounded,
        color: const Color(0xFF34A853),
        status: _driveConnected ? 'Terhubung' : 'Hubungkan',
        connected: _driveConnected,
        loading: _connecting == 'google_drive',
        action: _driveConnected ? () => _showConnectedInfo('drive') : () => _connectGoogle('drive'),
      ),
      _PluginItem(
        id: 'google_calendar',
        name: 'Google Calendar',
        description: 'Lihat agenda kalender',
        icon: Icons.calendar_month_rounded,
        color: const Color(0xFF4285F4),
        status: _calendarConnected ? 'Terhubung' : 'Hubungkan',
        connected: _calendarConnected,
        loading: _connecting == 'google_calendar',
        action: _calendarConnected ? () => _showConnectedInfo('calendar') : () => _connectGoogle('calendar'),
      ),
      _PluginItem(
        id: 'gmail',
        name: 'Gmail',
        description: 'Baca email Gmail saja. Pengiriman dan perubahan dinonaktifkan oleh server.',
        icon: Icons.mail_rounded,
        color: const Color(0xFFEA4335),
        status: _gmailConnected ? 'Terhubung' : 'Hubungkan',
        connected: _gmailConnected,
        loading: _connecting == 'google_gmail',
        action: _gmailConnected ? () => _showConnectedInfo('gmail') : () => _connectGoogle('gmail'),
      ),
      _PluginItem(
        id: 'web_search',
        name: 'Pencarian Web',
        description: _webSearchConnected
            ? 'Pencarian web diverifikasi server dan siap menemukan artikel terbaru.'
            : _webSearchStatus,
        icon: Icons.public_rounded,
        color: const Color(0xFF60A5FA),
        status: _loading ? 'Memeriksa server…' : _webSearchStatus,
        connected: _webSearchConnected,
        loading: _loading,
        action: null,
      ),
      _PluginItem(
        id: 'outlook_email',
        name: 'Outlook Email',
        description: 'Integrasi Outlook belum tersedia',
        icon: Icons.mark_email_unread_rounded,
        color: const Color(0xFF0A84FF),
        status: 'Belum tersedia',
        connected: false,
        action: null,
      ),
      _PluginItem(
        id: 'sahabat_tools',
        name: 'Sahabat DesaPay Tools',
        description: 'Tools bawaan untuk analisis transaksi, ringkas struk, dan bantuan bisnis',
        icon: Icons.auto_awesome_rounded,
        color: const Color(0xFF06B6D4),
        status: 'Bawaan aplikasi',
        connected: false,
        action: null,
      ),
    ];
    final filtered = all.where((p) =>
        query.isEmpty ||
        p.name.toLowerCase().contains(query) ||
        p.description.toLowerCase().contains(query)).toList();

    final sections = deduplicateSahabatPlugins(
      filtered,
      idOf: (item) => item.id,
      isConnected: (item) => item.connected,
    );
    final installed = sections.connected;
    final available = sections.available;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        backgroundColor: tokens.canvas,
        foregroundColor: tokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
          style: IconButton.styleFrom(
            foregroundColor: tokens.textPrimary,
            backgroundColor: tokens.surfaceElevated,
            shape: const CircleBorder(),
          ),
        ),
        title: const Text('Plugin', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Terhubung', style: TextStyle(color: tokens.textPrimary, fontSize: 17, fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        tooltip: 'Periksa koneksi',
                        onPressed: _loading ? null : () => _refreshStatus(),
                        icon: Icon(Icons.refresh_rounded, color: _loading ? tokens.textSecondary : tokens.textPrimary),
                      ),
                    ],
                  ),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (installed.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text('Belum ada integrasi eksternal yang aktif.', style: TextStyle(color: tokens.textSecondary, fontSize: 13)),
                    )
                  else
                    for (final item in installed) _pluginRow(item),
                  const SizedBox(height: 20),
                  Text('Tersedia', style: TextStyle(color: tokens.textPrimary, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  for (final item in available) _pluginRow(item),
                  const SizedBox(height: 12),
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: tokens.danger.withOpacity(.10),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: tokens.danger.withOpacity(.35)),
                      ),
                      child: Text(_error!, style: TextStyle(color: tokens.danger, fontSize: 12.5, height: 1.4)),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    'Supabase memakai OAuth resmi. Pengguna mengizinkan akses akun sendiri; query database dibatasi read-only dan maksimal 200 baris.',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 11.5, height: 1.4),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              color: tokens.canvas,
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: tokens.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Cari plugin',
                  hintStyle: TextStyle(color: tokens.textSecondary),
                  prefixIcon: Icon(Icons.search_rounded, color: tokens.textSecondary),
                  filled: true,
                  fillColor: tokens.composerBg,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide(color: tokens.borderHairline)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide(color: tokens.accent)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pluginRow(_PluginItem item) {
    final tokens = SahabatThemeTokens.of(context);
    return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      onTap: item.loading ? null : item.action,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                border: Border.all(color: tokens.borderHairline),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(item.icon, color: item.color, size: 32),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: TextStyle(color: tokens.textPrimary, fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(item.description, style: TextStyle(color: tokens.textSecondary, fontSize: 12.5, height: 1.35)),
                  if (item.name == 'GitHub' && _githubConnected && _githubUsername != null)
                    Text('Akun: ' + _githubUsername!, style: TextStyle(color: tokens.success, fontSize: 11.5)),
                  if ((item.name == 'Google Drive' || item.name == 'Google Calendar' || item.name == 'Gmail') &&
                      item.connected && _googleEmail != null)
                    Text('Akun: ' + _googleEmail!, style: TextStyle(color: tokens.success, fontSize: 11.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (item.loading)
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: tokens.accent))
            else if (item.connected)
              Icon(Icons.check_circle_rounded, color: tokens.success, size: 24)
            else
              Text(item.status, style: TextStyle(color: item.action == null ? tokens.textSecondary : tokens.accent, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    ),
  );
  }
}

class _PluginItem {
  final String id;
  final String name;
  final String description;
  final IconData icon;
  final Color color;
  final String status;
  final bool connected;
  final bool loading;
  final VoidCallback? action;

  const _PluginItem({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.color,
    required this.status,
    required this.connected,
    this.loading = false,
    required this.action,
  });
}
