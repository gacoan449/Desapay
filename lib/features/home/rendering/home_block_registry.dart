import 'package:flutter/material.dart';

import '../models/home_block.dart';

typedef HomeBlockBuilder = Widget Function(BuildContext context, HomeBlock block);

/// Registry builder agar penambahan blok tidak membuat switch besar di HomeScreen.
class HomeBlockRegistry {
  HomeBlockRegistry({Map<String, HomeBlockBuilder>? builders})
      : _builders = Map<String, HomeBlockBuilder>.from(builders ?? const {});

  final Map<String, HomeBlockBuilder> _builders;

  void register(String type, HomeBlockBuilder builder) => _builders[type] = builder;
  HomeBlockBuilder? operator [](String type) => _builders[type];
  Set<String> get supportedTypes => Set.unmodifiable(_builders.keys);

  static HomeBlockRegistry withDefaults({required Map<String, HomeBlockBuilder> builders}) {
    final registry = HomeBlockRegistry();
    for (final type in const [
      'saldo_card', 'banner_carousel', 'quick_actions', 'menu_grid',
      'announcement', 'promo_strip', 'promo_cards', 'service_highlights',
      'member_badge', 'cs_button', 'flash_promo', 'voucher_strip',
    ]) {
      final builder = builders[type];
      registry.register(type, builder ?? (_, __) => const SizedBox.shrink());
    }
    return registry;
  }
}

class HomeBlockRenderer extends StatelessWidget {
  const HomeBlockRenderer({
    super.key,
    required this.block,
    required this.registry,
    required this.isNewUser,
    required this.isKycPending,
    required this.memberLevel,
  });

  final HomeBlock block;
  final HomeBlockRegistry registry;
  final bool isNewUser;
  final bool isKycPending;
  final String memberLevel;

  @override
  Widget build(BuildContext context) {
    if (!block.isAvailableAt(DateTime.now()) ||
        !block.matchesAudience(isNewUser: isNewUser, isKycPending: isKycPending, memberLevel: memberLevel)) {
      return const SizedBox.shrink();
    }
    final builder = registry[block.type];
    return builder == null ? const SizedBox.shrink() : builder(context, block);
  }
}
