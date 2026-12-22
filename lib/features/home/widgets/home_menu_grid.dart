import 'dart:async';

import 'package:flutter/material.dart';

import '../../../widgets/menu_item.dart';
import '../models/home_menu.dart';
import '../navigation/home_deep_link.dart';

class HomeMenuGrid extends StatelessWidget {
  const HomeMenuGrid({
    super.key,
    required this.menus,
  });

  final Stream<List<HomeMenu>> menus;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<HomeMenu>>(
      stream: menus,
      builder: (context, snapshot) {
        final items = snapshot.hasData
            ? snapshot.data!
            : HomeMenuDefaults.build();
        final visible = items.where((item) => item.enabled).toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        if (visible.isEmpty) return const SizedBox.shrink();

        return GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 22,
          crossAxisSpacing: 8,
          padding: EdgeInsets.zero,
          children: visible.map((item) {
            return MenuItem(
              icon: HomeMenuIconRegistry.resolve(item.iconKey),
              title: item.title,
              badgeColor: item.badgeColor,
              iconColor: item.iconColor,
              imageUrl: item.imageUrl,
              highlight: item.highlight,
              onTap: () => HomeDeepLink.open(context, item.target),
            );
          }).toList(growable: false),
        );
      },
    );
  }
}
