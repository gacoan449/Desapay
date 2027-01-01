import 'package:flutter/material.dart';

import '../../ai_engine/theme/sahabat_theme_tokens.dart';

class SahabatHistoryDrawer extends StatefulWidget {
  const SahabatHistoryDrawer({
    super.key,
    required this.threads,
    required this.onSelect,
    this.activeThreadId = '',
    this.currentTierLabel = 'Gratis',
    this.userInitial = 'D',
    this.onNewChat,
    this.onOpenPlugins,
    this.onOpenMemory,
    this.onPinThread,
    this.onDeleteThread,
  });

  final List<Map<String, dynamic>> threads;
  final ValueChanged<Map<String, dynamic>> onSelect;
  final String activeThreadId;
  final String currentTierLabel;
  final String userInitial;
  final VoidCallback? onNewChat;
  final VoidCallback? onOpenPlugins;
  final VoidCallback? onOpenMemory;
  final ValueChanged<Map<String, dynamic>>? onPinThread;
  final ValueChanged<Map<String, dynamic>>? onDeleteThread;

  @override
  State<SahabatHistoryDrawer> createState() => _SahabatHistoryDrawerState();
}

class _SahabatHistoryDrawerState extends State<SahabatHistoryDrawer> {
  final TextEditingController _search = TextEditingController();
  bool _searching = false;
  String _filter = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _dateLabel(Object? raw) {
    final date = DateTime.tryParse((raw ?? '').toString());
    if (date == null) return 'Tanggal tidak diketahui';
    final now = DateTime.now();
    if (DateUtils.isSameDay(date, now)) return 'Hari ini';
    if (DateUtils.isSameDay(date, now.subtract(const Duration(days: 1)))) {
      return 'Kemarin';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    return '${date.day} ${months[date.month - 1]}';
  }

  bool _matchesFilter(Map<String, dynamic> thread) {
    final messages = (thread['messages'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final needsApproval = messages.any((message) {
      final approval = message['agentApproval'];
      final status = (message['agentApprovalStatus'] ??
              (approval is Map ? approval['status'] : 'pending'))
          .toString();
      return approval is Map &&
          (status == 'pending' || status == 'awaiting_approval');
    });
    final running = messages.any((message) =>
        message['streaming'] == true ||
        const ['queued', 'running']
            .contains((message['runStatus'] ?? '').toString()));
    switch (_filter) {
      case 'needs_you':
        return needsApproval;
      case 'running':
        return running;
      default:
        return true;
    }
  }

  List<Map<String, dynamic>> get _filteredThreads {
    final query = _search.text.trim().toLowerCase();
    return widget.threads.where((thread) {
      final title = (thread['title'] ?? 'Obrolan baru').toString().toLowerCase();
      return title.contains(query) && _matchesFilter(thread);
    }).toList();
  }

  void _openAction(VoidCallback? action) {
    Navigator.of(context).pop();
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SahabatThemeTokens.of(context);
    final drawerWidth =
        (MediaQuery.sizeOf(context).width * .84).clamp(280.0, 360.0).toDouble();

    return Drawer(
      width: drawerWidth,
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 10, 8),
              child: Row(
                children: [
                  if (!_searching)
                    Text(
                      'Sahabat',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.3,
                        color: tokens.textPrimary,
                      ),
                    )
                  else
                    Expanded(
                      child: TextField(
                        controller: _search,
                        autofocus: true,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(color: tokens.textPrimary, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Cari obrolan',
                          hintStyle: TextStyle(color: tokens.textSecondary),
                          isDense: true,
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  if (!_searching) const Spacer(),
                  IconButton(
                    tooltip: 'Cari obrolan',
                    onPressed: () => setState(() {
                      _searching = !_searching;
                      if (!_searching) _search.clear();
                    }),
                    icon: Icon(Icons.search_rounded,
                        color: tokens.textPrimary, size: 22),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        color: tokens.textSecondary, size: 21),
                  ),
                ],
              ),
            ),
            _DrawerActionTile(
              icon: Icons.edit_square,
              label: 'Obrolan baru',
              tokens: tokens,
              onTap: () => _openAction(widget.onNewChat),
            ),
            _DrawerActionTile(
              icon: Icons.extension_outlined,
              label: 'Plugin',
              tokens: tokens,
              onTap: () => _openAction(widget.onOpenPlugins),
            ),
            _DrawerActionTile(
              icon: Icons.psychology_outlined,
              label: 'Memori',
              tokens: tokens,
              onTap: () => _openAction(widget.onOpenMemory),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Divider(height: 1, thickness: 1, color: tokens.borderHairline),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  for (final option in const [
                    ('all', 'Semua'),
                    ('needs_you', 'Perlu persetujuan'),
                    ('running', 'Berjalan'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _TonalFilterChip(
                        label: option.$2,
                        selected: _filter == option.$1,
                        tokens: tokens,
                        onTap: () => setState(() => _filter = option.$1),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 16, 7),
              child: Text(
                'Obrolan',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: _filteredThreads.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Belum ada obrolan yang cocok.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                      itemCount: _filteredThreads.length,
                      itemBuilder: (context, index) {
                        final thread = _filteredThreads[index];
                        final selected =
                            (thread['id'] ?? '').toString() == widget.activeThreadId;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Material(
                            color: selected
                                ? tokens.surfaceElevated
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(24),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                              title: Text(
                                (thread['title'] ?? 'Obrolan baru').toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                _dateLabel(thread['updated'] ?? thread['created_at']),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                ),
                              ),
                              trailing: PopupMenuButton<String>(
                                tooltip: 'Opsi obrolan',
                                icon: Icon(Icons.more_horiz_rounded,
                                    color: tokens.textSecondary, size: 20),
                                onSelected: (value) {
                                  if (value == 'pin') widget.onPinThread?.call(thread);
                                  if (value == 'delete') widget.onDeleteThread?.call(thread);
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'pin',
                                    child: Text(thread['pinned'] == true
                                        ? 'Lepas pin'
                                        : 'Pin obrolan'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Hapus'),
                                  ),
                                ],
                              ),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onSelect(thread);
                                },
                              ),
                            ),
                        );
                      },
                    ),
            ),
            Divider(height: 1, thickness: 1, color: tokens.borderHairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: tokens.accentSoft,
                    child: Text(
                      widget.userInitial,
                      style: TextStyle(
                        color: tokens.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'DesaPay • ${widget.currentTierLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _openAction(widget.onNewChat),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Baru'),
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.textPrimary,
                      backgroundColor: tokens.surfaceElevated,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: const StadiumBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerActionTile extends StatelessWidget {
  const _DrawerActionTile({
    required this.icon,
    required this.label,
    required this.tokens,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final SahabatThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        leading: Icon(icon, size: 22, color: tokens.textSecondary),
        title: Text(
          label,
          style: TextStyle(
            fontSize: 14.5,
            color: tokens.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
        onTap: onTap,
      );
}

class _TonalFilterChip extends StatelessWidget {
  const _TonalFilterChip({
    required this.label,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final SahabatThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: selected ? tokens.chipActiveBg : tokens.surfaceElevated,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? Colors.transparent : tokens.borderHairline,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? tokens.chipActiveText : tokens.textSecondary,
              ),
            ),
          ),
        ),
      );
}
