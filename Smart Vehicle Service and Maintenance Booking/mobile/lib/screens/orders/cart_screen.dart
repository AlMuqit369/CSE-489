import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/cart_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
import 'checkout_screen.dart';
import 'order_widgets.dart';

/// The cart, grouped by shop. Each shop is checked out on its own because it
/// packs, delivers and gets paid for its own order.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartController>();
    final shops = cart.shops;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Cart')),
      body: shops.isEmpty
          ? const EmptyState(
              icon: Icons.shopping_cart_outlined,
              title: 'Your cart is empty',
              message: 'Add parts and accessories from the Shop tab.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (shops.length > 1)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Items from different shops are ordered separately.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ),
                for (final group in shops) ...[
                  _ShopGroup(group: group),
                  const SizedBox(height: 16),
                ],
              ],
            ),
    );
  }
}

class _ShopGroup extends StatelessWidget {
  const _ShopGroup({required this.group});

  final CartShop group;

  @override
  Widget build(BuildContext context) {
    final cart = context.read<CartController>();
    return AppCard(
      key: Key('cart-shop-${group.shop.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.storefront_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(group.shop.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 32, top: 2),
            child: Text(deliveryLabel(group.shop.delivery), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
          const Divider(height: 20),
          for (final line in group.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: 52,
                      child: ProductImage(photo: line.product.cover, category: line.product.category, iconSize: 22),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line.product.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('${formatBdt(line.product.finalPrice)} / ${line.product.unit}',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  QuantityStepper(
                    key: Key('cart-qty-${line.product.id}'),
                    value: line.quantity,
                    max: CartController.limitFor(line.product),
                    onChanged: (q) => cart.setQuantity(line.product.id, q),
                  ),
                ],
              ),
            ),
          const Divider(height: 12),
          AmountRow('Items (${group.units})', group.itemsTotal, bold: true),
          const SizedBox(height: 8),
          FilledButton(
            key: Key('cart-checkout-${group.shop.id}'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => CheckoutScreen(shopId: group.shop.id),
            )),
            child: const Text('Checkout'),
          ),
        ],
      ),
    );
  }
}

/// − 2 +, where − at 1 removes the item.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({super.key, required this.value, required this.onChanged, this.max = 99});

  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: const Key('qty-minus'),
          visualDensity: VisualDensity.compact,
          tooltip: value == 1 ? 'Remove' : 'One less',
          onPressed: () => onChanged(value - 1),
          icon: Icon(value == 1 ? Icons.delete_outline : Icons.remove),
        ),
        SizedBox(
          width: 24,
          child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        IconButton(
          key: const Key('qty-plus'),
          visualDensity: VisualDensity.compact,
          tooltip: 'One more',
          onPressed: value >= max ? null : () => onChanged(value + 1),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}
