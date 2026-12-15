import 'package:flutter/material.dart';

import '../models/home_block.dart';
import '../rendering/home_block_registry.dart';

/// Lazy renderer untuk layout Firestore. Pemilik halaman menyuplai builder
/// visual agar tiap blok tetap memakai widget dan service resmi aplikasi.
class HomeLayoutView extends StatelessWidget {
  const HomeLayoutView({
    super.key,
    required this.layout,
    required this.registry,
    required this.isNewUser,
    required this.isKycPending,
    required this.memberLevel,
    this.padding = EdgeInsets.zero,
  });

  final Stream<HomeLayout> layout;
  final HomeBlockRegistry registry;
  final bool isNewUser;
  final bool isKycPending;
  final String memberLevel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<HomeLayout>(
      stream: layout,
      builder: (context, snapshot) {
        if (!snapshot.hasData && !snapshot.hasError) {
          return const _HomeLayoutSkeleton();
        }
        // Jika stream gagal sebelum data live tersedia, jangan biarkan konten
        // beranda kosong; gunakan urutan default yang sama dengan desain lama.
        final layout = snapshot.data ?? HomeLayout.defaultLayout();
        final blocks = layout.blocks
            .where((block) => block.enabled)
            .toList(growable: false);
        return ListView.builder(
          padding: padding,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: blocks.length,
          itemBuilder: (context, index) => HomeBlockRenderer(
            key: ValueKey(blocks[index].id),
            block: blocks[index],
            registry: registry,
            isNewUser: isNewUser,
            isKycPending: isKycPending,
            memberLevel: memberLevel,
          ),
        );
      },
    );
  }
}

class _HomeLayoutSkeleton extends StatelessWidget {
  const _HomeLayoutSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Column(
      children: List.generate(
        3,
        (index) => Container(
          height: index == 0 ? 116 : 72,
          margin: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }
}
