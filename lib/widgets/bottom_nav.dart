import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/app_tokens.dart';
import '../screens/home/home_screen.dart';
import '../screens/riwayat/riwayat_screen.dart';
import '../screens/profil/profil_screen.dart';
import '../features/ai_chat/sahabat_desapay_page.dart';
import '../features/wallet/wallet_hub_page.dart';
import '../screens/belanjaku/belanjaku_home_screen.dart';
import '../screens/profil/bantuan_cs_screen.dart';
import '../screens/ppob/semua_layanan_screen.dart';
import '../features/games/game_center_page.dart';

class BottomNav extends StatefulWidget {
  const BottomNav({super.key});
  @override
  State<BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<BottomNav> {
  int _currentIndex = 0;
  static const List<Widget> _pages = [
    HomeScreen(),
    RiwayatScreen(),
    SizedBox.shrink(),
    WalletHubPage(),
    ProfilScreen(),
  ];

  void _changeTab(int index) {
    HapticFeedback.selectionClick();
    if (index == 2) {
      Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const SahabatDesaPayPage()),
      ).then((target) {
        if (!mounted || target == null) return;
        switch (target) {
          case 'wallet':
            setState(() => _currentIndex = 3);
            break;
          case 'ppob':
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SemuaLayananScreen()),
            );
            break;
          case 'belanjaku':
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BelanjakuHomeScreen()),
            );
            break;
          case 'cs':
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BantuanCsScreen()),
            );
            break;
        }
      });
      return;
    }
    if (index != _currentIndex) setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Scaffold(
      backgroundColor: tokens.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(index: _currentIndex, children: _pages),
          if (_currentIndex == 0)
            Positioned(
              right: 14,
              bottom: 14,
              child: SafeArea(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const GameCenterPage()),
                    ),
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFFFD76A), Color(0xFFFF9F1C)],
                        ),
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF9F1C).withOpacity(.30),
                            blurRadius: 13,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.sports_esports_rounded,
                        color: Color(0xFF51320A),
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: tokens.shadow.withOpacity(.08),
              blurRadius: 20,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _item(0, Icons.home_outlined, Icons.home_rounded, 'Beranda', tokens),
                _item(1, Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Riwayat', tokens),
                GestureDetector(
                  onTap: () => _changeTab(2),
                  child: Transform.translate(
                    offset: const Offset(0, -13),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF43A5FF), Color(0xFF0752D5), Color(0xFF063B9E)],
                            ),
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF125BC3).withOpacity(.28),
                                blurRadius: 16,
                                offset: const Offset(0, 7),
                              ),
                            ],
                          ),
                          child: const Icon(Icons.auto_awesome, color: Colors.white, size: 29),
                        ),
                        const SizedBox(height: 3),
                        const Text('Chat AI', style: TextStyle(
                          fontSize: 10, fontWeight: FontWeight.w800,
                          color: Color(0xFF125BC3),
                        )),
                      ],
                    ),
                  ),
                ),
                _item(3, Icons.account_balance_wallet_outlined,
                  Icons.account_balance_wallet_rounded, 'Dompet', tokens),
                _item(4, Icons.person_outline_rounded, Icons.person_rounded, 'Profil', tokens),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(int index, IconData icon, IconData active, String label, AppTokens tokens) {
    final selected = _currentIndex == index;
    return InkWell(
      onTap: () => _changeTab(index),
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? active : icon, size: 24,
              color: selected ? tokens.primary : tokens.textSub),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(
              fontSize: 10,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? tokens.primary : tokens.textSub,
            )),
          ],
        ),
      ),
    );
  }
}
