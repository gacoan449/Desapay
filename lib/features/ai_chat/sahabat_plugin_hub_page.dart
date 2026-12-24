import 'dart:async';
import 'dart:convert';
import 'package:app_links/app_links.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

class SahabatPluginHubPage extends StatefulWidget {
  const SahabatPluginHubPage({super.key});
  @override
  State<SahabatPluginHubPage> createState() => _SahabatPluginHubPageState();
}

class _SahabatPluginHubPageState extends State<SahabatPluginHubPage> {
  final _search = TextEditingController();
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  bool _loading = true;
  bool _connecting = false;
  bool _githubConnected = false;
  String? _githubUsername;
  String? _error;

  @override
  void initState() {
    super.initState();
    _linkSubscription = _appLinks.uriLinkStream.listen(_handleLink);
    _appLinks.getInitialLink().then((uri) { if (uri != null) _handleLink(uri); }).catchError((_) {});
    _refreshStatus();
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Silakan login kembali.');
    final token = await user.getIdToken();
    if (token == null) throw StateError('Sesi login tidak tersedia.');
    return token;
  }

  Future<Map<String, dynamic>> _call(String function, Map<String, dynamic> body) async {
    final token = await _token();
    final response = await http.post(
      Uri.parse('$_supabaseUrl/functions/v1/$function'),
      headers: {
        'apikey': _supabaseKey,
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw StateError('Respons server tidak valid.');
    final data = Map<String, dynamic>.from(decoded);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = data['error']?.toString() ?? 'request_failed';
      final missing = data['missing'] is List
          ? (data['missing'] as List).map((value) => value.toString()).join(', ')
          : '';
      if (error == 'server_not_configured') {
        throw StateError(
          'Server OAuth GitHub belum lengkap. Secret yang belum tersedia: ${missing.isEmpty ? 'periksa konfigurasi Supabase' : missing}.',
        );
      }
      throw StateError((data['message'] ?? error).toString());
    }
    return data;
  }

  Future<void> _refreshStatus() async {
    try {
      final status = await _call('github-executor', {'action': 'status'});
      if (!mounted) return;
      setState(() {
        _githubConnected = status['connected'] == true;
        _githubUsername = status['username']?.toString();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _connectGithub() async {
    if (_connecting) return;
    setState(() { _connecting = true; _error = null; });
    try {
      final result = await _call('github-oauth-start', {});
      final uri = Uri.parse(result['url'].toString());
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('Browser tidak dapat dibuka.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _handleLink(Uri uri) {
    if (uri.scheme != 'desapay' || uri.host != 'oauth-callback' ||
        uri.queryParameters['provider'] != 'github') return;
    if (uri.queryParameters['status'] == 'success') {
      _refreshStatus();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('GitHub berhasil terhubung.')),
      );
    } else {
      final reason = uri.queryParameters['reason'] ?? 'oauth_failed';
      setState(() => _error = 'Koneksi GitHub gagal: $reason');
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final popular = <_PluginItem>[
      _PluginItem('GitHub', 'Kelola repo, file, branch, Pull Request, dan deploy', Icons.code_rounded, const Color(0xFF8B9AAF), _githubConnected ? 'Terhubung' : 'Hubungkan', _connectGithub),
      _PluginItem('Google Drive', 'Drive, Docs, Sheets, dan Slides', Icons.add_to_drive_rounded, const Color(0xFF34A853), 'Segera hadir', null),
      _PluginItem('Google Calendar', 'Kelola agenda dan jadwal', Icons.calendar_month_rounded, const Color(0xFF4285F4), 'Segera hadir', null),
      _PluginItem('Gmail', 'Baca dan kelola email', Icons.mail_rounded, const Color(0xFFEA4335), 'Segera hadir', null),
      _PluginItem('Outlook Email', 'Kelola kotak masuk Outlook', Icons.mark_email_unread_rounded, const Color(0xFF0A84FF), 'Segera hadir', null),
    ];
    final filtered = popular.where((p) => query.isEmpty || p.name.toLowerCase().contains(query) || p.description.toLowerCase().contains(query)).toList();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
          style: IconButton.styleFrom(backgroundColor: const Color(0xFF242424), shape: const CircleBorder()),
        ),
        title: PopupMenuButton<String>(
          tooltip: 'Kategori plugin',
          onSelected: (_) {},
          itemBuilder: (_) => const [PopupMenuItem(value: 'all', child: Text('Semua plugin')), PopupMenuItem(value: 'installed', child: Text('Sudah terinstal'))],
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Plugin', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            SizedBox(width: 6),
            Icon(Icons.keyboard_arrow_down_rounded),
          ]),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 18), children: [
            const Text('Sudah Terinstal  ›', style: TextStyle(color: Color(0xFFE6E6E6), fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 20),
            SizedBox(height: 62, child: ListView(scrollDirection: Axis.horizontal, children: [
              _installedIcon(Icons.code_rounded, const Color(0xFF242424), _githubConnected),
              _installedIcon(Icons.auto_awesome_rounded, const Color(0xFF0F766E), true),
              _installedIcon(Icons.receipt_long_rounded, const Color(0xFF1D4ED8), true),
              _installedIcon(Icons.support_agent_rounded, const Color(0xFF166534), true),
            ])),
            const SizedBox(height: 26),
            const Text('Populer  ›', style: TextStyle(color: Color(0xFFE6E6E6), fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            if (_loading) const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator())),
            for (final item in filtered) _pluginRow(item),
            const SizedBox(height: 26),
            const Text('Baru & Patut Dicoba  ›', style: TextStyle(color: Color(0xFFE6E6E6), fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            _pluginRow(_PluginItem('Sahabat DesaPay Tools', 'Tools bawaan Sahabat untuk analisis transaksi, ringkas struk, dan otomasi bisnis', Icons.auto_awesome_rounded, const Color(0xFF0EA5E9), 'Bawaan aplikasi', null)),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12))),
          ])),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            color: Colors.black,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Cari plugin',
                hintStyle: const TextStyle(color: Color(0xFFBDBDBD)),
                prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFBDBDBD)),
                filled: true,
                fillColor: const Color(0xFF303030),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _installedIcon(IconData icon, Color color, bool active) => Container(
    width: 62, height: 58, margin: const EdgeInsets.only(right: 12),
    decoration: BoxDecoration(color: active ? color : Colors.black, border: Border.all(color: const Color(0xFF303030)), borderRadius: BorderRadius.circular(16)),
    child: Icon(icon, color: active ? Colors.white : const Color(0xFF777777), size: 30),
  );

