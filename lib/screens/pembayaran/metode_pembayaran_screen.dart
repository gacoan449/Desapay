import 'package:flutter/material.dart';

import '../../config/app_tokens.dart';
import '../../models/payment_channel.dart';
import '../../services/tripay_service.dart';

class MetodePembayaranScreen extends StatefulWidget {
  final String nominal;
  const MetodePembayaranScreen({super.key, required this.nominal});

  @override
  State<MetodePembayaranScreen> createState() => _MetodePembayaranScreenState();
}

class _MetodePembayaranScreenState extends State<MetodePembayaranScreen> {
  final TriPayService _service = TriPayService();
  late Future<List<PaymentChannel>> _channels;

  @override
  void initState() {
    super.initState();
    _channels = _service.getPaymentChannels();
  }

  void _reload() => setState(() => _channels = _service.getPaymentChannels());

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        title: const Text("Pilih Metode Bayar", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
        backgroundColor: tokens.primary,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context)),
      ),
      body: FutureBuilder<List<PaymentChannel>>(
        future: _channels,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.wifi_off_rounded, size: 42),
                const SizedBox(height: 12),
                Text(snapshot.error.toString(), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh), label: const Text('Coba lagi')),
              ]),
            ));
          }
          final channels = snapshot.data ?? const <PaymentChannel>[];
          if (channels.isEmpty) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Belum ada kanal pembayaran aktif.'),
              TextButton(onPressed: _reload, child: const Text('Muat ulang')),
            ]));
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              itemCount: channels.length,
              itemBuilder: (context, index) {
                final channel = channels[index];
                return Card(
                  color: tokens.surface,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                    leading: CircleAvatar(
                      backgroundColor: tokens.primary.withOpacity(.08),
                      child: channel.icon.isNotEmpty
                        ? ClipOval(child: Image.network(channel.icon, width: 34, height: 34,
                            errorBuilder: (_, __, ___) => Icon(Icons.account_balance_wallet, color: tokens.primary)))
                        : Icon(Icons.account_balance_wallet, color: tokens.primary),
                    ),
                    title: Text(channel.name, style: TextStyle(fontWeight: FontWeight.bold, color: tokens.textMain)),
                    subtitle: Text('${channel.group} • Biaya Rp ${channel.fee}'),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                    onTap: () => Navigator.pop(context, channel.code),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
