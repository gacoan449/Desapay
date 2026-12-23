import 'package:flutter/material.dart';

/// Top bar pills + "Fitur AI Unggulan" horizontal strip matching the
/// Sahabat DesaPay rich assistant layout.
class SahabatFeaturedBar extends StatelessWidget {
  final String activeTierLabel;
  final IconData activeTierIcon;
  final Color activeTierColor;
  final bool isPaidMode;
  final VoidCallback onOpenModelPicker;
  final void Function(String prompt) onQuickPrompt;
  final VoidCallback onOpenAttachment;
  final bool dark;

  const SahabatFeaturedBar({
    super.key,
    required this.activeTierLabel,
    required this.activeTierIcon,
    required this.activeTierColor,
    required this.isPaidMode,
    required this.onOpenModelPicker,
    required this.onQuickPrompt,
    required this.onOpenAttachment,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xFF0E1628) : Colors.white;
    final cardBg = dark ? const Color(0xFF141E33) : const Color(0xFFF8FAFC);
    final border = dark ? const Color(0xFF23304A) : const Color(0xFFE2E8F0);
    final ink = dark ? Colors.white : const Color(0xFF0F172A);
    final upgradeBg = dark ? const Color(0xFF2A2112) : const Color(0xFFFFFBEB);
    final upgradeBorder = dark ? const Color(0xFF785A1E) : const Color(0xFFFCD34D);
    final upgradeText = dark ? const Color(0xFFFDE68A) : const Color(0xFF92400E);

    final features = <({IconData icon, Color color, String label, VoidCallback onTap})>[
      (
        icon: Icons.bar_chart_rounded,
        color: const Color(0xFF2563EB),
        label: 'Analisis\nTransaksi',
        onTap: () => onQuickPrompt('Tolong analisis transaksi terakhir dan ringkas kondisi saldo saya.'),
      ),
      (
        icon: Icons.receipt_long_rounded,
        color: const Color(0xFF0EA5E9),
        label: 'Ringkas\nStruk/PPOB',
        onTap: () => onQuickPrompt('Bantu cek dan ringkas status transaksi PPOB terakhir saya.'),
      ),
      (
        icon: Icons.work_outline_rounded,
        color: const Color(0xFFB45309),
        label: 'Konsultasi\nBisnis',
        onTap: () => onQuickPrompt('Saya mau konsultasi strategi bisnis atau ide usaha hari ini.'),
      ),
      (
        icon: Icons.camera_alt_outlined,
        color: const Color(0xFF475569),
        label: 'Voice &\nFoto',
        onTap: onOpenAttachment,
      ),
    ];

    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onOpenModelPicker,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: activeTierColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(activeTierIcon, size: 15, color: Colors.white),
                        const SizedBox(width: 5),
                        Text(
                          activeTierLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 3),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Colors.white),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onOpenModelPicker,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: upgradeBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: upgradeBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF59E0B)),
                        const SizedBox(width: 5),
                        Text(
                          isPaidMode
                              ? 'Mode Berbayar Aktif • Ganti Model'
                              : 'Upgrade ke Pro • Hemat • Plus',
                          style: TextStyle(
                            color: upgradeText,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Fitur AI Unggulan',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          const SizedBox(height: 7),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in features)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: f.onTap,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(f.icon, size: 18, color: f.color),
                            const SizedBox(width: 7),
                            Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.15,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive action panel + follow-up suggestion chips displayed below
/// rich AI responses.
class SahabatQuickActionPanel extends StatelessWidget {
  final bool showCsButton;
  final VoidCallback onOpenCs;
  final VoidCallback onOpenAttachment;
  final void Function(String prompt) onQuickPrompt;
  final void Function(String target) onOpenTarget;
  final bool dark;

  const SahabatQuickActionPanel({
    super.key,
    required this.showCsButton,
    required this.onOpenCs,
    required this.onOpenAttachment,
    required this.onQuickPrompt,
    required this.onOpenTarget,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    final border = dark ? const Color(0xFF23304A) : const Color(0xFFE2E8F0);
    final panelBg = dark ? const Color(0xFF141E33) : const Color(0xFFF8FAFC);
    final tipBg = dark ? const Color(0xFF17253B) : const Color(0xFFEFF6FF);
    final ink = dark ? Colors.white : const Color(0xFF0F172A);
    final muted = dark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showCsButton) ...[
            const Text(
              'Satu Klik Terhubung',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onOpenCs,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2563EB), Color(0xFF10B981)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.support_agent_rounded, color: Colors.white, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Hubungi CS Resmi DesaPay',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.92),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Terhubung Langsung',
                        style: TextStyle(
                          color: Color(0xFF059669),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tipBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lightbulb_rounded, size: 16, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Tips Cepat: Siapkan ID Pelanggan / Nomor Akun & screenshot kendala agar langsung ditangani tim prioritas.',
                      style: TextStyle(fontSize: 11, color: muted, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _toolChip(
                icon: Icons.attach_file_rounded,
                label: 'Unggah Screenshot',
                bg: panelBg,
                border: border,
                ink: ink,
                onTap: onOpenAttachment,
              ),
              _toolChip(
                icon: Icons.manage_search_rounded,
                label: 'Cek Transaksi Terakhir',
                bg: panelBg,
                border: border,
                ink: ink,
                onTap: () => onQuickPrompt('Tolong cek status transaksi terakhir saya.'),
              ),
              _toolChip(
                icon: Icons.phone_in_talk_rounded,
                label: 'Minta CS Hubungi',
                bg: panelBg,
                border: border,
                ink: ink,
                onTap: () => onOpenTarget('cs'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _suggestChip('💰 Cek Komisi & Koin', border, ink,
                    () => onQuickPrompt('Bagaimana cara cek komisi dan koin saya?')),
                const SizedBox(width: 6),
                _suggestChip('🧾 Analisis Struk Gagal', border, ink,
                    () => onQuickPrompt('Transaksi/struk saya gagal, apa yang harus saya lakukan?')),
                const SizedBox(width: 6),
                _suggestChip('🛍️ Panduan Belanjaku', border, ink,
                    () => onOpenTarget('belanjaku')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolChip({
    required IconData icon,
    required String label,
    required Color bg,
    required Color border,
    required Color ink,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: const Color(0xFF2563EB)),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: ink)),
          ],
        ),
      ),
    );
  }

  Widget _suggestChip(String label, Color border, Color ink, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: ink)),
      ),
    );
  }
}