  Widget _pluginRow(_PluginItem item) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: InkWell(
      onTap: item.action,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Container(width: 58, height: 58, decoration: BoxDecoration(border: Border.all(color: const Color(0xFF252525)), borderRadius: BorderRadius.circular(14)), child: Icon(item.icon, color: item.color, size: 34)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(item.description, style: const TextStyle(color: Color(0xFFBDBDBD), fontSize: 13, height: 1.35)),
            if (item.name == 'GitHub' && _githubConnected && _githubUsername != null) Text('Akun: $_githubUsername', style: const TextStyle(color: Color(0xFF34D399), fontSize: 12)),
          ])),
          const SizedBox(width: 8),
          if (item.name == 'GitHub')
            _connecting ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) :
            Icon(_githubConnected ? Icons.check_circle_rounded : Icons.add_rounded, color: _githubConnected ? const Color(0xFF34D399) : const Color(0xFFBDBDBD), size: 26)
          else Text(item.status, style: const TextStyle(color: Color(0xFF888888), fontSize: 11)),
        ]),
      ),
    ),
  );
}

class _PluginItem {
  final String name, description, status;
  final IconData icon;
  final Color color;
  final VoidCallback? action;
  const _PluginItem(this.name, this.description, this.icon, this.color, this.status, this.action);
}
