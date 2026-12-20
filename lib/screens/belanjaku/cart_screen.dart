import 'package:flutter/material.dart';

import '../../services/belanjaku/cart_service.dart';
import 'checkout_screen.dart';

class BelanjakuCartScreen extends StatefulWidget {
  const BelanjakuCartScreen({super.key, required this.onCartChanged});

  final VoidCallback onCartChanged;

  @override
  State<BelanjakuCartScreen> createState() => _BelanjakuCartScreenState();
}

class _BelanjakuCartScreenState extends State<BelanjakuCartScreen> {
  final cart = BelanjakuCartService.instance;

  String _rp(int value) {
    final formatted = value.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (match) => match[1]! + '.',
        );
    return 'Rp ' + formatted;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Keranjang Belanja')),
      body: cart.items.isEmpty
          ? const Center(child: Text('Keranjang masih kosong.'))
          : Column(
              children: [
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: cart.items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = cart.items[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                item.product.imageUrl.isEmpty
                                    ? const CircleAvatar(child: Icon(Icons.shopping_basket_outlined))
                                    : CircleAvatar(backgroundImage: NetworkImage(item.product.imageUrl)),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(item.product.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 4),
                                      Text(_rp(item.product.price) + ' / ' + item.product.unit),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                                    padding: EdgeInsets.zero,
                                    onPressed: () => setState(() {
                                      cart.setQuantity(item.product.id, item.quantity - 1);
                                      widget.onCartChanged();
                                    }),
                                    icon: const Icon(Icons.remove_circle_outline),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Text(item.quantity.toString()),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                                    padding: EdgeInsets.zero,
                                    onPressed: item.quantity < item.product.stock
                                        ? () => setState(() {
                                              cart.setQuantity(item.product.id, item.quantity + 1);
                                              widget.onCartChanged();
                                            })
                                        : null,
                                    icon: const Icon(Icons.add_circle_outline),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Subtotal'),
                            Text(
                              _rp(cart.total),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const BelanjakuCheckoutScreen(),
                              ),
                            ),
                            child: const Text('Lanjut Checkout'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
