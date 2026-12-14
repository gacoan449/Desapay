import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'dp_components.dart';

/// Galeri komponen internal. Route hanya didaftarkan pada build debug.
class DpComponentCatalogScreen extends StatelessWidget {
  const DpComponentCatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    assert(() {
      if (!kDebugMode) throw FlutterError('Katalog komponen hanya tersedia pada mode debug.');
      return true;
    }());
    return Scaffold(
      appBar: const DpAppBar(title: 'Design system'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Buttons', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          DpButton(label: 'Primary button', onPressed: () {}),
          const SizedBox(height: 8),
          DpButton(label: 'Secondary button', variant: DpButtonVariant.secondary, onPressed: () {}),
          const SizedBox(height: 8),
          DpButton(label: 'Outline button', variant: DpButtonVariant.outline, onPressed: () {}),
          const SizedBox(height: 8),
          DpButton(label: 'Text button', variant: DpButtonVariant.text, onPressed: () {}),
          const Divider(height: 32),
          Text('Card & input', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          DpCard(child: const Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text('DpCard'), Text('Surface mengikuti tema aktif.') ])),
          const SizedBox(height: 12),
          const DpInput(label: 'Contoh input', hint: 'Masukkan teks'),
          const Divider(height: 32),
          Text('Chips & badges', style: Theme.of(context).textTheme.titleLarge),
          const Wrap(spacing: 8, runSpacing: 8, children: [
            DpChip(label: 'Terpilih', selected: true),
            DpChip(label: 'Normal'),
            DpBadge(label: 'Baru'),
            DpStatusPill(status: 'pending'),
            DpStatusPill(status: 'sukses'),
            DpStatusPill(status: 'gagal'),
          ]),
          const Divider(height: 32),
          Text('Skeleton & empty state', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const DpSkeleton(height: 18, width: 180),
          const SizedBox(height: 8),
          const DpSkeleton(height: 72),
          const SizedBox(height: 12),
          const DpEmptyState(title: 'Belum ada data',
            description: 'Contoh komponen keadaan kosong.'),
          const SizedBox(height: 24),
          DpButton(label: 'Tampilkan bottom sheet', variant: DpButtonVariant.outline,
            onPressed: () => DpBottomSheet.show<void>(context: context,
              child: const Padding(padding: EdgeInsets.all(24),
                child: Text('Contoh DpBottomSheet')))),
        ],
      ),
    );
  }
}
