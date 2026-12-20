import 'package:flutter/material.dart';

import '../../services/belanjaku/delivery_area_service.dart';

class BelanjakuDeliveryAreaScreen extends StatelessWidget {
  const BelanjakuDeliveryAreaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pilih Wilayah')),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: BelanjakuDeliveryAreaService().watchActiveAreas(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Wilayah belum dapat dimuat.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final areas = snapshot.data!;
          if (areas.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Wilayah layanan belum diatur admin.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView.separated(
            itemCount: areas.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final area = areas[index];
              final name = area['name'] as String? ?? 'Wilayah';
              final subdistrict = area['subdistrict'] as String? ?? '';

              return ListTile(
                leading: const Icon(
                  Icons.location_on_outlined,
                  color: Color(0xFF0866D9),
                ),
                title: Text(name),
                subtitle: subdistrict.isEmpty ? null : Text(subdistrict),
                onTap: () => Navigator.pop(
                  context,
                  <String, String>{
                    'id': area['id'] as String,
                    'name': name,
                    'subdistrict': subdistrict,
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
