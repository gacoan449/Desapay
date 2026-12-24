import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/hybrid_backend_service.dart';
import '../home/models/home_banner.dart';
import '../home/repositories/home_banner_repository.dart';
import 'widgets/sahabat_markdown_view.dart';
import 'widgets/slim_chat_promo_strip.dart';

const _blue = Color(0xFF125BC3);
const _sky = Color(0xFF08A7E8);
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

const _quickReplies = [
  'Cek transaksi terakhir',
  'Cara tukar koin',
  'Kendala saldo/transaksi',
  'Cara isi saldo DesaPay',
];

class SahabatDesaPayPage extends StatefulWidget {
  const SahabatDesaPayPage({super.key});
  @override
  State<SahabatDesaPayPage> createState() => _SahabatDesaPayPageState();
}

class _SahabatDesaPayPageState extends State<SahabatDesaPayPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final HomeBannerRepository _bannerRepository = HomeBannerRepository();
  late final Stream<List<HomeBanner>> _chatBanners;
  final List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _threads = [];
  bool _sending = false;
  bool _saveHistory = true;
  bool _enabled = true;
  int _remaining = 20;
  int _dailyLimit = 20;
  int _context = 6;
  int _walletBalance = 0;
  int _dailySpendLimitRp = 5000;
  int _dailySpentRp = 0;
  List<Map<String, dynamic>> _tiers = [];
  String _selectedTierId = 'gratis';
  String _selectedModelId = 'gemma-4-26b-a4b-it';
  String _tone = 'santai';
  String _maintenance = '';
  String _streamStatus = '';
  final ImagePicker _picker = ImagePicker();
  final List<Map<String, dynamic>> _pendingAttachments = [];
  Completer<void>? _activeAbort;
  int _requestGeneration = 0;

  Map<String, dynamic> get _activeTier => _tiers.firstWhere(
        (tier) => tier['id'] == _selectedTierId,
        orElse: () => _tiers.isNotEmpty ? _tiers.first : <String, dynamic>{'id': 'gratis', 'paid': false, 'models': []},
      );
  bool get _isPaidMode => _activeTier['paid'] == true;
  bool get _isAgentMode => _activeTier['agent_mode'] == true;
  List<Map<String, dynamic>> get _activeModels {
    final raw = _activeTier['models'];
    return raw is List
        ? raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
        : <Map<String, dynamic>>[];
  }

  void _selectTier(String id) {
    setState(() {
      _selectedTierId = id;
      final models = _activeModels;
      if (models.isNotEmpty) _selectedModelId = models.first['id'].toString();
    });
  }

  @override
  void initState() {
    super.initState();
    _chatBanners = _bannerRepository.watchBanners(
      includeDefaults: false,
      placement: 'chat_ai',
    );
    _loadLocal();
    _refresh();
  }

  @override
  void dispose() {
    _requestGeneration++;
    final abort = _activeAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _activeAbort = null;
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'guest';
  String get _storageKey => 'sahabat_threads_$_uid';

  Future<void> _loadLocal() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_storageKey);
    if (raw != null) {
      try {
        _threads = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  Future<void> _persist() async {
    if (!_saveHistory) return;
    final p = await SharedPreferences.getInstance();
    await p.setString(_storageKey, jsonEncode(_threads));
  }

  Future<String> _requireAuthToken() async {
    if (!HybridBackendService.isConfigured) {
      throw StateError('Backend Supabase belum dikonfigurasi pada APK.');
    }
    await HybridBackendService.initialize();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Silakan login kembali.');
    final token = await user.getIdToken();
    if (token == null) throw StateError('Sesi login tidak tersedia.');
    return token;
  }

  Future<Map<String, dynamic>> _invokeJson(
    String method, {
    Map<String, dynamic>? body,
    String functionName = 'sahabat-desapay',
  }) async {
    final token = await _requireAuthToken();
    final uri = Uri.parse('$_supabaseUrl/functions/v1/$functionName');
    final request = http.Request(method, uri);
    request.headers.addAll({
      'apikey': _supabaseKey,
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    });
    if (body != null) request.body = jsonEncode(body);
    final client = http.Client();
    try {
      final streamed = await client.send(request);
      final res = await http.Response.fromStream(streamed);
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) throw StateError('Respons Sahabat tidak valid.');
      final data = Map<String, dynamic>.from(decoded);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (res.statusCode == 429) data['_status'] = 429;
        throw _ChatException(data);
      }
      return data;
    } finally {
      client.close();
    }
  }

  Future<void> _refresh() async {
    try {
      final d = await _invokeJson('GET');
      if (mounted) setState(() => _applyStatus(d));
      try {
        final payg = await _invokeJson('GET', functionName: 'sahabat-desapay-payg');
        if (mounted) setState(() {
          _walletBalance = (payg['walletBalance'] as num?)?.toInt() ?? _walletBalance;
          _dailySpendLimitRp = (payg['dailySpendLimitRp'] as num?)?.toInt() ?? _dailySpendLimitRp;
          _dailySpentRp = (payg['dailySpentRp'] as num?)?.toInt() ?? _dailySpentRp;
          final rawTiers = payg['tiers'];
          if (rawTiers is List && rawTiers.isNotEmpty) {
            _tiers = rawTiers.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
            if (!_tiers.any((tier) => tier['id'] == _selectedTierId)) _selectedTierId = _tiers.first['id'].toString();
            final models = _activeModels;
            if (models.isNotEmpty && !models.any((model) => model['id'] == _selectedModelId)) {
              _selectedModelId = models.first['id'].toString();
            }
          }
        });
      } catch (_) {
        // PAYG endpoint can be deployed independently; free streaming remains available.
      }
    } catch (e) {
      if (mounted) setState(() => _maintenance = e.toString());
    }
  }

  void _applyStatus(Map<String, dynamic> d) {
    _enabled = d['enabled'] == true;
    _dailyLimit = (d['dailyLimit'] as num?)?.toInt() ?? 20;
    _remaining = (d['remaining'] as num?)?.toInt() ?? 20;
    _context = (d['maxContextMessages'] as num?)?.toInt() ?? 6;
    _maintenance = (d['maintenanceMessage'] ?? '').toString();
  }

  Future<void> _send([String? starter]) async {
    final rawMessage = (starter ?? _input.text).trim();
    final hasAttachments = starter == null && _pendingAttachments.isNotEmpty;
    final message = rawMessage.isNotEmpty
        ? rawMessage
        : (hasAttachments
            ? 'Tolong baca dan jelaskan isi lampiran ini.'
            : '');
    if (message.isEmpty || _sending || (!_isPaidMode && _remaining <= 0) || !_enabled) return;
    if (message.length > (_isPaidMode ? 4000 : 600)) {
      _snack(_isPaidMode ? 'Maksimal 4.000 karakter ya.' : 'Maksimal 600 karakter ya.');
      return;
    }

    final attachmentsToSend = hasAttachments
        ? List<Map<String, dynamic>>.from(_pendingAttachments)
        : <Map<String, dynamic>>[];

    final generation = ++_requestGeneration;
    final abort = Completer<void>();
    _activeAbort = abort;
    _input.clear();

    final userMsg = <String, dynamic>{
      'role': 'user',
      'text': message,
      if (attachmentsToSend.isNotEmpty)
        'attachments': attachmentsToSend
            .map((a) => {'name': a['name'], 'mimeType': a['mimeType']})
            .toList(),
      'time': DateTime.now().toIso8601String(),
    };
    final aiIndex = _messages.length + 1;
    final aiMsg = <String, dynamic>{
      'role': 'ai',
      'text': '',
      'streaming': true,
      'time': DateTime.now().toIso8601String(),
    };

    setState(() {
      _sending = true;
      _streamStatus = attachmentsToSend.isNotEmpty
          ? 'Mengunggah & menganalisis lampiran...'
          : 'Menghubungkan...';
      _pendingAttachments.clear();
      _messages.add(userMsg);
      _messages.add(aiMsg);
    });
    _toBottom();

    final client = http.Client();
    try {
      final token = await _requireAuthToken();
      final uri = Uri.parse('$_supabaseUrl/functions/v1/sahabat-desapay');
      final history = _messages.length > 2
          ? _messages
              .sublist(0, _messages.length - 2)
              .take(_context)
              .map((m) => {
                    'role': m['role'] == 'ai' ? 'model' : 'user',
                    'text': m['text'],
                  })
              .toList()
          : <Map<String, dynamic>>[];

      // Paid tiers use the isolated billing endpoint; the free path below keeps SSE streaming.
      if (_isPaidMode) {
        if (attachmentsToSend.isNotEmpty) {
          throw _ChatException({
            'message': 'Lampiran saat ini tersedia pada Mode Gratis. Untuk memakai mode berbayar, kirim pertanyaan tanpa lampiran.',
            '_status': 400,
          });
        }
        final paidRequest = http.AbortableRequest(
          'POST',
          Uri.parse('$_supabaseUrl/functions/v1/sahabat-desapay-payg'),
          abortTrigger: abort.future,
        );
        paidRequest.headers.addAll({
          'apikey': _supabaseKey,
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        });
        paidRequest.body = jsonEncode({
          'message': message,
          'history': history,
          'tone': _tone,
          'tier': _selectedTierId,
          'model': _selectedModelId,
          'agentMode': _isAgentMode,
          'refId': 'ai_${_uid}_${DateTime.now().microsecondsSinceEpoch}_${math.Random.secure().nextInt(1 << 32)}',
        });
        final paidResponse = await client.send(paidRequest);
        final paidBody = await http.Response.fromStream(paidResponse);
        final decoded = jsonDecode(paidBody.body);
        final data = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
        if (paidResponse.statusCode < 200 || paidResponse.statusCode >= 300) {
          data['_status'] = paidResponse.statusCode;
          throw _ChatException(data);
        }
        if (generation != _requestGeneration) return;
        final billing = data['billing'] is Map ? Map<String, dynamic>.from(data['billing'] as Map) : null;
        setState(() {
          _messages[aiIndex]['text'] = (data['reply'] ?? 'Maaf, belum ada jawaban.').toString();
          _messages[aiIndex]['action'] = data['action'];
          _messages[aiIndex]['billing'] = billing;
          _messages[aiIndex]['streaming'] = false;
          if (billing?['balanceAfter'] is num) _walletBalance = (billing!['balanceAfter'] as num).toInt();
          if (billing?['amountRp'] is num) _dailySpentRp += (billing!['amountRp'] as num).toInt();
        });
        await _saveThread();
        _toBottom();
        return;
      }

      final request = http.AbortableRequest(
        'POST',
        uri,
        abortTrigger: abort.future,
      );
      request.headers.addAll({
        'apikey': _supabaseKey,
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
      });
      request.body = jsonEncode({
        'message': message,
        'history': history,
        'contextLimit': _context,
        'tone': _tone,
        'stream': true,
        if (attachmentsToSend.isNotEmpty) 'attachments': attachmentsToSend,
      });

      final streamed = await client.send(request);
      final contentType = streamed.headers['content-type'] ?? '';

      // Jika backend mengembalikan JSON error / non-stream fallback
      if (streamed.statusCode < 200 ||
          streamed.statusCode >= 300 ||
          !contentType.contains('text/event-stream')) {
        final rawBody = await streamed.stream.bytesToString();
        Map<String, dynamic> data = {};
        try {
          final decoded = jsonDecode(rawBody);
          if (decoded is Map) data = Map<String, dynamic>.from(decoded);
        } catch (_) {}
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          if (streamed.statusCode == 429) data['_status'] = 429;
          throw _ChatException(data);
        }
        if (generation != _requestGeneration) return;
        setState(() {
          _remaining = (data['remaining'] as num?)?.toInt() ?? (_remaining - 1);
          _messages[aiIndex]['text'] =
              (data['reply'] ?? 'Maaf, belum ada jawaban.').toString();
          _messages[aiIndex]['action'] = data['action'];
          _messages[aiIndex]['sources'] = data['sources'];
          _messages[aiIndex]['streaming'] = false;
        });
        await _saveThread();
        _toBottom();
        return;
      }

      // Parser SSE real-time
      String buffer = '';
      String currentEvent = 'message';
      await for (final chunk in streamed.stream.transform(utf8.decoder)) {
        if (generation != _requestGeneration) break;
        buffer += chunk;
        final lines = buffer.split('\n');
        buffer = lines.removeLast();

        for (final rawLine in lines) {
          final line = rawLine.trimRight();
          if (line.isEmpty) {
            currentEvent = 'message';
            continue;
          }
          if (line.startsWith(':')) continue; // keep-alive comment
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
            continue;
          }
          if (line.startsWith('data:')) {
            final dataStr = line.substring(5).trim();
            if (dataStr.isEmpty) continue;
            Map<String, dynamic> payload = {};
            try {
              final decoded = jsonDecode(dataStr);
              if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
            } catch (_) {
              continue;
            }
            if (generation != _requestGeneration) break;

            if (currentEvent == 'status') {
              setState(() {
                _streamStatus = (payload['message'] ?? '').toString();
              });
            } else if (currentEvent == 'delta') {
              final piece = (payload['text'] ?? '').toString();
              if (piece.isNotEmpty) {
                setState(() {
                  _streamStatus = '';
                  _messages[aiIndex]['text'] =
                      '${_messages[aiIndex]['text'] ?? ''}$piece';
                });
                _toBottom();
              }
            } else if (currentEvent == 'done') {
              setState(() {
                _streamStatus = '';
                _remaining = (payload['remaining'] as num?)?.toInt() ?? _remaining;
                final fullReply = (payload['reply'] ?? '').toString();
                if (fullReply.isNotEmpty) {
                  _messages[aiIndex]['text'] = fullReply;
                }
                _messages[aiIndex]['action'] = payload['action'];
                _messages[aiIndex]['sources'] = payload['sources'];
                _messages[aiIndex]['streaming'] = false;
              });
              await _saveThread();
              _toBottom();
            } else if (currentEvent == 'error') {
              throw _ChatException(payload);
            }
          }
        }
      }
    } on _ChatException catch (e) {
      if (generation != _requestGeneration) return;
      if (e.status == 429) setState(() => _remaining = 0);
      setState(() {
        _messages[aiIndex]['text'] = e.data['message'] ??
            'Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!';
        if (e.status == 402) {
          _messages[aiIndex]['action'] = {'label': 'Top Up Saldo', 'target': 'wallet'};
          _messages[aiIndex]['offerFreeFallback'] = true;
        }
        _messages[aiIndex]['streaming'] = false;
      });
      await _saveThread();
    } catch (e) {
      if (generation == _requestGeneration) {
        setState(() {
          final current = (_messages[aiIndex]['text'] ?? '').toString();
          _messages[aiIndex]['text'] = current.isNotEmpty
              ? current
              : 'Maaf, Sahabat belum bisa tersambung. Periksa koneksi lalu coba lagi ya.';
          _messages[aiIndex]['streaming'] = false;
        });
        if (mounted) _snack(e.toString());
      }
    } finally {
      client.close();
      if (generation == _requestGeneration) {
        _activeAbort = null;
        if (mounted) {
          setState(() {
            _sending = false;
            _streamStatus = '';
            if (aiIndex < _messages.length) {
              _messages[aiIndex]['streaming'] = false;
            }
          });
        }
      }
    }
  }

  Future<void> _saveThread() async {
    if (_messages.isEmpty) return;
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final old = _threads.indexWhere((t) => t['active'] == true);
    final thread = {
      'id': id,
      'title': (_messages.first['text'] ?? 'Obrolan baru').toString(),
      'messages': _messages.map((m) => Map<String, dynamic>.from(m)).toList(),
      'updated': DateTime.now().toIso8601String(),
      'pinned': false,
      'active': true,
    };
    if (old >= 0) _threads.removeAt(old);
    _threads.insert(0, thread);
    await _persist();
  }

  void _newChat() {
    for (final thread in _threads) {
      thread['active'] = false;
    }
    setState(() => _messages.clear());
    _persist();
  }

  void _stop() {
    if (!_sending) return;
    _requestGeneration++;
    final abort = _activeAbort;
    _activeAbort = null;
    if (abort != null && !abort.isCompleted) abort.complete();
    setState(() {
      _sending = false;
      _streamStatus = '';
      if (_messages.isNotEmpty && _messages.last['role'] == 'ai') {
        _messages.last['streaming'] = false;
        final txt = (_messages.last['text'] ?? '').toString().trim();
        if (txt.isEmpty) {
          _messages.last['text'] = 'Balasan dihentikan.';
        }
      }
    });
    _saveThread();
    _toBottom();
  }

  void _repeatLast() {
    final previous = _messages.where((x) => x['role'] == 'user').toList();
    if (previous.isNotEmpty) _send(previous.last['text']?.toString());
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _snack(String s) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  ({IconData icon, Color accent, String badge, String description}) _tierMeta(
      Map<String, dynamic> tier) {
    final id = (tier['id'] ?? '').toString().toLowerCase();
    final isPaid = tier['paid'] == true;
    final isAgent = tier['agent_mode'] == true;
    if (!isPaid || id == 'gratis') {
      return (
        icon: Icons.bolt_rounded,
        accent: const Color(0xFF3B82F6),
        badge: '$_dailyLimit/hari',
        description: 'Cepat untuk obrolan, curhat & tanya harian',
      );
    }
    if (id == 'hemat') {
      return (
        icon: Icons.savings_rounded,
        accent: const Color(0xFF2DD4BF),
        badge: 'Irit Saldo',
        description: 'Lebih cepat & hemat untuk tugas ringan & ringkasan',
      );
    }
    if (id == 'sedang' || id == 'plus') {
      return (
        icon: Icons.auto_awesome_rounded,
        accent: const Color(0xFFA855F7),
        badge: 'Seimbang',
        description: 'Pas untuk riset, penulisan & bantu tugas harian',
      );
    }
    return (
      icon: isAgent ? Icons.code_rounded : Icons.workspace_premium_rounded,
      accent: const Color(0xFFF59E0B),
      badge: isAgent ? 'Agen Coding' : 'Paling Pintar',
      description: 'Agen coding, debugging & penalaran tingkat tinggi',
    );
  }

  Future<void> _openModelPicker() async {
    if (_tiers.isEmpty) return;
    String tempTierId = _selectedTierId;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          return Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0E1628),
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(
                top: BorderSide(color: Color(0xFF1F2B44), width: 1),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.viewPaddingOf(sheetContext).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF334155),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Pilih Model Sahabat DesaPay',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pindah kapan saja. Model berbayar memotong saldo hanya saat dipakai.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 20),
                for (final tier in _tiers) ...[
                  Builder(
                    builder: (_) {
                      final tierId = tier['id'].toString();
                      final isSelected = tempTierId == tierId;
                      final isPaid = tier['paid'] == true;
                      final meta = _tierMeta(tier);
                      final displayLabel = tierId == 'sedang'
                          ? 'Plus'
                          : (tier['label'] ?? tierId).toString();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => refreshSheet(() => tempTierId = tierId),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF152544)
                                  : const Color(0xFF141E33),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF3B82F6)
                                    : const Color(0xFF23304A),
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: meta.accent.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: meta.accent.withOpacity(0.35),
                                    ),
                                  ),
                                  child: Icon(meta.icon, color: meta.accent, size: 25),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            displayLabel,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 16.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: meta.accent.withOpacity(0.18),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              meta.badge,
                                              style: TextStyle(
                                                color: meta.accent,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        meta.description,
                                        style: const TextStyle(
                                          color: Color(0xFF94A3B8),
                                          fontSize: 12.5,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                if (isSelected)
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    color: Color(0xFF3B82F6),
                                    size: 26,
                                  )
                                else if (isPaid)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1F2B44),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      'Pakai Saldo',
                                      style: TextStyle(
                                        color: Color(0xFFCBD5E1),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: () {
                      _selectTier(tempTierId);
                      Navigator.pop(sheetContext);
                    },
                    child: const Text(
                      'Gunakan Model Ini',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _settings() async {
    String tone = _tone;
    int ctx = _context;
    bool save = _saveHistory;
    int spendLimit = _dailySpendLimitRp.clamp(0, 100000).toInt();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (c) => SafeArea(
        top: false,
        child: StatefulBuilder(
          builder: (c, set) => Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              20,
              22,
              MediaQuery.viewInsetsOf(c).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Text(
                    'Pengaturan Ngobrol & Hemat Token',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Atur panjang ingatan dan gaya bahasa agar kuota tetap awet.',
                  style: TextStyle(color: Theme.of(c).hintColor),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Gaya bahasa',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in ['santai', 'seimbang', 'solutif'])
                      ChoiceChip(
                        label: Text(t[0].toUpperCase() + t.substring(1)),
                        selected: tone == t,
                        onSelected: (_) => set(() => tone = t),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Panjang konteks',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                for (final n in [4, 6, 10])
                  RadioListTile<int>(
                    contentPadding: EdgeInsets.zero,
                    value: n,
                    groupValue: ctx,
                    title: Text(
                      n == 4
                          ? 'Hemat · 4 pesan'
                          : n == 6
                              ? 'Standar · 6 pesan'
                              : 'Panjang · 10 pesan',
                    ),
                    subtitle: n > _context
                        ? Text('Dibatasi admin (maks. $_context)')
                        : null,
                    onChanged: n > _context ? null : (v) => set(() => ctx = v ?? ctx),
                  ),
                if (_tiers.any((tier) => tier['paid'] == true)) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Batas pengeluaran AI per hari',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    spendLimit == 0
                        ? 'Rp0 · Mode berbayar dinonaktifkan'
                        : 'Maksimal Rp${spendLimit.toString()} per hari',
                    style: TextStyle(color: Theme.of(c).hintColor),
                  ),
                  Slider(
                    value: spendLimit.toDouble(),
                    min: 0,
                    max: 100000,
                    divisions: 200,
                    label: 'Rp${spendLimit.toString()}',
                    onChanged: (value) => set(() => spendLimit = value.round()),
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: save,
                  title: const Text('Simpan riwayat obrolan'),
                  subtitle: const Text('Riwayat tersimpan lokal pada perangkat ini.'),
                  onChanged: (v) => set(() => save = v),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      try {
                        if (_tiers.any((tier) => tier['paid'] == true)) {
                          await _invokeJson(
                            'POST',
                            functionName: 'sahabat-desapay-payg',
                            body: {
                              'action': 'set_spend_limit',
                              'dailySpendLimitRp': spendLimit,
                            },
                          );
                        }
                        if (!mounted) return;
                        setState(() {
                          _tone = tone;
                          _context = ctx;
                          _saveHistory = save;
                          _dailySpendLimitRp = spendLimit;
                        });
                        Navigator.pop(c);
                      } catch (error) {
                        _snack('Batas pengeluaran belum berhasil disimpan. Coba lagi ya.');
                      }
                    },
                    child: const Text('Simpan pengaturan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _history() async {
    final search = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .65,
            child: Column(
              children: [
                const Text(
                  'Riwayat Obrolan',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: search,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Cari obrolan...',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => refreshSheet(() {}),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView(
                    children: [
                      for (final thread in _threads.where((item) =>
                          (item['title'] ?? '')
                              .toString()
                              .toLowerCase()
                              .contains(search.text.toLowerCase())))
                        ListTile(
                          leading: Icon(
                            thread['pinned'] == true
                                ? Icons.push_pin
                                : Icons.chat_bubble_outline,
                            color: _blue,
                          ),
                          title: Text((thread['title'] ?? 'Obrolan').toString()),
                          subtitle: Text(
                            (thread['updated'] ?? '').toString(),
                            maxLines: 1,
                          ),
                          onTap: () {
                            setState(() {
                              for (final item in _threads) {
                                item['active'] = false;
                              }
                              thread['active'] = true;
                              _messages
                                ..clear()
                                ..addAll((thread['messages'] as List? ?? [])
                                    .whereType<Map>()
                                    .map((item) =>
                                        Map<String, dynamic>.from(item)));
                            });
                            _persist();
                            Navigator.pop(sheetContext);
                            _toBottom();
                          },
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'pin') {
                                thread['pinned'] = thread['pinned'] != true;
                              } else if (value == 'delete') {
                                _threads.remove(thread);
                              }
                              await _persist();
                              refreshSheet(() {});
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'pin',
                                child: Text('Pin / Lepas pin'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Hapus'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    search.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_pendingAttachments.length >= 3) {
      _snack('Maksimal 3 lampiran per pesan.');
      return;
    }
    try {
      // Kompresi otomatis sisi klien (max 1280px, JPEG quality 72%)
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 72,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 3 * 1024 * 1024) {
        _snack('Ukuran gambar melebihi 3 MB setelah kompresi.');
        return;
      }
      final name = file.name.isNotEmpty ? file.name : 'foto.jpg';
      final lower = name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      setState(() {
        _pendingAttachments.add({
          'name': name,
          'mimeType': mime,
          'sizeBytes': bytes.length,
          'dataBase64': base64Encode(bytes),
        });
      });
    } catch (e) {
      _snack('Gagal mengambil gambar: $e');
    }
  }

  Future<void> _pickDocument() async {
    if (_pendingAttachments.length >= 3) {
      _snack('Maksimal 3 lampiran per pesan.');
      return;
    }
    try {
      // file_picker v12 memakai API statis dan mengembalikan List<PlatformFile>.
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'txt', 'md', 'csv'],
      );
      if (files.isEmpty) return;
      final f = files.first;
      final bytes = await f.readAsBytes();
      if (bytes == null) {
        _snack('File tidak dapat dibaca.');
        return;
      }
      if (bytes.length > 3 * 1024 * 1024) {
        _snack('Ukuran dokumen maksimal 3 MB.');
        return;
      }
      final ext = (f.extension ?? '').toLowerCase();
      final mime = ext == 'pdf'
          ? 'application/pdf'
          : (ext == 'csv'
              ? 'text/csv'
              : (ext == 'md' ? 'text/markdown' : 'text/plain'));
      setState(() {
        _pendingAttachments.add({
          'name': f.name,
          'mimeType': mime,
          'sizeBytes': bytes.length,
          'dataBase64': base64Encode(bytes),
        });
      });
    } catch (e) {
      _snack('Gagal memilih dokumen: $e');
    }
  }

  Future<void> _pickAttachment() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF4F7FB);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final ink = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.45 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row: Sparkle + Title + PRO & MEDIA pill + Close button
              Row(
                children: [
                  ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      colors: [
                        Color(0xFF2563EB),
                        Color(0xFF8B5CF6),
                        Color(0xFFF59E0B),
                      ],
                    ).createShader(bounds),
                    child: const Icon(
                      Icons.auto_awesome,
                      size: 26,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Alat & Plugin AI',
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      color: ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFF3B82F6),
                          Color(0xFF8B5CF6),
                          Color(0xFFF59E0B),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6366F1).withOpacity(0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                        SizedBox(width: 2),
                        Text(
                          'PRO & MEDIA',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: () => Navigator.pop(c),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // 2x3 Grid of glossy corporate tool cards
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                crossAxisSpacing: 11,
                mainAxisSpacing: 11,
                childAspectRatio: 1.08,
                children: [
                  _pluginGridCard(
                    cardBg: cardBg,
                    border: border,
                    ink: ink,
                    muted: muted,
                    isDark: isDark,
                    icon: Icons.camera_alt_rounded,
                    gradColors: const [Color(0xFF475569), Color(0xFF6366F1)],
                    title: 'Kamera',
                    subtitle: 'Ambil & Scan Foto',
                    badge: 'HD',
                    badgeGradient: null,
                    onTap: () {
                      Navigator.pop(c);
                      _pickImage(ImageSource.camera);
                    },
                  ),
                  _pluginGridCard(
                    cardBg: cardBg,
                    border: border,
                    ink: ink,
                    muted: muted,
                    isDark: isDark,
                    icon: Icons.photo_library_rounded,
                    gradColors: const [Color(0xFF38BDF8), Color(0xFFA855F7)],
                    title: 'Galeri',
                    subtitle: 'Pilih Foto & Media',
                    badge: null,
                    badgeGradient: null,
                    onTap: () {
                      Navigator.pop(c);
                      _pickImage(ImageSource.gallery);
                    },
                  ),
                  _pluginGridCard(
                    cardBg: cardBg,
                    border: border,
                    ink: ink,
                    muted: muted,
                    isDark: isDark,
                    icon: Icons.picture_as_pdf_rounded,
                    gradColors: const [Color(0xFFEF4444), Color(0xFFF97316)],
                    title: 'Baca PDF',
                    subtitle: 'Analisis Dokumen',
                    badge: 'AI SCAN',
                    badgeGradient: const [
                      Color(0xFF3B82F6),
                      Color(0xFFA855F7),
                    ],
                    onTap: () {
                      Navigator.pop(c);
                      _pickDocument();
                    },
                  ),
                  _pluginGridCard(
                    cardBg: cardBg,
                    border: border,
                    ink: ink,
                    muted: muted,
                    isDark: isDark,
                    icon: Icons.qr_code_scanner_rounded,
                    gradColors: const [Color(0xFF10B981), Color(0xFF0EA5E9)],
                    title: 'Scan Struk',
                    subtitle: 'Cek Nota & PPOB',
                    badge: 'PPOB',
                    badgeGradient: null,
                    onTap: () {
                      Navigator.pop(c);
                      _pickImage(ImageSource.camera);
                    },
                  ),
                  _pluginGridCard(
                    cardBg: cardBg,
                    border: border,
                    ink: ink,
                    muted: muted,
                    isDark: isDark,
                    icon: Icons.mic_rounded,
                    gradColors: const [Color(0xFF6366F1), Color(0xFFEC4899)],
                    title: 'Rekam Suara',
                    subtitle: 'Kirim Voice Note',
                    badge: null,
                    badgeGradient: null,
                    onTap: () {
                      Navigator.pop(c);
                      _snack('Fitur Rekam Suara / Voice Note segera hadir.');
                    },
                  ),
                  _pluginGridCard(
                    cardBg: cardBg,
                    border: border,
                    ink: ink,
                    muted: muted,
                    isDark: isDark,
                    icon: Icons.extension_rounded,
                    gradColors: const [Color(0xFF22C55E), Color(0xFF8B5CF6)],
                    title: 'Plugin Hub',
                    subtitle: 'Tambah Fitur AI',
                    badge: null,
                    badgeGradient: null,
                    onTap: () {
                      Navigator.pop(c);
                      _openPluginHub();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pluginGridCard({
    required Color cardBg,
    required Color border,
    required Color ink,
    required Color muted,
    required bool isDark,
    required IconData icon,
    required List<Color> gradColors,
    required String title,
    required String subtitle,
    required String? badge,
    required List<Color>? badgeGradient,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.22 : 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: gradColors,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: gradColors.first.withOpacity(0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Stack(
                          children: [
                            Positioned(
                              top: -12,
                              left: -8,
                              right: -8,
                              height: 30,
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.white.withOpacity(0.38),
                                      Colors.white.withOpacity(0.04),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                ),
                              ),
                            ),
                            Center(
                              child: Icon(icon, size: 30, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      right: -5,
                      top: -5,
                      child: Icon(
                        Icons.auto_awesome,
                        size: 16,
                        color: gradColors.last.withOpacity(0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeGradient == null
                          ? (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFF1F5F9))
                          : null,
                      gradient: badgeGradient != null
                          ? LinearGradient(colors: badgeGradient)
                          : null,
                      borderRadius: BorderRadius.circular(999),
                      border: badgeGradient == null
                          ? Border.all(color: border)
                          : null,
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: badgeGradient != null ? Colors.white : muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPluginHub() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final plugins = [
      (
        'Cek Transaksi PPOB',
        'Otomatis analisis status transaksi, token, dan tagihan',
        Icons.receipt_long_rounded,
        const Color(0xFF2563EB),
        true,
      ),
      (
        'Scan Struk & Nota',
        'Ekstrak nominal, kode bayar, dan nomor pelanggan dari foto',
        Icons.qr_code_scanner_rounded,
        const Color(0xFF0D9488),
        true,
      ),
      (
        'Asisten Komisi & Koin',
        'Hitung potensi komisi, cashback, dan tukar koin DesaPay',
        Icons.monetization_on_rounded,
        const Color(0xFFD97706),
        true,
      ),
      (
        'Eskalasi CS WhatsApp',
        'Terhubung langsung ke tim support resmi DesaPay',
        Icons.support_agent_rounded,
        const Color(0xFF16A34A),
        true,
      ),
    ];

    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.extension_rounded, color: _blue),
                  SizedBox(width: 8),
                  Text(
                    'Plugin Hub DesaPay AI',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final p in plugins)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: p.$4.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(p.$3, color: p.$4, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.$1,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              p.$2,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withOpacity(0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Aktif',
                          style: TextStyle(
                            color: Color(0xFF059669),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSourceUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _action(String target) {
    Navigator.pop(context, target);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B1220) : Colors.white;
    final surface = isDark ? const Color(0xFF141E30) : const Color(0xFFF4F7FD);
    final border = isDark ? const Color(0xFF24324B) : const Color(0xFFE7ECF4);
    final ink = isDark ? const Color(0xFFE6EDF7) : const Color(0xFF17243A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF7C899A);
    final accent = isDark ? _sky : _blue;
    final codeBg = isDark ? const Color(0xFF111927) : const Color(0xFFF1F5F9);

    final overlay = isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: bg,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: bg,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Column(
            children: [
              // Header
              Container(
                color: bg,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.arrow_back, color: ink),
                    ),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [_blue, _sky]),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sahabat DesaPay',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: ink,
                            ),
                          ),
                          Text(
                            '$_remaining/$_dailyLimit chat tersisa · Konteks $_context',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Riwayat Obrolan',
                      onPressed: _history,
                      icon: Icon(Icons.history, color: accent),
                    ),
                    IconButton(
                      tooltip: 'Pengaturan Hemat Token',
                      onPressed: _settings,
                      icon: Icon(Icons.tune, color: accent),
                    ),
                    IconButton(
                      tooltip: 'Obrolan Baru',
                      onPressed: _newChat,
                      icon: Icon(Icons.add_comment_outlined, color: accent),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: border),
              if (_tiers.isNotEmpty)
                Container(
                  width: double.infinity,
                  color: bg,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Builder(
                            builder: (_) {
                              final meta = _tierMeta(_activeTier);
                              final displayLabel = _activeTier['id'] == 'sedang'
                                  ? 'Plus'
                                  : (_activeTier['label'] ?? _selectedTierId)
                                      .toString();
                              return InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: _openModelPicker,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow: [
                                      BoxShadow(
                                        color: accent.withOpacity(0.22),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        meta.icon,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        displayLabel,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 17,
                                        color: Colors.white,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: _openModelPicker,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF2B2412)
                                      : const Color(0xFFFFF8E6),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF6B5320)
                                        : const Color(0xFFEBD28E),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      size: 16,
                                      color: Color(0xFFEAB308),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        'Upgrade ke Pro Plus · Hemat · Plus',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? const Color(0xFFFDE68A)
                                              : const Color(0xFF1D4ED8),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_isPaidMode) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Saldo tersedia Rp$_walletBalance · Pemakaian AI hari ini Rp$_dailySpentRp / batas Rp$_dailySpendLimitRp',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ),
                      ],
                      if (_isPaidMode && _activeModels.length > 1)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final model in _activeModels)
                                Padding(
                                  padding:
                                      const EdgeInsets.only(right: 6, top: 4),
                                  child: FilterChip(
                                    label: Text(model['label'].toString()),
                                    selected: _selectedModelId == model['id'],
                                    onSelected: (_) => setState(
                                      () => _selectedModelId =
                                          model['id'].toString(),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

              // Fitur AI Unggulan strip
              Container(
                width: double.infinity,
                color: bg,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Fitur AI Unggulan',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _featuredToolChip(
                            icon: Icons.insights_rounded,
                            iconColor: const Color(0xFF2563EB),
                            label: 'Analisis\nTransaksi',
                            isDark: isDark,
                            border: border,
                            ink: ink,
                            onTap: () => _send('Bantu analisis transaksi terakhir saya'),
                          ),
                          const SizedBox(width: 8),
                          _featuredToolChip(
                            icon: Icons.receipt_long_rounded,
                            iconColor: const Color(0xFF0D9488),
                            label: 'Ringkas\nStruk/PPOB',
                            isDark: isDark,
                            border: border,
                            ink: ink,
                            onTap: () => _send('Ringkas struk transaksi PPOB saya'),
                          ),
                          const SizedBox(width: 8),
                          _featuredToolChip(
                            icon: Icons.business_center_rounded,
                            iconColor: const Color(0xFFB45309),
                            label: 'Konsultasi\nBisnis',
                            isDark: isDark,
                            border: border,
                            ink: ink,
                            onTap: () => _send('Berikan saran bisnis dan strategi jualan DesaPay'),
                          ),
                          const SizedBox(width: 8),
                          _featuredToolChip(
                            icon: Icons.photo_camera_rounded,
                            iconColor: const Color(0xFF475569),
                            label: 'Voice &\nFoto',
                            isDark: isDark,
                            border: border,
                            ink: ink,
                            onTap: _enabled && _remaining > 0 && !_sending
                                ? _pickAttachment
                                : () {},
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: border),

              // Area Chat (Full-width AI + User Pill)
              Expanded(
                child: _messages.isEmpty
                    ? _empty(
                        isDark: isDark,
                        surface: surface,
                        border: border,
                        ink: ink,
                        muted: muted,
                        accent: accent,
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                        itemCount: _messages.length,
                        itemBuilder: (c, i) {
                          final m = _messages[i];
                          final isAi = m['role'] == 'ai';
                          final isStreaming = m['streaming'] == true;
                          final content = (m['text'] ?? '').toString();
                          final action = m['action'];

                          if (!isAi) {
                            // User message pill (compact, right aligned)
                            return Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 18, left: 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: _blue,
                                  borderRadius: const BorderRadius.only(
                                    topLeft: Radius.circular(20),
                                    topRight: Radius.circular(20),
                                    bottomLeft: Radius.circular(20),
                                    bottomRight: Radius.circular(6),
                                  ),
                                ),
                                child: Text(
                                  content,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            );
                          }

                          // AI response: Corporate rich card
                          return Container(
                            margin: const EdgeInsets.only(bottom: 18),
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF141E30) : Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF24324B)
                                    : const Color(0xFFE2E8F0),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(isDark ? 0.22 : 0.04),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [_blue, _sky],
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(
                                        Icons.auto_awesome,
                                        color: Colors.white,
                                        size: 14,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'Sahabat DesaPay',
                                            style: TextStyle(
                                              color: accent,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                          Flexible(
                                            child: Text(
                                              ' · Asisten AI Bisnis & Keuangan',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: muted,
                                                fontWeight: FontWeight.w500,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.verified_rounded,
                                            size: 15,
                                            color: accent,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isStreaming) ...[
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: accent,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (content.isEmpty && isStreaming)
                                  Text(
                                    _streamStatus.isNotEmpty
                                        ? _streamStatus
                                        : 'Sahabat sedang mengetik…',
                                    style: TextStyle(
                                      color: muted,
                                      fontStyle: FontStyle.italic,
                                      fontSize: 14,
                                    ),
                                  )
                                else
                                  SahabatMarkdownView(
                                    text: content,
                                    textColor: ink,
                                    mutedColor: muted,
                                    codeBgColor: codeBg,
                                    borderColor: border,
                                    accentColor: accent,
                                  ),
                                if (m['billing'] is Map &&
                                    (m['billing'] as Map)['amountRp'] is num)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      'Biaya: Rp${(m['billing'] as Map)['amountRp']} · Saldo tersisa: Rp${(m['billing'] as Map)['balanceAfter'] ?? _walletBalance}',
                                      style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                if (m['offerFreeFallback'] == true)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: OutlinedButton(
                                      onPressed: () => _selectTier('gratis'),
                                      child: const Text('Lanjut pakai Mode Gratis'),
                                    ),
                                  ),
                                if (action is Map && action['target'] != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: OutlinedButton.icon(
                                      onPressed: () =>
                                          _action(action['target'].toString()),
                                      icon: const Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        action['label']?.toString() ??
                                            'Buka layanan',
                                      ),
                                    ),
                                  ),
                                if (m['sources'] is List &&
                                    (m['sources'] as List).isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final src
                                            in (m['sources'] as List)
                                                .whereType<Map>())
                                          ActionChip(
                                            avatar: Icon(
                                              Icons.public_rounded,
                                              size: 14,
                                              color: accent,
                                            ),
                                            label: Text(
                                              (src['title'] ?? 'Sumber')
                                                  .toString(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: ink,
                                              ),
                                            ),
                                            backgroundColor: surface,
                                            side: BorderSide(color: border),
                                            onPressed: () => _openSourceUrl(
                                              (src['url'] ?? '').toString(),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 8),
                                Divider(height: 1, color: border.withOpacity(0.6)),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    if (content.isNotEmpty)
                                      _actionIcon(
                                        tooltip: 'Salin teks',
                                        icon: Icons.copy_rounded,
                                        color: muted,
                                        onTap: () {
                                          Clipboard.setData(
                                            ClipboardData(text: content),
                                          );
                                          _snack('Teks disalin.');
                                        },
                                      ),
                                    if (isStreaming)
                                      TextButton.icon(
                                        onPressed: _stop,
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          foregroundColor: Colors.redAccent,
                                        ),
                                        icon: const Icon(
                                          Icons.stop_circle_outlined,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'Stop generating',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      )
                                    else ...[
                                      _actionIcon(
                                        tooltip: 'Suka',
                                        icon: Icons.thumb_up_alt_outlined,
                                        color: muted,
                                        onTap: () => _snack(
                                          'Terima kasih atas penilaianmu.',
                                        ),
                                      ),
                                      _actionIcon(
                                        tooltip: 'Kurang membantu',
                                        icon: Icons.thumb_down_alt_outlined,
                                        color: muted,
                                        onTap: () => _snack('Masukan diterima.'),
                                      ),
                                      _actionIcon(
                                        tooltip: 'Jawab ulang',
                                        icon: Icons.refresh_rounded,
                                        color: muted,
                                        onTap: _repeatLast,
                                      ),
                                      _actionIcon(
                                        tooltip: 'Bagikan',
                                        icon: Icons.share_outlined,
                                        color: muted,
                                        onTap: () {
                                          Clipboard.setData(
                                            ClipboardData(text: content),
                                          );
                                          _snack('Teks siap dibagikan.');
                                        },
                                      ),
                                    ],
                                    const Spacer(),
                                    Text(
                                      'Sahabat AI',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: muted,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),

              if (!_enabled || _remaining <= 0)
                Container(
                  margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                  ),
                  child: Text(
                    !_enabled
                        ? (_maintenance.isEmpty
                            ? 'Sahabat sedang dalam perawatan.'
                            : _maintenance)
                        : 'Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!',
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                ),

              SlimChatPromoStrip(banners: _chatBanners),

              // Composer
              Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: border)),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${_tone[0].toUpperCase()}${_tone.substring(1)} · $_context konteks · ${_input.text.length}/600',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: muted, fontSize: 11),
                            ),
                          ),
                          Text(
                            'Smart AI v4.0',
                            style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_pendingAttachments.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (int idx = 0; idx < _pendingAttachments.length; idx++)
                                Chip(
                                  avatar: Icon(
                                    (_pendingAttachments[idx]['mimeType'] ?? '')
                                            .toString()
                                            .startsWith('image/')
                                        ? Icons.image_outlined
                                        : Icons.description_outlined,
                                    size: 16,
                                    color: accent,
                                  ),
                                  label: Text(
                                    (_pendingAttachments[idx]['name'] ?? 'file')
                                        .toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: ink),
                                  ),
                                  backgroundColor: bg,
                                  side: BorderSide(color: border),
                                  deleteIconColor: muted,
                                  onDeleted: () => setState(
                                    () => _pendingAttachments.removeAt(idx),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            maxLength: _isPaidMode ? 4000 : 600,
                            minLines: 1,
                            maxLines: 4,
                            enabled: _enabled && (_isPaidMode || _remaining > 0) && !_sending,
                            style: TextStyle(color: ink, fontSize: 14.5),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: 'Tanya, foto struk, atau analisis transaksi...',
                              hintStyle: TextStyle(color: muted, fontSize: 13.5),
                              filled: true,
                              fillColor: bg,
                              prefixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip: 'Tambah lampiran (kamera, galeri, PDF)',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _enabled && _remaining > 0 && !_sending
                                        ? _pickAttachment
                                        : null,
                                    icon: Icon(
                                      Icons.attach_file_rounded,
                                      size: 20,
                                      color: accent,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Input suara',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _snack(
                                      'Fitur input suara segera hadir.',
                                    ),
                                    icon: Icon(
                                      Icons.mic_none_rounded,
                                      size: 20,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(28),
                                borderSide: BorderSide(color: border),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(28),
                                borderSide: BorderSide(color: border),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(28),
                                borderSide: BorderSide(color: accent, width: 1.3),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 13,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: _sending ? Colors.redAccent : accent,
                          child: IconButton(
                            tooltip: _sending ? 'Stop generating' : 'Kirim',
                            onPressed: _sending ? _stop : () => _send(),
                            icon: Icon(
                              _sending ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _featuredToolChip({
    required IconData icon,
    required Color iconColor,
    required String label,
    required bool isDark,
    required Color border,
    required Color ink,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141E30) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF24324B) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.16 : 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 16, color: iconColor),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.15,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionIcon({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      icon: Icon(icon, size: 17, color: color),
      onPressed: onTap,
    );
  }

  Widget _empty({
    required bool isDark,
    required Color surface,
    required Color border,
    required Color ink,
    required Color muted,
    required Color accent,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E3A8A), _blue, _sky],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: _blue.withOpacity(isDark ? 0.42 : 0.28),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(
                children: [
                  // Glossy top sheen highlight
                  Positioned(
                    top: -42,
                    left: -24,
                    right: -24,
                    height: 110,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.white.withOpacity(0.24),
                            Colors.white.withOpacity(0.02),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(120),
                      ),
                    ),
                  ),
                  // Ambient decorative glow circle
                  Positioned(
                    right: -30,
                    bottom: -36,
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.10),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.32),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.circle,
                                size: 7,
                                color: Color(0xFF4ADE80),
                              ),
                              SizedBox(width: 5),
                              Text(
                                'Smart AI v4.0 · Corporate Ready',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.20),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.38),
                            ),
                          ),
                          child: const Icon(
                            Icons.auto_awesome,
                            size: 32,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Halo, Sahabat DesaPay!',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Asisten AI cepat untuk cek transaksi, koin, PPOB, dan belanja harianmu.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.92),
                            height: 1.4,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Kuota chat gratis hari ini',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.85),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '$_remaining / $_dailyLimit',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: _dailyLimit == 0 ? 0 : _remaining / _dailyLimit,
                          minHeight: 6,
                          backgroundColor: Colors.white24,
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Mulai cepat',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: ink,
              ),
            ),
          ),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.32,
            children: [
              for (int idx = 0; idx < _quickReplies.length; idx++)
                Builder(
                  builder: (_) {
                    final p = _quickReplies[idx];
                    final lower = p.toLowerCase();
                    final IconData qIcon;
                    final Color qColor;
                    if (lower.contains('koin')) {
                      qIcon = Icons.monetization_on_rounded;
                      qColor = const Color(0xFFD97706);
                    } else if (lower.contains('saldo') && lower.contains('isi')) {
                      qIcon = Icons.account_balance_wallet_rounded;
                      qColor = const Color(0xFF059669);
                    } else if (lower.contains('kendala') || lower.contains('cs')) {
                      qIcon = Icons.support_agent_rounded;
                      qColor = const Color(0xFFDC2626);
                    } else {
                      qIcon = Icons.receipt_long_rounded;
                      qColor = const Color(0xFF2563EB);
                    }
                    return InkWell(
                      onTap: () => _send(p),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? surface : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isDark
                                ? border
                                : const Color(0xFFE2E8F0),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(
                                isDark ? 0.18 : 0.04,
                              ),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: qColor.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(qIcon, size: 19, color: qColor),
                            ),
                            Text(
                              p,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                height: 1.2,
                                color: ink,
                              ),
                            ),
                            Row(
                              children: [
                                Text(
                                  'Tanyakan',
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 13,
                                  color: accent,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            'Balasan real-time via Supabase Edge Function SSE. $_context pesan konteks · $_dailyLimit chat gratis/hari.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted, height: 1.5, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ChatException implements Exception {
  final Map<String, dynamic> data;
  int get status => (data['_status'] as int?) ?? 400;
  _ChatException(this.data);
  @override
  String toString() => data['message']?.toString() ?? 'Chat gagal';
}
