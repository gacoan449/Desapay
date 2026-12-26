import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Layar / Bottom Sheet PIN modern sekelas corporate:
/// - Tanpa keyboard bawaan OS (custom spacious numpad).
/// - Indikator 6 titik dengan animasi scale-pop + haptic feedback.
/// - Auto-submit otomatis saat digit ke-6 masuk.
/// - Animasi shake + titik merah + haptic error + pesan tenang saat salah.
/// - Tombol biometrik (Sidik Jari / Face ID) di pojok kiri bawah numpad.
class CorporatePinSheet extends StatefulWidget {
  const CorporatePinSheet({
    super.key,
    required this.onSubmit,
    this.title = 'Masukkan PIN DesaPay',
    this.subtitle = 'Konfirmasi keamanan untuk melanjutkan transaksi',
    this.maxAttempts = 3,
    this.onBiometric,
    this.pinLength = 6,
  });

  /// Mengembalikan `true` jika PIN valid, `false` jika salah.
  final Future<bool> Function(String pin) onSubmit;
  final String title;
  final String subtitle;
  final int maxAttempts;
  final Future<bool> Function()? onBiometric;
  final int pinLength;

  static Future<bool> show(
    BuildContext context, {
    required Future<bool> Function(String pin) onSubmit,
    String title = 'Masukkan PIN DesaPay',
    String subtitle = 'Konfirmasi keamanan untuk melanjutkan transaksi',
    int maxAttempts = 3,
    Future<bool> Function()? onBiometric,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CorporatePinSheet(
        onSubmit: onSubmit,
        title: title,
        subtitle: subtitle,
        maxAttempts: maxAttempts,
        onBiometric: onBiometric,
      ),
    );
    return result == true;
  }

  @override
  State<CorporatePinSheet> createState() => _CorporatePinSheetState();
}

class _CorporatePinSheetState extends State<CorporatePinSheet>
    with SingleTickerProviderStateMixin {
  String _pin = '';
  bool _verifying = false;
  bool _isError = false;
  int _attemptsLeft = 3;
  String? _errorMessage;

  late final AnimationController _shakeController;

  @override
  void initState() {
    super.initState();
    _attemptsLeft = widget.maxAttempts;
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _onDigit(String digit) {
    if (_verifying || _attemptsLeft <= 0 || _pin.length >= widget.pinLength) {
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _isError = false;
      _errorMessage = null;
      _pin += digit;
    });

    if (_pin.length == widget.pinLength) {
      _verifyPin(_pin);
    }
  }

  void _onBackspace() {
    if (_verifying || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isError = false;
      _errorMessage = null;
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  Future<void> _verifyPin(String pin) async {
    setState(() => _verifying = true);
    bool ok = false;
    try {
      ok = await widget.onSubmit(pin);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;

    if (ok) {
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
      return;
    }

    HapticFeedback.heavyImpact();
    _attemptsLeft = (_attemptsLeft - 1).clamp(0, widget.maxAttempts);
    setState(() {
      _verifying = false;
      _isError = true;
      _pin = '';
      _errorMessage = _attemptsLeft > 0
          ? 'PIN salah. Sisa $_attemptsLeft percobaan.'
          : 'Akses dikunci sementara. Coba beberapa saat lagi.';
    });
    _shakeController.forward(from: 0);
  }

  Future<void> _handleBiometric() async {
    if (_verifying || widget.onBiometric == null) return;
    HapticFeedback.lightImpact();
    setState(() => _verifying = true);
    final ok = await widget.onBiometric!();
    if (!mounted) return;
    setState(() => _verifying = false);
    if (ok) {
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF071326) : Colors.white;
    final surface = isDark ? const Color(0xFF0F2038) : const Color(0xFFF7F8FA);
    final ink = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFFA8B6CC) : const Color(0xFF64748B);
    final accent = isDark ? const Color(0xFFD4AF37) : theme.colorScheme.primary;
    final border = isDark ? const Color(0xFF4D4122) : const Color(0xFFE2E8F0);
    final danger = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: border, width: 0.9)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const SizedBox(width: 32),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.subtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: Icon(Icons.close_rounded, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 28),
            // 6-Dot Indicator with Shake animation
            AnimatedBuilder(
              animation: _shakeController,
              builder: (context, child) {
                final dx = math.sin(_shakeController.value * math.pi * 6) *
                    (1 - _shakeController.value) *
                    12;
                return Transform.translate(offset: Offset(dx, 0), child: child);
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.pinLength, (i) {
                  final filled = i < _pin.length;
                  final dotColor = _isError
                      ? danger
                      : (filled ? accent : border.withOpacity(0.8));
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutBack,
                    margin: const EdgeInsets.symmetric(horizontal: 9),
                    width: filled ? 16 : 13,
                    height: filled ? 16 : 13,
                    decoration: BoxDecoration(
                      color: filled || _isError ? dotColor : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: dotColor,
                        width: filled ? 0 : 1.6,
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 20,
              child: _verifying
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Text(
                      _errorMessage ?? '',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: danger,
                      ),
                    ),
            ),
            const SizedBox(height: 18),
            // Custom borderless spacious numpad
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final d in row)
                      _numKey(
                        label: d,
                        ink: ink,
                        surface: surface,
                        onTap: () => _onDigit(d),
                      ),
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // Biometric button bottom-left
                SizedBox(
                  width: 76,
                  height: 60,
                  child: widget.onBiometric == null
                      ? const SizedBox.shrink()
                      : InkWell(
                          onTap: _handleBiometric,
                          borderRadius: BorderRadius.circular(999),
                          child: Center(
                            child: Icon(
                              Icons.fingerprint_rounded,
                              size: 32,
                              color: accent,
                            ),
                          ),
                        ),
                ),
                _numKey(
                  label: '0',
                  ink: ink,
                  surface: surface,
                  onTap: () => _onDigit('0'),
                ),
                SizedBox(
                  width: 76,
                  height: 60,
                  child: InkWell(
                    onTap: _onBackspace,
                    borderRadius: BorderRadius.circular(999),
                    child: Center(
                      child: Icon(
                        Icons.backspace_outlined,
                        size: 24,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _numKey({
    required String label,
    required Color ink,
    required Color surface,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 76,
      height: 60,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w600,
              color: ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
