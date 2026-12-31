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
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/hybrid_backend_service.dart';
import '../home/models/home_banner.dart';
import '../home/repositories/home_banner_repository.dart';
import 'widgets/sahabat_markdown_view.dart';
import 'widgets/sahabat_task_card.dart';
import 'widgets/sahabat_artifact_card.dart';
import 'widgets/slim_chat_promo_strip.dart';
import 'sahabat_plugin_hub_page.dart';
import 'models/sahabat_agent_run_state.dart';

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

class _SahabatDesaPayPageState extends State<SahabatDesaPayPage> with WidgetsBindingObserver {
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
  String _selectedModelId = '';
  String _tone = 'santai';
  String _chatMode = 'auto';
  String _activeRepo = '';
  String _activeBranch = '';
  String _autonomyMode = 'ask';
  String _activeRunId = '';
  String _activeThreadId = '';
  String _pendingRunPrompt = '';
  bool _resyncingAgentRun = false;
  RealtimeChannel? _agentRunChannel;
  final Map<String, String> _agentApprovalTokens = {};
  String _lastModelUsed = '';
  String _lastFallbackFrom = '';
  String _reasoningEffort = 'minimal';
  String _maintenance = '';
  String _streamStatus = '';
  final ImagePicker _picker = ImagePicker();
  final List<Map<String, dynamic>> _pendingAttachments = [];
  Completer<void>? _activeAbort;
  int _requestGeneration = 0;
  Timer? _streamUpdateTimer;
  Timer? _scrollThrottleTimer;
  String _pendingStreamDelta = '';
  int? _pendingStreamIndex;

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
      _selectedModelId = models.isNotEmpty ? models.first['id'].toString() : '';
    });
  }

  @override
  void initState() {
    super.initState();
    _chatBanners = _bannerRepository.watchBanners(includeDefaults: false, placement: 'chat_ai');
    WidgetsBinding.instance.addObserver(this);
    _loadLocal();
    _refresh();
    _setupAgentRunRealtime();
  }

  @override
  void dispose() {
    _requestGeneration++;
    _streamUpdateTimer?.cancel();
    _scrollThrottleTimer?.cancel();
    final abort = _activeAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _activeAbort = null;
    WidgetsBinding.instance.removeObserver(this);
    final channel = _agentRunChannel;
    if (channel != null) unawaited(Supabase.instance.client.removeChannel(channel).then<void>((_) {}));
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
    final active = _threads.where((item) => item['active'] == true).toList();
    if (active.isNotEmpty) {
      final activeThread = active.first;
      _activeThreadId = (activeThread['id'] ?? '').toString();
      final savedMessages = activeThread['messages'];
      if (savedMessages is List) {
        _messages
          ..clear()
          ..addAll(savedMessages
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m)));
      }
      final savedRepo = (activeThread['active_repo'] ?? '').toString();
      final savedBranch = (activeThread['active_branch'] ?? '').toString();
      if (savedRepo.isNotEmpty) _activeRepo = savedRepo;
      if (savedBranch.isNotEmpty) _activeBranch = savedBranch;
    }
    _syncActiveRunIdFromMessages();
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
      final status = await _invokeJson('GET', functionName: 'sahabat-desapay-payg');
      if (!mounted) return;
      setState(() {
        _applyStatus(status);
        _walletBalance = (status['walletBalance'] as num?)?.toInt() ?? _walletBalance;
        _dailySpendLimitRp = (status['dailySpendLimitRp'] as num?)?.toInt() ?? _dailySpendLimitRp;
        _dailySpentRp = (status['dailySpentRp'] as num?)?.toInt() ?? _dailySpentRp;
        final rawTiers = status['tiers'];
        if (rawTiers is List && rawTiers.isNotEmpty) {
          _tiers = rawTiers.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
          if (!_tiers.any((tier) => tier['id'] == _selectedTierId)) {
            _selectedTierId = _tiers.first['id'].toString();
          }
          final models = _activeModels;
          if (models.isNotEmpty && !models.any((model) => model['id'] == _selectedModelId)) {
            _selectedModelId = models.first['id'].toString();
          }
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _maintenance = 'Gagal memuat status Sahabat. Coba beberapa saat lagi.');
      }
    }
  }

  void _applyStatus(Map<String, dynamic> d) {
    _enabled = d['enabled'] == true;
    _dailyLimit = 0;
    _remaining = 0;
    _context = (d['maxContextMessages'] as num?)?.toInt() ?? 6;
    _maintenance = (d['maintenanceMessage'] ?? '').toString();
  }

  void _syncActiveRunIdFromMessages() {
    for (final message in _messages.reversed) {
      final id = (message['run_id'] ?? '').toString();
      if (id.isNotEmpty) {
        _activeRunId = id;
        return;
      }
    }
    _activeRunId = '';
  }

  void _applyAgentRunRecord(Map<String, dynamic> record) {
    final id = (record['id'] ?? '').toString();
    if (id.isEmpty) return;
    final recordThreadId = (record['thread_id'] ?? '').toString();
    if (_activeThreadId.isNotEmpty && id != _activeRunId && recordThreadId != _activeThreadId) return;
    if (!mounted) return;
    setState(() {
      _activeRunId = id;
      for (final message in _messages) {
        if ((message['run_id'] ?? '').toString() == id) {
          message['runStatus'] = (record['status'] ?? '').toString();
          message['cancelRequested'] = record['cancel_requested'] == true;
          if (record['active_repo'] is String) _activeRepo = record['active_repo'].toString();
          if (record['active_branch'] is String) _activeBranch = record['active_branch'].toString();
        }
      }
    });
  }

  void _applyAgentStepRecord(Map<String, dynamic> record) {
    final runId = (record['run_id'] ?? '').toString();
    if (runId.isEmpty || !mounted) return;
    setState(() {
      for (final message in _messages) {
        if ((message['run_id'] ?? '').toString() != runId) continue;
        final rawSteps = message['tool_steps'];
        final steps = rawSteps is List
            ? rawSteps.whereType<Map>().map((step) => Map<String, dynamic>.from(step)).toList()
            : <Map<String, dynamic>>[];
        final stepIndex = (record['step_index'] as num?)?.toInt() ?? -1;
        final next = <String, dynamic>{
          'id': (record['id'] ?? '$runId-$stepIndex').toString(),
          'step_index': stepIndex,
          'title': (record['tool_name'] ?? 'Agent step').toString(),
          'tool': (record['tool_name'] ?? '').toString(),
          'status': (record['status'] ?? 'running').toString(),
          'ok': record['status'] == 'done',
          'elapsed_ms': (record['elapsed_ms'] as num?)?.toInt() ?? 0,
          'summary': (record['summary'] ?? '').toString(),
        };
        final existing = steps.indexWhere((step) => step['step_index'] == stepIndex);
        if (existing >= 0) {
          steps[existing] = next;
        } else {
          steps.add(next);
        }
        steps.sort((a, b) => ((a['step_index'] as num?)?.toInt() ?? 0)
            .compareTo((b['step_index'] as num?)?.toInt() ?? 0));
        message['tool_steps'] = steps;
      }
    });
  }

  void _applyAgentApprovalRecord(Map<String, dynamic> record) {
    final id = (record['id'] ?? '').toString();
    if (id.isEmpty || !mounted) return;
    setState(() {
      for (final message in _messages) {
        final approval = message['agentApproval'];
        if (approval is Map && (approval['approval_id'] ?? '').toString() == id) {
          message['agentApprovalStatus'] = (record['status'] ?? '').toString();
        }
      }
    });
  }

  Future<void> _setupAgentRunRealtime() async {
    try {
      final previous = _agentRunChannel;
      _agentRunChannel = null;
      if (previous != null) await Supabase.instance.client.removeChannel(previous);
      final token = await _requireAuthToken();
      if (!mounted) return;
      final client = Supabase.instance.client;
      await client.realtime.setAuth(token);
      _agentRunChannel = client.channel('sahabat-agent-runs-$_uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'agent_runs',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: _uid),
          callback: (payload) {
            if (payload.newRecord.isNotEmpty) _applyAgentRunRecord(payload.newRecord);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'agent_steps',
          callback: (payload) {
            if (payload.newRecord.isNotEmpty) _applyAgentStepRecord(payload.newRecord);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'agent_approvals',
          select: const ['id', 'run_id', 'user_id', 'action_type', 'payload', 'expires_at', 'status', 'created_at', 'decided_at'],
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: _uid),
          callback: (payload) {
            if (payload.newRecord.isNotEmpty) _applyAgentApprovalRecord(payload.newRecord);
          },
        )
        .subscribe();
    } catch (_) {
      // Keep REST synchronization available when Realtime is not initialized.
    }
    await _resyncActiveAgentRun();
  }

  Future<void> _resyncActiveAgentRun() async {
    if (_resyncingAgentRun || !mounted || FirebaseAuth.instance.currentUser == null) return;
    _resyncingAgentRun = true;
    try {
      final token = await _requireAuthToken();
      final query = <String, String>{
        'select': 'id,status,cancel_requested,active_repo,active_branch,updated_at',
        'user_id': 'eq.$_uid',
        'order': 'updated_at.desc',
        'limit': '1',
        if (_activeRunId.isNotEmpty) 'id': 'eq.$_activeRunId',
        if (_activeRunId.isEmpty) 'status': 'in.(queued,running,needs_approval)',
      };
      final uri = Uri.parse('$_supabaseUrl/rest/v1/agent_runs').replace(queryParameters: query);
      final response = await http.get(uri, headers: {
        'apikey': _supabaseKey,
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      });
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          final record = Map<String, dynamic>.from(decoded.first as Map);
          _applyAgentRunRecord(record);
          final runId = (record['id'] ?? '').toString();
          if (runId.isNotEmpty) {
            final approvalsUri = Uri.parse('$_supabaseUrl/rest/v1/agent_approvals').replace(queryParameters: {
              'select': 'id,run_id,status,expires_at',
              'user_id': 'eq.$_uid',
              'run_id': 'eq.$runId',
              'order': 'created_at.desc',
              'limit': '1',
            });
            final approvalResponse = await http.get(approvalsUri, headers: {
              'apikey': _supabaseKey,
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            });
            if (approvalResponse.statusCode == 200) {
              final approvalData = jsonDecode(approvalResponse.body);
              if (approvalData is List && approvalData.isNotEmpty && approvalData.first is Map) {
                _applyAgentApprovalRecord(Map<String, dynamic>.from(approvalData.first as Map));
              }
            }
            final stepsUri = Uri.parse('$_supabaseUrl/rest/v1/agent_steps').replace(queryParameters: {
              'select': 'id,run_id,step_index,tool_name,status,elapsed_ms,summary,error_code,created_at',
              'run_id': 'eq.$runId',
              'order': 'step_index.asc',
            });
            final stepsResponse = await http.get(stepsUri, headers: {
              'apikey': _supabaseKey,
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            });
            if (stepsResponse.statusCode == 200) {
              final stepsData = jsonDecode(stepsResponse.body);
              if (stepsData is List) {
                for (final step in stepsData.whereType<Map>()) {
                  _applyAgentStepRecord(Map<String, dynamic>.from(step));
                }
              }
            }
          }
        }
      }
    } catch (_) {
      // Missing migration is a supported legacy state; chat continues without run history.
    } finally {
      _resyncingAgentRun = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (shouldResyncAgentRunOnLifecycle(state)) {
      _setupAgentRunRealtime();
    }
  }

  Future<void> _handleAgentApproval(int messageIndex, {required bool approve}) async {
    if (messageIndex < 0 || messageIndex >= _messages.length) return;
    final raw = _messages[messageIndex]['agentApproval'];
    if (raw is! Map) return;
    final approval = Map<String, dynamic>.from(raw);
    final approvalId = (approval['approval_id'] ?? '').toString();
    final token = (approval['approval_token'] ?? _agentApprovalTokens[approvalId] ?? '').toString();
    if (approvalId.isEmpty || token.isEmpty) {
      _snack('Token persetujuan tidak tersedia. Minta Sahabat membuat approval baru.');
      return;
    }
    try {
      final result = await _invokeJson('POST', functionName: 'sahabat-desapay-payg', body: {
        'action': 'approval_decision',
        'approval_id': approvalId,
        'approval_token': token,
        'decision': approve ? 'approve' : 'reject',
      });
      if (!mounted) return;
      _agentApprovalTokens.remove(approvalId);
      setState(() {
        _messages[messageIndex]['agentApprovalStatus'] = approve ? 'approved' : 'rejected';
        if (approve) _messages[messageIndex]['agentApprovalResult'] = result['result'];
        _messages[messageIndex]['runStatus'] = approve ? 'completed' : 'failed';
        for (final key in const ['tool_steps', 'agentSteps']) {
          final rawSteps = _messages[messageIndex][key];
          if (rawSteps is List) {
            _messages[messageIndex][key] = rawSteps.map((s) {
              if (s is Map && s['status']?.toString() == 'awaiting_approval') {
                return {
                  ...Map<String, dynamic>.from(s),
                  'status': approve ? 'done' : 'skipped',
                  'ok': approve,
                  'summary': approve ? 'Disetujui & dieksekusi.' : 'Ditolak oleh pengguna.',
                };
              }
              return s;
            }).toList();
          }
        }
      });
      await _saveThread();
      if (!approve) {
        _snack('Persetujuan ditolak. Tidak ada mutasi GitHub yang dijalankan.');
        return;
      }
      final runId = (result['run_id'] ?? approval['run_id'] ?? _activeRunId).toString();
      if (runId.isNotEmpty) {
        await _invokeJson('POST', functionName: 'sahabat-desapay-payg',
          body: {'action': 'resume_run', 'run_id': runId});
        final prompt = (messageIndex < _messages.length
            ? (_messages[messageIndex]['runPrompt'] ?? _pendingRunPrompt)
            : _pendingRunPrompt).toString();
        if (mounted && prompt.isNotEmpty) {
          _snack('Mutasi disetujui. Sahabat melanjutkan tugas…');
          final actionType = (approval['action_type'] ?? approval['tool_name'] ?? 'mutasi GitHub').toString();
          final payloadMap = approval['payload'] is Map ? Map<String, dynamic>.from(approval['payload'] as Map) : const <String, dynamic>{};
          final repo = (payloadMap['repo'] ?? '').toString();
          final branch = (payloadMap['branch'] ?? '').toString();
          final path = (payloadMap['path'] ?? '').toString();
          final targetDetails = [
            if (repo.isNotEmpty) 'repo: $repo',
            if (branch.isNotEmpty) 'branch: $branch',
            if (path.isNotEmpty) 'path: $path',
          ].join(', ');
          final rawRes = result['result'];
          String resultNote = '';
          if (rawRes is Map) {
            final summaryParts = <String>[
              if ((rawRes['branch'] ?? '').toString().isNotEmpty) 'branch: ${rawRes['branch']}',
              if ((rawRes['path'] ?? '').toString().isNotEmpty) 'path: ${rawRes['path']}',
              if (rawRes['pr_number'] != null) 'PR #${rawRes['pr_number']}',
              if ((rawRes['html_url'] ?? '').toString().isNotEmpty) 'url: ${rawRes['html_url']}',
              if ((rawRes['commit_sha'] ?? '').toString().isNotEmpty) 'commit: ${rawRes['commit_sha'].toString().substring(0, math.min(8, rawRes['commit_sha'].toString().length))}',
              if ((rawRes['status'] ?? '').toString().isNotEmpty) 'status: ${rawRes['status']}',
            ];
            if (summaryParts.isNotEmpty) resultNote = ' (${summaryParts.join(', ')})';
          }
          await _send(
            starter: 'Mutasi GitHub "$actionType"${targetDetails.isNotEmpty ? ' ($targetDetails)' : ''} sudah DISETUJUI dan SELESAI dieksekusi.$resultNote Jangan minta persetujuan lagi untuk aksi ini; langsung lanjutkan langkah berikutnya.',
            resumeRunId: runId,
            hidden: true,
          );
        }
      }
    } catch (error) {
      if (mounted) _snack('Approval gagal diproses: $error');
    }
  }

  Future<void> _cancelAgentRun(int messageIndex) async {
    if (messageIndex < 0 || messageIndex >= _messages.length) return;
    final runId = (_messages[messageIndex]['run_id'] ?? _activeRunId).toString();
    if (runId.isEmpty) return;
    try {
      await _invokeJson('POST', functionName: 'sahabat-desapay-payg',
        body: {'action': 'cancel_run', 'run_id': runId});
      if (!mounted) return;
      setState(() {
        _messages[messageIndex]['runStatus'] = 'cancelled';
        _messages[messageIndex]['agentApprovalStatus'] = 'cancelled';
        for (final key in const ['tool_steps', 'agentSteps']) {
          final rawSteps = _messages[messageIndex][key];
          if (rawSteps is List) {
            _messages[messageIndex][key] = rawSteps.map((s) {
              if (s is Map && s['status']?.toString() == 'awaiting_approval') {
                return {
                  ...Map<String, dynamic>.from(s),
                  'status': 'skipped',
                  'ok': false,
                  'summary': 'Dibatalkan oleh pengguna.',
                };
              }
              return s;
            }).toList();
          }
        }
      });
      await _saveThread();
      _snack('Run dibatalkan. Approval yang masih tertunda ikut dicabut.');
    } catch (error) {
      if (mounted) _snack('Tidak dapat membatalkan run: $error');
    }
  }

  Future<void> _resumeAgentRun(int messageIndex) async {
    if (messageIndex < 0 || messageIndex >= _messages.length) return;
    final message = _messages[messageIndex];
    final runId = (message['run_id'] ?? _activeRunId).toString();
    final prompt = (message['runPrompt'] ?? _pendingRunPrompt).toString();
    if (runId.isEmpty || prompt.isEmpty) {
      _snack('Konteks tugas untuk dilanjutkan tidak tersedia.');
      return;
    }
    try {
      await _invokeJson('POST', functionName: 'sahabat-desapay-payg',
        body: {'action': 'resume_run', 'run_id': runId});
      await _send(starter: prompt, resumeRunId: runId);
    } catch (error) {
      if (mounted) _snack('Tidak dapat melanjutkan tugas: $error');
    }
  }

  Future<void> _send({String? starter, String? resumeRunId, bool hidden = false}) async {
    final rawMessage = (starter ?? _input.text).trim();
    final hasAttachments = starter == null && _pendingAttachments.isNotEmpty;
    final message = rawMessage.isNotEmpty
        ? rawMessage
        : (hasAttachments
            ? 'Tolong baca dan jelaskan isi lampiran ini.'
            : '');
    if (message.isEmpty || _sending || !_enabled) return;
    if (message.length > 4000) {
      _snack('Maksimal 4.000 karakter ya.');
      return;
    }

    final attachmentsToSend = hasAttachments
        ? List<Map<String, dynamic>>.from(_pendingAttachments)
        : <Map<String, dynamic>>[];

    if (_activeThreadId.isEmpty) _activeThreadId = DateTime.now().microsecondsSinceEpoch.toString();
    _activeRunId = resumeRunId ?? '';
    _pendingRunPrompt = message;
    final generation = ++_requestGeneration;
    final abort = Completer<void>();
    _activeAbort = abort;
    _input.clear();

    final userMsg = <String, dynamic>{
      'role': 'user',
      'text': message,
      if (hidden) 'hidden': true,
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
      'runPrompt': message,
      if (resumeRunId != null) 'run_id': resumeRunId,
      'time': DateTime.now().toIso8601String(),
    };

    setState(() {
      _sending = true;
      _lastModelUsed = '';
      _lastFallbackFrom = '';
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
      final historyTailOffset = hidden ? 1 : 2;
      final history = _messages.length > historyTailOffset
          ? _messages
              .sublist(0, _messages.length - historyTailOffset)
              .skip(math.max(0, _messages.length - 2 - _context))
              .map((m) => {
                    'role': m['role'] == 'ai' ? 'model' : 'user',
                    'text': m['text'],
                  })
              .toList()
          : <Map<String, dynamic>>[];

      // All text chats use the same agent-capable endpoint; attachments retain the existing upload path.
      if (attachmentsToSend.isEmpty) {
        final paidRequest = http.AbortableRequest(
          'POST',
          Uri.parse('$_supabaseUrl/functions/v1/sahabat-desapay-payg'),
          abortTrigger: abort.future,
        );
        paidRequest.headers.addAll({
          'apikey': _supabaseKey,
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream',
        });
        paidRequest.body = jsonEncode({
          'message': message,
          'history': history,
          'tone': _tone,
          'tier': _selectedTierId,
          'model': _selectedModelId,
          'agentMode': _isAgentMode,
          'reasoningEffort': _reasoningEffort,
          if (_chatMode != 'auto') 'mode': _chatMode,
          if (_activeRepo.isNotEmpty) 'active_repo': _activeRepo,
          if (_activeBranch.isNotEmpty) 'active_branch': _activeBranch,
          'autonomy_mode': _autonomyMode,
          'thread_id': _activeThreadId,
          if (resumeRunId != null) 'run_id': resumeRunId,
          'refId': 'ai_${_uid}_${DateTime.now().microsecondsSinceEpoch}_${math.Random.secure().nextInt(1 << 32)}',
        });
        final paidResponse = await client.send(paidRequest);
        if (paidResponse.statusCode < 200 || paidResponse.statusCode >= 300) {
          final raw = await paidResponse.stream.bytesToString();
          Map<String, dynamic> errorData = {};
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map) errorData = Map<String, dynamic>.from(decoded);
          } catch (_) {}
          errorData['_status'] = paidResponse.statusCode;
          throw _ChatException(errorData);
        }

        final isPaidSse = (paidResponse.headers['content-type'] ?? '')
            .toLowerCase().contains('text/event-stream');
        if (!isPaidSse) {
          final raw = await paidResponse.stream.bytesToString();
          final decoded = jsonDecode(raw);
          final data = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
          if (generation != _requestGeneration) return;
          final billing = data['billing'] is Map ? Map<String, dynamic>.from(data['billing'] as Map) : null;
          setState(() {
            _messages[aiIndex]['text'] = (data['reply'] ?? 'Maaf, belum ada jawaban.').toString();
            if (data['imageData'] is String) _messages[aiIndex]['imageData'] = data['imageData'];
            _messages[aiIndex]['action'] = data['action'];
            _messages[aiIndex]['sources'] = data['sources'];
            _messages[aiIndex]['billing'] = billing;
            if (data['tool_steps'] is List) _messages[aiIndex]['tool_steps'] = data['tool_steps'];
            if (data['artifacts'] is List) _messages[aiIndex]['artifacts'] = (data['artifacts'] as List).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
            if (data['partial'] == true) _messages[aiIndex]['partial'] = true;
            _messages[aiIndex]['streaming'] = false;
            if (billing?['balanceAfter'] is num) _walletBalance = (billing!['balanceAfter'] as num).toInt();
            if (billing?['amountRp'] is num) _dailySpentRp += (billing!['amountRp'] as num).toInt();
          });
        } else {
          String buffer = '';
          String currentEvent = 'message';
          final paidSteps = <Map<String, dynamic>>[];
          Map<String, dynamic> finalPayload = {};
          void applyPaidPayload(Map<String, dynamic> payload) {
            if (payload['billing'] is Map) {
              final b = Map<String, dynamic>.from(payload['billing'] as Map);
              _messages[aiIndex]['billing'] = b;
              if (b['balanceAfter'] is num) _walletBalance = (b['balanceAfter'] as num).toInt();
              if (b['amountRp'] is num) _dailySpentRp += (b['amountRp'] as num).toInt();
            }
            if (payload['imageData'] is String) _messages[aiIndex]['imageData'] = payload['imageData'];
            if (payload.containsKey('action')) _messages[aiIndex]['action'] = payload['action'];
            if (payload.containsKey('sources')) _messages[aiIndex]['sources'] = payload['sources'];
            if (payload['tool_steps'] is List) {
              _messages[aiIndex]['tool_steps'] = payload['tool_steps'];
            }
            if (payload['artifacts'] is List) {
              _messages[aiIndex]['artifacts'] = (payload['artifacts'] as List)
                  .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
            }
            if (payload['partial'] == true) _messages[aiIndex]['partial'] = true;
            if (payload['truncated'] == true || payload['finish_reason'] == 'MAX_TOKENS') {
              _messages[aiIndex]['truncated'] = true;
            }
            if (payload['run_id'] is String && payload['run_id'].toString().isNotEmpty) {
              _activeRunId = payload['run_id'].toString();
              _messages[aiIndex]['run_id'] = _activeRunId;
            }
            if (payload['approval'] is Map) {
              _messages[aiIndex]['agentApproval'] = Map<String, dynamic>.from(payload['approval'] as Map);
            }
            if (payload['model_used'] is String) _lastModelUsed = payload['model_used'].toString();
            _lastFallbackFrom = (payload['fallback_from'] ?? _lastFallbackFrom).toString();
            if (payload['active_repo'] is String && payload['active_repo'].toString().isNotEmpty) {
              _activeRepo = payload['active_repo'].toString();
            }
            if (payload['active_branch'] is String && payload['active_branch'].toString().isNotEmpty) {
              _activeBranch = payload['active_branch'].toString();
            }
            if (payload['mode'] is String && payload['mode'].toString().isNotEmpty) {
              _messages[aiIndex]['mode'] = payload['mode'].toString();
            }
          }

          await for (final chunk in paidResponse.stream.transform(utf8.decoder)) {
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
              if (line.startsWith(':') || line.startsWith('id:')) continue;
              if (line.startsWith('event:')) {
                currentEvent = line.substring(6).trim();
                continue;
              }
              if (!line.startsWith('data:')) continue;
              final rawData = line.startsWith('data: ') ? line.substring(6) : line.substring(5);
              if (rawData.isEmpty) continue;
              Map<String, dynamic> payload = {};
              try {
                final decoded = jsonDecode(rawData);
                if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
              } catch (_) {
                continue;
              }
              if (generation != _requestGeneration) break;

              if (currentEvent == 'run') {
                final runId = (payload['id'] ?? '').toString();
                if (runId.isNotEmpty) {
                  _activeRunId = runId;
                  setState(() {
                    _messages[aiIndex]['run_id'] = runId;
                    _messages[aiIndex]['runStatus'] = (payload['status'] ?? 'running').toString();
                  });
                }
              } else if (currentEvent == 'approval') {
                final approvalId = (payload['approval_id'] ?? '').toString();
                final approvalToken = (payload['approval_token'] ?? '').toString();
                if (approvalId.isNotEmpty && approvalToken.isNotEmpty) _agentApprovalTokens[approvalId] = approvalToken;
                setState(() {
                  _messages[aiIndex]['agentApproval'] = payload;
                  _messages[aiIndex]['run_id'] = (payload['run_id'] ?? _activeRunId).toString();
                  _messages[aiIndex]['runStatus'] = 'needs_approval';
                  _streamStatus = 'Menunggu persetujuanmu';
                });
              } else if (currentEvent == 'status') {
                setState(() => _streamStatus = (payload['message'] ?? payload['status'] ?? '').toString());
              } else if (currentEvent == 'delta') {
                final piece = (payload['text'] ?? '').toString();
                if (piece.isNotEmpty) _queueStreamDelta(aiIndex, piece);
              } else if (currentEvent == 'tool_step') {
                final id = (payload['id'] ?? payload['tool'] ?? DateTime.now().microsecondsSinceEpoch).toString();
                final index = paidSteps.indexWhere((step) => (step['id'] ?? step['tool']).toString() == id);
                if (index >= 0) {
                  final prevTarget = paidSteps[index]['target'];
                  final nextTarget = payload['target'];
                  paidSteps[index] = {
                    ...paidSteps[index],
                    ...payload,
                    if (prevTarget is Map && nextTarget is Map)
                      'target': {...Map<String, dynamic>.from(prevTarget), ...Map<String, dynamic>.from(nextTarget)},
                  };
                } else {
                  paidSteps.add({...payload, 'id': id});
                }
                final targetMap = payload['target'];
                if (targetMap is Map) {
                  final r = (targetMap['repo'] ?? '').toString();
                  final b = (targetMap['branch'] ?? '').toString();
                  if (r.isNotEmpty && r.contains('/')) _activeRepo = r;
                  if (b.isNotEmpty) _activeBranch = b;
                }
                setState(() {
                  _messages[aiIndex]['tool_steps'] = paidSteps.map((step) => Map<String, dynamic>.from(step)).toList();
                  _streamStatus = (payload['title'] ?? payload['summary'] ?? _streamStatus).toString();
                });
              } else if (currentEvent == 'artifact') {
                final artifacts = (_messages[aiIndex]['artifacts'] is List
                    ? (_messages[aiIndex]['artifacts'] as List).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
                    : <Map<String, dynamic>>[]);
                final artifactId = (payload['id'] ?? '').toString();
                if (artifactId.isEmpty || !artifacts.any((item) => item['id'] == artifactId)) artifacts.add(payload);
                setState(() => _messages[aiIndex]['artifacts'] = artifacts);
              } else if (currentEvent == 'thought_summary') {
                setState(() => _messages[aiIndex]['thought_summary'] = (payload['summary'] ?? '').toString());
              } else if (currentEvent == 'done') {
                _flushStreamDelta();
                finalPayload = payload;
                applyPaidPayload(payload);
                final fullReply = (payload['reply'] ?? '').toString();
                if (payload['run_id'] is String && payload['run_id'].toString().isNotEmpty) {
                  _activeRunId = payload['run_id'].toString();
                  _messages[aiIndex]['run_id'] = _activeRunId;
                }
                if (payload['approval'] is Map) _messages[aiIndex]['agentApproval'] = Map<String, dynamic>.from(payload['approval'] as Map);
                if (fullReply.isNotEmpty) _messages[aiIndex]['text'] = fullReply;
                setState(() {
                  _streamStatus = '';
                  _messages[aiIndex]['streaming'] = false;
                });
              } else if (currentEvent == 'error') {
                throw _ChatException(payload);
              }
            }
          }
          if (generation == _requestGeneration) {
            if (finalPayload.isEmpty && (_messages[aiIndex]['text'] ?? '').toString().isEmpty) {
              throw _ChatException({'message': 'Aliran Sahabat terputus sebelum jawaban selesai.', '_status': 502});
            }
            setState(() {
              _streamStatus = '';
              _messages[aiIndex]['streaming'] = false;
            });
          }
        }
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
        'reasoningEffort': _reasoningEffort,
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
          data['_status'] = streamed.statusCode;
          throw _ChatException(data);
        }
        if (generation != _requestGeneration) return;
        setState(() {
          _remaining = (data['remaining'] as num?)?.toInt() ?? (_remaining - 1);
          _messages[aiIndex]['text'] =
              (data['reply'] ?? 'Maaf, belum ada jawaban.').toString();
          if (data['imageData'] is String) _messages[aiIndex]['imageData'] = data['imageData'];
          if (data['tool_steps'] is List) _messages[aiIndex]['tool_steps'] = data['tool_steps'];
          if (data['truncated'] == true || data['finish_reason'] == 'MAX_TOKENS') {
            _messages[aiIndex]['truncated'] = true;
          }
          _messages[aiIndex]['action'] = data['action'];
          _messages[aiIndex]['sources'] = data['sources'];
          _messages[aiIndex]['streaming'] = false;
        });
        await _saveThread();
        _toBottom();
        return;
      }

      // Parser SSE real-time (termasuk tool_step agar file/repo/service selalu terbaca)
      String buffer = '';
      String currentEvent = 'message';
      final freeSteps = <Map<String, dynamic>>[];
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
          if (line.startsWith(':') || line.startsWith('id:')) continue; // keep-alive / sequence id
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
            continue;
          }
          if (line.startsWith('data:')) {
            final dataStr = line.startsWith('data: ') ? line.substring(6) : line.substring(5);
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
            } else if (currentEvent == 'tool_step') {
              final id = (payload['id'] ?? payload['tool'] ?? DateTime.now().microsecondsSinceEpoch).toString();
              final idx = freeSteps.indexWhere((step) => (step['id'] ?? step['tool']).toString() == id);
              if (idx >= 0) {
                final prevTarget = freeSteps[idx]['target'];
                final nextTarget = payload['target'];
                freeSteps[idx] = {
                  ...freeSteps[idx],
                  ...payload,
                  if (prevTarget is Map && nextTarget is Map)
                    'target': {...Map<String, dynamic>.from(prevTarget), ...Map<String, dynamic>.from(nextTarget)},
                };
              } else {
                freeSteps.add({...payload, 'id': id});
              }
              setState(() {
                _messages[aiIndex]['tool_steps'] = freeSteps.map((step) => Map<String, dynamic>.from(step)).toList();
                _streamStatus = (payload['title'] ?? payload['summary'] ?? _streamStatus).toString();
              });
            } else if (currentEvent == 'thought_summary') {
              setState(() => _messages[aiIndex]['thought_summary'] = (payload['summary'] ?? '').toString());
            } else if (currentEvent == 'artifact') {
              final artifacts = (_messages[aiIndex]['artifacts'] is List
                  ? (_messages[aiIndex]['artifacts'] as List).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
                  : <Map<String, dynamic>>[]);
              final artifactId = (payload['id'] ?? '').toString();
              if (artifactId.isEmpty || !artifacts.any((item) => item['id'] == artifactId)) artifacts.add(payload);
              setState(() => _messages[aiIndex]['artifacts'] = artifacts);
            } else if (currentEvent == 'delta') {
              final piece = (payload['text'] ?? '').toString();
              if (piece.isNotEmpty) _queueStreamDelta(aiIndex, piece);
            } else if (currentEvent == 'approval') {
              setState(() {
                _messages[aiIndex]['supabaseApproval'] = payload;
                _streamStatus = '';
              });
            } else if (currentEvent == 'done') {
              _flushStreamDelta();
              setState(() {
                _streamStatus = '';
                _remaining = (payload['remaining'] as num?)?.toInt() ?? _remaining;
                final fullReply = (payload['reply'] ?? '').toString();
                if (fullReply.isNotEmpty) {
                  _messages[aiIndex]['text'] = fullReply;
                }
                if (payload['model_used'] is String) _lastModelUsed = payload['model_used'].toString();
                if (payload['imageData'] is String) _messages[aiIndex]['imageData'] = payload['imageData'];
                if (payload['tool_steps'] is List) _messages[aiIndex]['tool_steps'] = payload['tool_steps'];
                if (payload['truncated'] == true || payload['finish_reason'] == 'MAX_TOKENS') {
                  _messages[aiIndex]['truncated'] = true;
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
      final fallbackMessage = e.status == 429
          ? 'Model sedang padat atau terkena batas permintaan sementara. Coba lagi sebentar ya.'
          : e.status >= 500
              ? 'Sahabat sedang mengalami gangguan pada server. Coba lagi sebentar ya.'
              : e.status == 401
                  ? 'Sesi login kamu sudah berakhir. Silakan login kembali.'
                  : 'Permintaan belum dapat diproses. Coba lagi ya.';
      setState(() {
        _messages[aiIndex]['text'] = e.data['message'] ?? fallbackMessage;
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

  Future<void> _runSupabaseApproval(int messageIndex, {bool always = false}) async {
    if (messageIndex < 0 || messageIndex >= _messages.length) return;
    final approval = _messages[messageIndex]['supabaseApproval'];
    if (approval is! Map) return;
    final approvalId = (approval['approval_id'] ?? '').toString();
    final risk = (approval['risk_level'] ?? 'normal').toString();
    if (approvalId.isEmpty) return;
    bool confirmDangerous = false;
    if (risk == 'dangerous') {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(children: [
            Icon(Icons.lock_outline, color: Colors.orange),
            SizedBox(width: 8),
            Expanded(child: Text('Konfirmasi keamanan tambahan')),
          ]),
          content: const Text('Operasi ini berisiko tinggi dan dapat menghapus atau mengubah banyak data. Pastikan SQL dan proyek sudah benar. Lanjutkan?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Saya pahami, lanjutkan')),
          ],
        ),
      );
      if (accepted != true) return;
      confirmDangerous = true;
    }
    try {
      final token = await _requireAuthToken();
      final uri = Uri.parse('$_supabaseUrl/functions/v1/supabase-user-connector');
      final client = http.Client();
      try {
        if (always) {
          final grantRequest = http.Request('POST', uri)
            ..headers.addAll({'apikey': _supabaseKey, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'})
            ..body = jsonEncode({'action': 'write_grant', 'enabled': true});
          final grantResponse = await client.send(grantRequest);
          final grantBody = await http.Response.fromStream(grantResponse);
          final grantData = jsonDecode(grantBody.body);
          if (grantResponse.statusCode < 200 || grantResponse.statusCode >= 300) {
            throw StateError((grantData is Map ? grantData['error'] : null)?.toString() ?? 'Gagal menyimpan izin selalu.');
          }
        }
        final request = http.Request('POST', uri)
          ..headers.addAll({'apikey': _supabaseKey, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'})
          ..body = jsonEncode({
            'action': 'execute_write',
            'approval_id': approvalId,
            'confirm_once': true,
            'confirm_dangerous': confirmDangerous,
          });
        final response = await client.send(request);
        final result = await http.Response.fromStream(response);
        final data = jsonDecode(result.body);
        if (result.statusCode < 200 || result.statusCode >= 300) {
          throw StateError((data is Map ? data['error'] : null)?.toString() ?? 'SQL gagal dijalankan.');
        }
        if (!mounted) return;
        setState(() {
          _messages[messageIndex]['supabaseApproval'] = null;
          _messages[messageIndex]['text'] = _messages[messageIndex]['text'].toString() + '\n\nPerubahan Supabase berhasil dijalankan.';
        });
        await _saveThread();
        _snack('SQL berhasil dijalankan.');
      } finally {
        client.close();
      }
    } catch (e) {
      if (mounted) _snack('Tidak dapat menjalankan SQL: $e');
    }
  }

  Future<void> _saveThread() async {
    if (_messages.isEmpty) return;
    final id = _activeThreadId.isNotEmpty
        ? _activeThreadId
        : DateTime.now().microsecondsSinceEpoch.toString();
    _activeThreadId = id;
    final old = _threads.indexWhere((t) => t['active'] == true);
    final safeMessages = _messages.map((message) {
      final copy = Map<String, dynamic>.from(message);
      if (copy['agentApproval'] is Map) {
        final approval = Map<String, dynamic>.from(copy['agentApproval'] as Map);
        approval.remove('approval_token');
        copy['agentApproval'] = approval;
      }
      return copy;
    }).toList();
    final wasPinned = old >= 0 && _threads[old]['pinned'] == true;
    final thread = {
      'id': id,
      'title': (_messages.first['text'] ?? 'Obrolan baru').toString(),
      'messages': safeMessages,
      'updated': DateTime.now().toIso8601String(),
      'pinned': wasPinned,
      'active': true,
      if (_activeRepo.isNotEmpty) 'active_repo': _activeRepo,
      if (_activeBranch.isNotEmpty) 'active_branch': _activeBranch,
    };
    if (old >= 0) _threads.removeAt(old);
    _threads.insert(0, thread);
    await _persist();
  }

  void _newChat() {
    _activeThreadId = '';
    _activeRunId = '';
    for (final thread in _threads) {
      thread['active'] = false;
    }
    setState(() => _messages.clear());
    _persist();
  }

  Future<void> _stop() async {
    if (!_sending) return;
    if (_activeRunId.isNotEmpty) {
      try {
        await _invokeJson('POST', functionName: 'sahabat-desapay-payg',
          body: {'action': 'cancel_run', 'run_id': _activeRunId});
      } catch (_) { /* local stream is still stopped below */ }
    }
    _streamUpdateTimer?.cancel();
    _streamUpdateTimer = null;
    _pendingStreamDelta = '';
    _pendingStreamIndex = null;
    _requestGeneration++;
    final abort = _activeAbort;
    _activeAbort = null;
    if (abort != null && !abort.isCompleted) abort.complete();
    setState(() {
      _sending = false;
      _streamStatus = '';
      if (_messages.isNotEmpty && _messages.last['role'] == 'ai') {
        _messages.last['runStatus'] = _activeRunId.isNotEmpty ? 'cancelled' : _messages.last['runStatus'];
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
    if (previous.isNotEmpty) _send(starter: previous.last['text']?.toString());
  }

  void _queueStreamDelta(int index, String piece) {
    _pendingStreamIndex = index;
    _pendingStreamDelta += piece;
    _streamUpdateTimer ??= Timer(const Duration(milliseconds: 80), _flushStreamDelta);
  }

  void _flushStreamDelta() {
    _streamUpdateTimer?.cancel();
    _streamUpdateTimer = null;
    final index = _pendingStreamIndex;
    final piece = _pendingStreamDelta;
    _pendingStreamIndex = null;
    _pendingStreamDelta = '';
    if (!mounted || index == null || piece.isEmpty || index >= _messages.length) return;
    setState(() {
      _streamStatus = '';
      _messages[index]['text'] = '${_messages[index]['text'] ?? ''}$piece';
    });
    _toBottom();
  }

  void _toBottom({bool force = false}) {
    final shouldForce = force;
    _scrollThrottleTimer ??= Timer(const Duration(milliseconds: 50), () {
      _scrollThrottleTimer = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final position = _scroll.position;
        final distance = position.maxScrollExtent - position.pixels;
        if (distance <= 2) return;
        if (!shouldForce && !_sending && distance > 480) return;
        if (shouldForce || distance > 240) {
          _scroll.jumpTo(position.maxScrollExtent);
        } else {
          _scroll.animateTo(
            position.maxScrollExtent,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
          );
        }
      });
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
        icon: Icons.card_giftcard_rounded,
        accent: const Color(0xFF19D99A),
        badge: 'Tanpa Saldo',
        description: 'Gunakan tanpa perlu top up saldo.',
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
    final displayTiers = [..._tiers]
      ..sort((a, b) {
        final aFree = a['id']?.toString() == 'gratis';
        final bFree = b['id']?.toString() == 'gratis';
        if (aFree == bFree) return 0;
        return aFree ? 1 : -1;
      });
    String tempTierId = _selectedTierId;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.9,
            ),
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
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withOpacity(0.16),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xFF3B82F6).withOpacity(0.35)),
                  ),
                  child: const Icon(
                    Icons.smart_toy_rounded,
                    color: Color(0xFF60A5FA),
                    size: 38,
                  ),
                ),
                const SizedBox(height: 12),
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
                  'Pindah kapan saja. Gratis tanpa potong saldo; model berbayar hanya ditagih saat dipakai.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 20),
                for (final tier in displayTiers) ...[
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
                                  ? (tierId == 'gratis'
                                      ? const Color(0xFF064E3B)
                                      : const Color(0xFF152544))
                                  : const Color(0xFF141E33),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isSelected
                                    ? (tierId == 'gratis'
                                        ? const Color(0xFF19D99A)
                                        : const Color(0xFF3B82F6))
                                    : const Color(0xFF23304A),
                                width: isSelected ? 2 : 1,
                              ),
                              boxShadow: isSelected && tierId == 'gratis'
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFF19D99A).withOpacity(0.16),
                                        blurRadius: 18,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : null,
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
                                          if (tierId == 'gratis')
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
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: tierId == 'gratis'
                                        ? const Color(0xFF19D99A)
                                        : const Color(0xFF3B82F6),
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

  Future<void> _showReasoningPicker() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF171717),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Penalaran', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              for (final option in const [
                ('minimal', 'Minimal', 'Lebih cepat untuk pertanyaan sederhana'),
                ('low', 'Rendah', 'Seimbang untuk tugas umum'),
                ('high', 'Tinggi', 'Analisis lebih mendalam untuk tugas kompleks'),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(option.$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  subtitle: Text(option.$3, style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 12)),
                  trailing: _reasoningEffort == option.$1
                      ? const Icon(Icons.check_circle, color: Color(0xFF3ECF8E))
                      : const Icon(Icons.circle_outlined, color: Color(0xFF777777)),
                  onTap: () => Navigator.pop(sheetContext, option.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && mounted) {
      setState(() => _reasoningEffort = selected);
    }
  }

  Future<void> _history() async {
    final search = TextEditingController();
    String historyFilter = 'all';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF111111),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            18, 18, 18, MediaQuery.viewInsetsOf(sheetContext).bottom + 16,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .68,
            child: Column(
              children: [
                const Text('Riwayat Obrolan', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                TextField(
                  controller: search,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, color: Color(0xFFBDBDBD)),
                    hintText: 'Cari obrolan...',
                    hintStyle: const TextStyle(color: Color(0xFF999999)),
                    filled: true,
                    fillColor: const Color(0xFF242424),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF3B82F6))),
                  ),
                  onChanged: (_) => refreshSheet(() {}),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 7, children: [
                  for (final option in const [('all', 'Semua'), ('needs_you', 'Perlu Anda'), ('running', 'Berjalan')])
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: historyFilter == option.$1,
                      onSelected: (_) => refreshSheet(() => historyFilter = option.$1),
                    ),
                ]),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final thread in _threads.where((item) {
                        if (!(item['title'] ?? '').toString().toLowerCase().contains(search.text.toLowerCase())) return false;
                        final messages = (item['messages'] as List? ?? []).whereType<Map>().toList();
                        final needsYou = messages.any((message) {
                          final approval = message['agentApproval'];
                          final status = (message['agentApprovalStatus'] ?? (approval is Map ? approval['status'] : 'pending')).toString();
                          return approval is Map && status == 'pending';
                        });
                        final running = messages.any((message) =>
                          message['streaming'] == true ||
                          ['queued', 'running'].contains((message['runStatus'] ?? '').toString()));
                        return historyFilter == 'all' ||
                          (historyFilter == 'needs_you' && needsYou) ||
                          (historyFilter == 'running' && running);
                      }))
                        InkWell(
                          onTap: () {
                            setState(() {
                              for (final item in _threads) { item['active'] = false; }
                              thread['active'] = true;
                              _activeThreadId = (thread['id'] ?? '').toString();
                              _messages
                                ..clear()
                                ..addAll((thread['messages'] as List? ?? [])
                                  .whereType<Map>()
                                  .map((item) {
                                    final message = Map<String, dynamic>.from(item);
                                    final approval = message['agentApproval'];
                                    if (approval is Map) {
                                      final copy = Map<String, dynamic>.from(approval);
                                      final approvalId = (copy['approval_id'] ?? '').toString();
                                      if (_agentApprovalTokens.containsKey(approvalId)) {
                                        copy['approval_token'] = _agentApprovalTokens[approvalId];
                                      }
                                      message['agentApproval'] = copy;
                                    }
                                    return message;
                                  }));
                            });
                            _persist();
                            Navigator.pop(sheetContext);
                            _toBottom();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
                            child: Row(
                              children: [
                                Icon(thread['pinned'] == true ? Icons.push_pin_outlined : Icons.chat_bubble_outline, color: const Color(0xFF60A5FA), size: 21),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text((thread['title'] ?? 'Obrolan').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
                                      const SizedBox(height: 3),
                                      Text((thread['updated'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF929292), fontSize: 11)),
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  icon: const Icon(Icons.more_vert, color: Color(0xFFAAAAAA), size: 20),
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
                                    PopupMenuItem(value: 'pin', child: Text('Pin / Lepas pin')),
                                    PopupMenuItem(value: 'delete', child: Text('Hapus')),
                                  ],
                                ),
                              ],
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
                          'Lampiran',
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

  Future<void> _editActiveContext({required bool repository}) async {
    final controller = TextEditingController(text: repository ? _activeRepo : _activeBranch);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(repository ? 'Pilih repository aktif' : 'Pilih branch aktif'),
        content: TextField(controller: controller, autofocus: true,
          decoration: InputDecoration(hintText: repository ? 'owner/repository' : 'nama-branch', border: const OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Simpan')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    setState(() {
      if (repository) { _activeRepo = value; if (value.isEmpty) _activeBranch = ''; }
      else { _activeBranch = value; }
    });
  }

  Future<void> _openPluginHub() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SahabatPluginHubPage(),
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

  Widget _statusChip(String label, Color color, Color surface) => Container(
    constraints: const BoxConstraints(maxWidth: 190),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withOpacity(.35))),
    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: color)),
  );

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
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    final overlay = isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: Scaffold(
        backgroundColor: bg,
        body: Stack(
        children: [
          Positioned.fill(
            child: Column(
              children: [
              // Area Chat (Full-width AI + User Pill)
              Expanded(
                child: LayoutBuilder(builder: (context, constraints) => Center(child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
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
                        padding: EdgeInsets.fromLTRB(17, MediaQuery.paddingOf(context).top + 96, 17, 24),
                        itemCount: _messages.length,
                        itemBuilder: (c, i) {
                          final m = _messages[i];
                          final isAi = m['role'] == 'ai';
                          final isStreaming = m['streaming'] == true;
                          final content = (m['text'] ?? '').toString();
                          final action = m['action'];

                          if (!isAi) {
                            final isHiddenInternal = m['hidden'] == true ||
                                (content.startsWith('Mutasi GitHub "') && content.contains('sudah DISETUJUI'));
                            if (isHiddenInternal) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 18, left: 34),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: _blue,
                                      borderRadius: const BorderRadius.only(
                                        topLeft: Radius.circular(20),
                                        topRight: Radius.circular(20),
                                        bottomLeft: Radius.circular(20),
                                        bottomRight: Radius.circular(6),
                                      ),
                                    ),
                                    child: Text(content, style: const TextStyle(
                                      color: Colors.white, fontSize: 15, height: 1.4)),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2, right: 2),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      IconButton(
                                        tooltip: 'Salin pesan',
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
                                        onPressed: () {
                                          Clipboard.setData(ClipboardData(text: content));
                                          _snack('Pesan disalin.');
                                        },
                                        icon: Icon(Icons.copy_rounded, size: 15, color: muted),
                                      ),
                                      IconButton(
                                        tooltip: 'Kirim ulang',
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
                                        onPressed: _sending ? null : () => _send(starter: content),
                                        icon: Icon(Icons.refresh_rounded, size: 17, color: muted),
                                      ),
                                    ]),
                                  ),
                                ],
                              ),
                            );
                          }

                          // Jawaban AI tampil bersih dan lebar, tanpa kartu identitas asisten.
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (m['tool_steps'] is List || (isStreaming && (_isAgentMode || _chatMode == 'coding')))
                                  SahabatTaskCard(
                                    steps: (m['tool_steps'] is List
                                        ? (m['tool_steps'] as List).whereType<Map>().map((step) => Map<String, dynamic>.from(step)).toList()
                                        : <Map<String, dynamic>>[]),
                                    running: isStreaming,
                                    status: _streamStatus,
                                    runStatus: m['agentApprovalStatus'] == 'rejected'
                                        ? 'cancelled'
                                        : (m['agentApprovalStatus'] == 'expired'
                                            ? 'expired'
                                            : (m['runStatus'] ?? '').toString()),
                                  ),
                                if (m['artifacts'] is List)
                                  for (final artifact in (m['artifacts'] as List).whereType<Map>())
                                    SahabatArtifactCard(artifact: Map<String, dynamic>.from(artifact)),
                                if ((m['thought_summary'] ?? '').toString().isNotEmpty && isStreaming)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Text((m['thought_summary']).toString(),
                                      style: TextStyle(fontSize: 11, color: muted, fontStyle: FontStyle.italic)),
                                  ),
                                if (content.isEmpty && isStreaming)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    child: Row(children: [
                                      SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: accent)),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(
                                        _streamStatus.isNotEmpty ? _streamStatus : 'Sedang menyiapkan jawaban…',
                                        style: TextStyle(color: muted, fontSize: 14),
                                      )),
                                    ]),
                                  )
                                else ...[
                                  if (m['imageData'] is String)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 12),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(16),
                                        child: Image.memory(
                                          base64Decode(m['imageData'].toString().split(',').last),
                                          width: double.infinity,
                                          height: 320,
                                          fit: BoxFit.contain,
                                          errorBuilder: (context, error, stack) => Container(
                                            height: 120,
                                            alignment: Alignment.center,
                                            color: surface,
                                            child: Text('Gambar gagal ditampilkan. Coba buat ulang ya.', style: TextStyle(color: muted)),
                                          ),
                                        ),
                                      ),
                                    ),
                                  SahabatMarkdownView(
                                    text: content,
                                    textColor: ink,
                                    mutedColor: muted,
                                    codeBgColor: codeBg,
                                    borderColor: border,
                                    accentColor: accent,
                                  ),
                                  if (m['supabaseApproval'] is Map)
                                    _buildSupabaseApprovalCard(
                                      Map<String, dynamic>.from(m['supabaseApproval'] as Map),
                                      () => _runSupabaseApproval(i),
                                      () => _runSupabaseApproval(i, always: true),
                                      surface, border, ink, muted, accent,
                                    ),
                                  if (m['agentApproval'] is Map)
                                    _buildAgentApprovalCard(
                                      {
                                        ...Map<String, dynamic>.from(m['agentApproval'] as Map),
                                        'status': m['agentApprovalStatus'] ?? (m['agentApproval'] as Map)['status'] ?? 'pending',
                                      },
                                      () => _handleAgentApproval(i, approve: true),
                                      () => _handleAgentApproval(i, approve: false),
                                      () => _cancelAgentRun(i),
                                      surface, border, ink, muted, accent,
                                    ),
                                  if ((m['runStatus'] ?? '').toString() == 'cancelled')
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: OutlinedButton.icon(
                                        onPressed: _sending ? null : () => _resumeAgentRun(i),
                                        icon: const Icon(Icons.play_arrow_rounded, size: 16),
                                        label: const Text('Lanjutkan tugas'),
                                      ),
                                    ),
                                  if (m['truncated'] == true && !isStreaming)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: OutlinedButton.icon(
                                          onPressed: _sending ? null : () => _send(starter: 'Lanjutkan jawaban sebelumnya tepat dari bagian yang terpotong.'),
                                          icon: const Icon(Icons.auto_stories_outlined, size: 16),
                                          label: const Text('Lanjutkan jawaban'),
                                        ),
                                      ),
                                    ),
                                ],
                                if (m['billing'] is Map && (m['billing'] as Map)['amountRp'] is num)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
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
                                      onPressed: () => _action(action['target'].toString()),
                                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                                      label: Text(action['label']?.toString() ?? 'Buka layanan'),
                                    ),
                                  ),
                                if (m['sources'] is List && (m['sources'] as List).isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final src in (m['sources'] as List).whereType<Map>())
                                          ActionChip(
                                            avatar: Icon(Icons.public_rounded, size: 14, color: accent),
                                            label: Text((src['title'] ?? 'Sumber').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: ink)),
                                            backgroundColor: surface,
                                            side: BorderSide(color: border),
                                            onPressed: () => _openSourceUrl((src['url'] ?? '').toString()),
                                          ),
                                      ],
                                    ),
                                  ),
                                if (content.isNotEmpty && !isStreaming)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: IconButton(
                                      tooltip: 'Salin jawaban',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: content));
                                        _snack('Jawaban disalin.');
                                      },
                                      icon: Icon(Icons.copy_rounded, size: 18, color: muted),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                  ),
                )),
              ),


                SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
              if (!_enabled)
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
                        : '',
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                ),

              if (_isPaidMode) Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 5),
                child: Wrap(spacing: 5, runSpacing: 4, children: [
                  if (_lastModelUsed.isNotEmpty) _statusChip(_lastModelUsed, accent, surface),
                  if (_lastFallbackFrom.isNotEmpty) _statusChip('Fallback: $_lastFallbackFrom', const Color(0xFFD97706), surface),
                  if (_dailySpendLimitRp > 0) _statusChip(
                    'Rp $_dailySpentRp / $_dailySpendLimitRp · ${(100 * _dailySpentRp / _dailySpendLimitRp).round()}%',
                    _dailySpentRp >= _dailySpendLimitRp * .8 ? const Color(0xFFDC2626) : muted, surface),
                ]),
              ),
              SlimChatPromoStrip(banners: _chatBanners, visible: _chatMode != 'coding' && !keyboardOpen),

              // Composer
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 5, 12, 8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(13, 10, 10, 8),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: border),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.12 : 0.035), blurRadius: 14, offset: const Offset(0, 3))],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_pendingAttachments.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(spacing: 6, runSpacing: 6, children: [
                              for (int idx = 0; idx < _pendingAttachments.length; idx++)
                                Chip(
                                  avatar: Icon((_pendingAttachments[idx]['mimeType'] ?? '').toString().startsWith('image/')
                                      ? Icons.image_outlined : Icons.description_outlined, size: 16, color: accent),
                                  label: Text((_pendingAttachments[idx]['name'] ?? 'file').toString(),
                                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: ink)),
                                  backgroundColor: bg,
                                  side: BorderSide(color: border),
                                  deleteIconColor: muted,
                                  onDeleted: () => setState(() => _pendingAttachments.removeAt(idx)),
                                ),
                            ]),
                          ),
                        ),
                      if (_isAgentMode)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 6, runSpacing: 5, children: [
                            ActionChip(
                              avatar: const Icon(Icons.folder_outlined, size: 14),
                              label: Text(_activeRepo.isEmpty ? '@repo' : '@${_activeRepo.split('/').last}', style: const TextStyle(fontSize: 10.5)),
                              visualDensity: VisualDensity.compact,
                              onPressed: _sending ? null : () => _editActiveContext(repository: true),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.account_tree_outlined, size: 14),
                              label: Text(_activeBranch.isEmpty ? '@branch' : '@$_activeBranch', style: const TextStyle(fontSize: 10.5)),
                              visualDensity: VisualDensity.compact,
                              onPressed: _sending || _activeRepo.isEmpty ? null : () => _editActiveContext(repository: false),
                            ),
                          ])),
                        ),
                      if (_isAgentMode || _chatMode == 'coding')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(spacing: 6, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text('Otonomi', style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w700)),
                              for (final option in const [('ask', 'Tanya'), ('review', 'Tinjau')])
                                ChoiceChip(
                                  label: Text(option.$2, style: const TextStyle(fontSize: 10.5)),
                                  selected: _autonomyMode == option.$1,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: _sending ? null : (_) => setState(() => _autonomyMode = option.$1),
                                ),
                            ]),
                          ),
                        ),
                      TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 5,
                        enabled: _enabled && !_sending,
                        style: TextStyle(color: ink, fontSize: 15),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: 'Tanya Sahabat apa saja...',
                          hintStyle: TextStyle(color: muted, fontSize: 14),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 7),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Tambah lampiran',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            onPressed: _enabled && !_sending ? _pickAttachment : null,
                            icon: Icon(Icons.add_rounded, color: accent, size: 22),
                          ),
                          const SizedBox(width: 3),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => setState(() => _chatMode = _chatMode == 'coding' ? 'santai' : 'coding'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                              decoration: BoxDecoration(
                                color: (_chatMode == 'coding' ? const Color(0xFF2563EB) : const Color(0xFF0F9D75)).withOpacity(0.10),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: (_chatMode == 'coding' ? const Color(0xFF2563EB) : const Color(0xFF0F9D75)).withOpacity(0.28)),
                              ),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(_chatMode == 'coding' ? Icons.code_rounded : Icons.chat_bubble_outline_rounded,
                                    size: 13, color: _chatMode == 'coding' ? const Color(0xFF3B82F6) : const Color(0xFF0F9D75)),
                                const SizedBox(width: 5),
                                Text(_chatMode == 'coding' ? 'Coding' : 'Santai',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700,
                                      color: _chatMode == 'coding' ? const Color(0xFF3B82F6) : const Color(0xFF0F9D75))),
                              ]),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Input suara',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            onPressed: () => _snack('Fitur input suara segera hadir.'),
                            icon: Icon(Icons.mic_none_rounded, size: 20, color: muted),
                          ),
                          Expanded(child: Text(
                            '${(_chatMode == 'coding' || _activeRepo.isNotEmpty) ? math.max(_context, 12) : _context} konteks${_activeRepo.isNotEmpty ? ' · $_activeRepo' : ''}${_activeBranch.isNotEmpty ? ' · $_activeBranch' : ''}',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end, style: TextStyle(fontSize: 10.5, color: muted),
                          )),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 38, height: 38,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero,
                                backgroundColor: _sending ? const Color(0xFFDC3D43) : accent,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                              ),
                              onPressed: _sending ? () => _stop() : () => _send(),
                              child: Icon(_sending ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                                  color: Colors.white, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SizedBox(
              height: MediaQuery.paddingOf(context).top + 52,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      PopupMenuButton<String>(
                        tooltip: 'Menu obrolan',
                        icon: Icon(Icons.more_vert_rounded, color: accent, size: 25),
                        onSelected: (value) {
                          switch (value) {
                            case 'back': Navigator.pop(context); break;
                            case 'history': _history(); break;
                            case 'new': _newChat(); break;
                            case 'plugins': _openPluginHub(); break;
                            case 'reasoning': _showReasoningPicker(); break;
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'back', child: Text('Kembali')),
                          PopupMenuItem(value: 'history', child: Text('Riwayat obrolan')),
                          PopupMenuItem(value: 'new', child: Text('Obrolan baru')),
                          PopupMenuItem(value: 'plugins', child: Text('Plugin')),
                          PopupMenuItem(value: 'reasoning', child: Text('Penalaran')),
                        ],
                      ),
                      const Spacer(),
                      if (_tiers.isNotEmpty)
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: _openModelPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(_tierMeta(_activeTier).icon, color: Colors.white, size: 15),
                              const SizedBox(width: 6),
                              Text(
                                (_activeTier['id'] == 'sedang' ? 'Plus' : (_activeTier['label'] ?? _selectedTierId)).toString(),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(width: 3),
                              const Icon(Icons.expand_more_rounded, color: Colors.white, size: 17),
                            ]),
                          ),
                        ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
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

  Widget _buildAgentApprovalCard(
    Map<String, dynamic> approval,
    VoidCallback approve,
    VoidCallback reject,
    VoidCallback cancel,
    Color surface,
    Color border,
    Color ink,
    Color muted,
    Color accent,
  ) {
    final status = (approval['status'] ?? 'pending').toString();
    final action = (approval['action_type'] ?? 'mutasi GitHub').toString().replaceAll('_', ' ');
    final details = approval['payload'] is Map
        ? Map<String, dynamic>.from(approval['payload'] as Map)
        : <String, dynamic>{};
    final pending = status == 'pending';
    final expired = status == 'expired';
    final canDecide = pending &&
        ((approval['approval_token'] ?? _agentApprovalTokens[(approval['approval_id'] ?? '').toString()] ?? '').toString().isNotEmpty);
    final statusLabel = switch (status) {
      'approved' => 'Disetujui',
      'rejected' => 'Ditolak',
      'cancelled' => 'Dibatalkan',
      'expired' => 'Kedaluwarsa',
      _ when pending && !canDecide => 'Token tidak tersedia',
      _ => 'Menunggu persetujuan',
    };
    final isBundle = action == 'github_submit_pr_bundle' || action == 'submit_pr_bundle';
    final bundleBase = (details['base'] ?? 'main').toString();
    final bundleHead = (details['head'] ?? details['branch'] ?? '').toString();
    final bundleFiles = details['files'] is List ? (details['files'] as List) : const [];
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pending ? accent.withOpacity(.55) : border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.verified_user_outlined, color: pending ? accent : muted, size: 19),
          const SizedBox(width: 8),
          Expanded(child: Text(isBundle ? 'Bundle Perubahan GitHub' : 'Approval GitHub', style: TextStyle(color: ink, fontWeight: FontWeight.w800))),
          Text(statusLabel, style: TextStyle(color: pending ? accent : muted, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Text('Aksi: $action', style: TextStyle(color: ink, fontSize: 12.5, fontWeight: FontWeight.w600)),
        if (details['repo'] != null)
          Text('Repo: ${details['repo']}', style: TextStyle(color: muted, fontSize: 11.5)),
        if (isBundle && bundleHead.isNotEmpty)
          Text('Branch: $bundleBase -> $bundleHead', style: TextStyle(color: muted, fontSize: 11.5)),
        if (!isBundle && details['path'] != null)
          Text('File: ${details['path']}', style: TextStyle(color: muted, fontSize: 11.5)),
        if (!isBundle && details['branch'] != null)
          Text('Branch: ${details['branch']}', style: TextStyle(color: muted, fontSize: 11.5)),
        if (details['title'] != null)
          Text('Judul PR: ${details['title']}', style: TextStyle(color: muted, fontSize: 11.5)),
        if (isBundle && bundleFiles.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Daftar file (${bundleFiles.length}):', style: TextStyle(color: ink, fontSize: 11.5, fontWeight: FontWeight.w600)),
          for (final f in bundleFiles.take(10))
            Text('• ${f is Map ? (f['path'] ?? '').toString() : f.toString()}',
              style: TextStyle(color: muted, fontSize: 11, fontFamily: 'monospace')),
        ],
        if (details['workflow'] != null)
          Text('Workflow: ${details['workflow']}', style: TextStyle(color: muted, fontSize: 11.5)),
        if ((details['content_preview'] ?? '').toString().isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0B1220) : const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(9)),
            child: Text((details['content_preview']).toString(), maxLines: 10, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, height: 1.35, color: ink)),
          ),
        if (expired) Text('Buat permintaan baru untuk memperoleh token approval yang masih berlaku.', style: TextStyle(color: muted, fontSize: 11.5)),
        if (pending && !canDecide)
          Text('Token approval tidak tersedia pada perangkat ini. Kamu tetap bisa membatalkan run atau mengirim ulang tugas.', style: TextStyle(color: muted, fontSize: 11.5)),
        if (pending) ...[
          if (canDecide) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(
                onPressed: reject,
                child: const Text('Tolak'),
              )),
              const SizedBox(width: 8),
              Expanded(child: FilledButton.icon(
                onPressed: approve,
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Setujui & jalankan'),
              )),
            ]),
            const SizedBox(height: 5),
            Text('Persetujuan sekali pakai berlaku maksimal 10 menit.', style: TextStyle(color: muted, fontSize: 10.5)),
          ],
          SizedBox(width: double.infinity, child: TextButton.icon(
            onPressed: cancel,
            icon: const Icon(Icons.stop_circle_outlined, size: 15),
            label: const Text('Batalkan run'),
          )),
        ],
      ]),
    );
  }

  Widget _buildSupabaseApprovalCard(
    Map<String, dynamic> approval,
    VoidCallback once,
    VoidCallback always,
    Color surface,
    Color border,
    Color ink,
    Color muted,
    Color accent,
  ) {
    final sql = (approval['query'] ?? '').toString();
    final risk = (approval['risk_level'] ?? 'normal').toString();
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: risk == 'dangerous' ? Colors.orange.withOpacity(.65) : border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: risk == 'dangerous' ? Colors.orange : Colors.green),
          const SizedBox(width: 8),
          Expanded(child: Text('Izin perubahan Supabase', style: TextStyle(color: ink, fontWeight: FontWeight.w700))),
          if (risk == 'dangerous') const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 18),
        ]),
        const SizedBox(height: 8),
        Text(risk == 'dangerous' ? 'Operasi berisiko tinggi. Konfirmasi tambahan wajib.' : 'Periksa SQL sebelum mengizinkan eksekusi.', style: TextStyle(color: muted, fontSize: 12.5)),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.black.withOpacity(.08), borderRadius: BorderRadius.circular(10)),
          child: SelectableText(sql, style: TextStyle(color: ink, fontFamily: 'monospace', fontSize: 12)),
        ),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: once,
          icon: const Icon(Icons.lock_open_rounded, size: 17),
          label: const Text('Izinkan sekali'),
        )),
        SizedBox(width: double.infinity, child: OutlinedButton(
          onPressed: always,
          child: const Text('Izinkan selalu untuk proyek ini'),
        )),
        Text('Izin selalu dapat dicabut dari pengaturan konektor. Operasi berisiko tetap meminta konfirmasi khusus.', style: TextStyle(color: muted, fontSize: 11.5)),
      ]),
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
                                'Asisten DesaPay',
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
                        const SizedBox(height: 4),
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
                      onTap: () => _send(starter: p),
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
