import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'widgets/sahabat_history_drawer.dart';
import 'widgets/sahabat_message_tile.dart';
import 'widgets/sahabat_source_pills.dart';
import 'utils/sahabat_scroll_to_bottom.dart';
import 'utils/sahabat_scroll_visibility.dart';
import '../ai_engine/streaming/smooth_text_reveal_pacer.dart';
import '../ai_engine/theme/sahabat_theme_tokens.dart';
import 'widgets/sahabat_composer.dart';
import 'widgets/sahabat_sheets.dart';
import 'widgets/sahabat_memory_manager_sheet.dart';
import '../ai_engine/data/sahabat_memory_client.dart';
import '../ai_engine/data/desapay_edge_provider.dart';
import '../ai_engine/models/ai_message.dart';
import '../ai_engine/state/sahabat_chat_controller.dart';
import 'widgets/sahabat_task_card.dart';
import 'widgets/sahabat_artifact_card.dart';
import 'widgets/slim_chat_promo_strip.dart';
import 'sahabat_plugin_hub_page.dart';
import 'models/sahabat_agent_run_state.dart';

part 'sahabat_desapay_page_actions.dart';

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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final ValueNotifier<bool> _showScrollToBottom = ValueNotifier<bool>(false);
  bool _userPinnedToBottom = true;
  bool _isProgrammaticScroll = false;
  bool _scrollToBottomInFlight = false;
  final HomeBannerRepository _bannerRepository = HomeBannerRepository();
  late final SahabatChatController _chatController;
  int? _engineMessageIndex;
  String? _appliedEngineTerminalMessageId;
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
  final Set<String> _approvalBusyIds = <String>{};
  String _lastModelUsed = '';
  String _lastFallbackFrom = '';
  String _reasoningEffort = 'minimal';
  String _maintenance = '';
  String _streamStatus = '';
  final ImagePicker _picker = ImagePicker();
  final List<Map<String, dynamic>> _pendingAttachments = [];
  int _requestGeneration = 0;
  Timer? _scrollThrottleTimer;
  late final SmoothTextRevealPacer _textRevealPacer;
  int? _revealMessageIndex;
  String _revealTarget = '';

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
    _chatController = SahabatChatController(DesapayEdgeProvider(
      supabaseUrl: _supabaseUrl,
      publishableKey: _supabaseKey,
      tokenProvider: _requireAuthToken,
    ));
    _textRevealPacer = SmoothTextRevealPacer(onFrame: _handleTextRevealFrame);
    _chatController.addListener(_syncEngineController);
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_handleScrollPosition);
    _loadLocal();
    _refresh();
    _setupAgentRunRealtime();
  }

  void _handleTextRevealFrame(String visibleText) {
    final index = _revealMessageIndex;
    if (!mounted || index == null || index < 0 || index >= _messages.length) return;
    _messages[index]['text'] = visibleText;
    _messages[index]['streaming'] =
        _chatController.sending || _textRevealPacer.isRevealing;
    if (_scroll.hasClients && _userPinnedToBottom && !_isProgrammaticScroll) _toBottom();
    setState(() {});
  }

  @override
  void dispose() {
    _requestGeneration++;
    _scrollThrottleTimer?.cancel();
    _textRevealPacer.dispose();
    _showScrollToBottom.dispose();
    WidgetsBinding.instance.removeObserver(this);
    final channel = _agentRunChannel;
    if (channel != null) unawaited(Supabase.instance.client.removeChannel(channel).then<void>((_) {}));
    _input.dispose();
    _chatController.removeListener(_syncEngineController);
    _chatController.dispose();
    _scrollThrottleTimer?.cancel();
    _scroll.removeListener(_handleScrollPosition);
    _scroll.dispose();
    super.dispose();
  }

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'guest';
  String get _storageKey => 'sahabat_threads_$_uid';

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (shouldResyncAgentRunOnLifecycle(state)) {
      _setupAgentRunRealtime();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = SahabatThemeTokens.of(context);
    final bg = tokens.canvas;
    final surface = tokens.surface;
    final border = tokens.borderHairline;
    final ink = tokens.textPrimary;
    final muted = tokens.textSecondary;
    final accent = tokens.accent;
    final codeBg = tokens.surfaceElevated;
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
        key: _scaffoldKey,
        backgroundColor: bg,
        extendBodyBehindAppBar: false,
        drawer: SahabatHistoryDrawer(
          threads: _threads,
          onSelect: _selectThread,
          activeThreadId: _activeThreadId,
          currentTierLabel: (_activeTier['label'] ?? 'Gratis').toString(),
          userInitial: _uid.isNotEmpty ? _uid.substring(0, 1).toUpperCase() : 'D',
          onNewChat: _newChat,
          onOpenPlugins: _openPluginHub,
          onOpenMemory: _showMemoryManager,
          onOpenSettings: _openPluginHub,
          onPinThread: _pinThread,
          onDeleteThread: _deleteThread,
        ),
        appBar: AppBar(
          backgroundColor: tokens.canvas,
          foregroundColor: tokens.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          automaticallyImplyLeading: false,
          leadingWidth: 56,
          leading: IconButton(
            tooltip: 'Menu',
            icon: const Icon(Icons.menu_rounded, size: 23),
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          titleSpacing: 0,
          title: const SizedBox.shrink(),
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _TierSelectorPill(
                  label: (_activeTier['label'] ?? (_isPaidMode ? 'PAYG' : 'Gratis')).toString(),
                  tokens: tokens,
                  onTap: _openModelPicker,
                ),
              ),
            ),
          ],
        ),
        body: Stack(
        children: [
          Positioned.fill(
            child: Column(
              children: [
              // Area Chat (Full-width AI + User Pill)
              Expanded(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (notification) {
                    if (!_isProgrammaticScroll) _updateScrollPillVisibility();
                    return false;
                  },
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is UserScrollNotification &&
                          notification.direction != ScrollDirection.idle) {
                        _userPinnedToBottom = false;
                        if (_scroll.hasClients) {
                          final distance = (_scroll.position.maxScrollExtent -
                                  _scroll.position.pixels)
                              .clamp(0.0, double.infinity)
                              .toDouble();
                          if (distance <= 80.0) _userPinnedToBottom = true;
                        }
                      }
                      if (notification is ScrollUpdateNotification &&
                          !_isProgrammaticScroll &&
                          _scroll.hasClients) {
                        final distance = (_scroll.position.maxScrollExtent -
                                _scroll.position.pixels)
                            .clamp(0.0, double.infinity)
                            .toDouble();
                        if (distance <= 80.0) _userPinnedToBottom = true;
                        _updateScrollPillVisibility();
                      } else if ((notification is ScrollStartNotification ||
                              notification is ScrollEndNotification) &&
                          !_isProgrammaticScroll) {
                        _updateScrollPillVisibility();
                      }
                      return false;
                    },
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
                        heroForeground: tokens.chipActiveText,
                      )
                    : AnimatedBuilder(
                        animation: _chatController,
                        builder: (context, _) => ListView.builder(
                        controller: _scroll,
                        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.viewInsetsOf(context).bottom + 116),
                        itemCount: _messages.length,
                        itemBuilder: (c, i) => RepaintBoundary(
                          key: ValueKey(_messages[i]['id'] ?? i),
                          child: Builder(builder: (c) {
                          final m = _messages[i];
                          final isAi = m['role'] == 'ai';
                          final isStreaming = m['streaming'] == true;
                          final content = (m['text'] ?? '').toString();
                          final previousPrompt = i > 0 && _messages[i - 1]['role'] != 'ai'
                              ? (_messages[i - 1]['text'] ?? '').toString()
                              : '';
                          final action = m['action'];

                          if (!isAi) {
                            final isHiddenInternal = m['hidden'] == true ||
                                (content.startsWith('Mutasi GitHub "') && content.contains('sudah DISETUJUI'));
                            if (isHiddenInternal) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: MediaQuery.sizeOf(context).width * .82,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                      decoration: BoxDecoration(
                                        color: tokens.userBubbleBg,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(content, style: TextStyle(
                                        color: tokens.userBubbleText, fontSize: 15, height: 1.4)),
                                    ),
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
                                  if (m['reauthorizationRequired'] == true)
                                    Container(
                                      margin: const EdgeInsets.only(top: 12),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        const Text('Izin konektor perlu diperbarui', style: TextStyle(fontWeight: FontWeight.w700)),
                                        Text((m['missingScopes'] is List && (m['missingScopes'] as List).isNotEmpty)
                                          ? 'Izin yang dibutuhkan: ${(m['missingScopes'] as List).join(', ')}'
                                          : 'Buka Plugin Hub untuk memeriksa dan menghubungkan ulang akun.',
                                          style: TextStyle(color: muted, fontSize: 12)),
                                        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                                          onPressed: _openPluginHub,
                                          icon: const Icon(Icons.extension_rounded, size: 16),
                                          label: const Text('Buka Plugin Hub'),
                                        )),
                                      ]),
                                    ),
                                  SahabatMarkdownView(
                                    text: content,
                                    textColor: ink,
                                    mutedColor: muted,
                                    codeBgColor: codeBg,
                                    borderColor: border,
                                    accentColor: accent,
                                  ),
                                  if (isStreaming && content.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    SahabatTileStreamingPulse(color: accent),
                                  ],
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
                                    child: SahabatSourcePills(
                                      sources: (m['sources'] as List).whereType<Map>()
                                          .map((source) => Map<String, dynamic>.from(source))
                                          .toList(),
                                      onOpen: (uri) => _openSourceUrl(uri.toString()),
                                    ),
                                  ),
                                if (content.isNotEmpty && !isStreaming)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Salin jawaban',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: content));
                                            _snack('Jawaban disalin.');
                                          },
                                          icon: Icon(Icons.copy_rounded, size: 18, color: muted),
                                        ),
                                        IconButton(
                                          tooltip: 'Buat ulang',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: _sending || previousPrompt.isEmpty
                                              ? null
                                              : () => _send(starter: previousPrompt),
                                          icon: Icon(Icons.refresh_rounded, size: 18, color: muted),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          );
                          }),
                        ),
                      ),
                    ),
                  ),
                )),
                    ),
                  ),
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

              if (_pendingAttachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                  child: Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 6, runSpacing: 4,
                    children: [
                      for (int idx = 0; idx < _pendingAttachments.length; idx++)
                        InputChip(
                          avatar: Icon((_pendingAttachments[idx]['mimeType'] ?? '').toString().startsWith('image/')
                            ? Icons.image_outlined : Icons.description_outlined, size: 15),
                          label: Text((_pendingAttachments[idx]['name'] ?? 'File').toString(),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                          onDeleted: () => setState(() => _pendingAttachments.removeAt(idx)),
                        ),
                    ],
                  )),
                ),
              SafeArea(top: false, child: SahabatComposer(
                controller: _input, sending: _sending, enabled: _enabled,
                onChanged: (_) => setState(() {}), onPlus: _showComposerOptions,
                onSend: _send, onStop: _stop,
              )),
            ],
          ),
                ),
            ],
          ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _showScrollToBottom,
            builder: (context, visible, _) {
              if (!visible) return const SizedBox.shrink();
              return Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: EdgeInsets.only(
                    right: 18,
                    bottom: 126 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Material(
                    color: accent,
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => unawaited(_scrollToBottomReliable()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.south_rounded, color: tokens.chipActiveText, size: 17),
                            const SizedBox(width: 6),
                            Text(
                              'Ke bawah',
                              style: TextStyle(
                                color: tokens.chipActiveText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),

        ],
      ),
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


class _TierSelectorPill extends StatelessWidget {
  const _TierSelectorPill({
    required this.label,
    required this.tokens,
    required this.onTap,
  });

  final String label;
  final SahabatThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: tokens.surface,
        shape: StadiumBorder(
          side: BorderSide(color: tokens.borderHairline),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.expand_more_rounded, color: tokens.textSecondary, size: 17),
              ],
            ),
          ),
        ),
      );
}
