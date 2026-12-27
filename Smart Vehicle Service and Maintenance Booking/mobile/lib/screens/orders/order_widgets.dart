import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/order.dart';
import '../../state/cart_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'cart_screen.dart';
import '../../widgets/glass.dart';

/// "Delivery ৳80 · up to 15 km", "Free delivery" or "Pickup only".
String deliveryLabel(DeliveryTerms d) {
  if (!d.offered) return 'Pickup only';
  final price = d.fee == 0 ? 'Free delivery' : 'Delivery ${formatBdt(d.fee)}';
  final km = d.radiusKm;
  return km == null ? price : '$price · up to ${km == km.roundToDouble() ? km.toInt() : km} km';
}

/// "Today, 10:30 AM" or "Mon, 8 Dec 2026, 10:30 AM".
String formatWhen(DateTime t) =>
    '${DateUtils.isSameDay(t, DateTime.now()) ? 'Today' : formatDate(t)}, ${formatTime(t)}';

Color orderStatusColor(OrderStatus s) => switch (s) {
  OrderStatus.placed => AppColors.pending,
  OrderStatus.cancelled => AppColors.error,
  OrderStatus.completed => AppColors.muted,
  _ => AppColors.primary,
};

class OrderStatusPill extends StatelessWidget {
  const OrderStatusPill(this.order, {super.key});

  final ShopOrder order;

  @override
  Widget build(BuildContext context) => StatusPill(label: order.statusLabel, color: orderStatusColor(order.status));
}

/// Cart icon with the number of items, opening the cart.
class CartButton extends StatelessWidget {
  const CartButton({super.key});

  @override
  Widget build(BuildContext context) {
    final count = context.watch<CartController>().count;
    return IconButton(
      key: const Key('cart-button'),
      tooltip: count == 0 ? 'Cart' : 'Cart ($count)',
      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CartScreen())),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: const Icon(Icons.shopping_cart_outlined),
      ),
    );
  }
}

/// The sandbox gateway: choose mobile banking or card and confirm (or
/// simulate a decline). Test mode, so no card or account details are asked
/// for. Returns the method and whether to succeed, or null if closed.
Future<(OnlinePayVia, bool)?> showSandboxPayment(BuildContext context, double amount) {
  var via = OnlinePayVia.mobileBanking;
  return showGlassDialog<(OnlinePayVia, bool)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Sandbox payment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Test mode: no real money moves and no card or account details are needed.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            RadioGroup<OnlinePayVia>(
              groupValue: via,
              onChanged: (v) => setState(() => via = v ?? via),
              child: const Column(
                children: [
                  RadioListTile(
                    key: Key('sandbox-via-mobile_banking'),
                    contentPadding: EdgeInsets.zero,
                    value: OnlinePayVia.mobileBanking,
                    title: Text('Mobile banking'),
                    subtitle: Text('bKash / Nagad'),
                  ),
                  RadioListTile(
                    key: Key('sandbox-via-card'),
                    contentPadding: EdgeInsets.zero,
                    value: OnlinePayVia.card,
                    title: Text('Card'),
                    subtitle: Text('Visa / Mastercard'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text('Pay ${formatBdt(amount)}?', style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('sandbox-fail'),
            onPressed: () => Navigator.pop(context, (via, false)),
            child: const Text('Simulate a decline'),
          ),
          FilledButton(
            key: const Key('sandbox-confirm'),
            onPressed: () => Navigator.pop(context, (via, true)),
            child: const Text('Confirm payment'),
          ),
        ],
      ),
    ),
  );
}

/// A label and an amount on one line, for totals.
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.amount, {super.key, this.bold = false, this.free = false});

  final String label;
  final double amount;
  final bool bold;

  /// Shows "Free" for 0.
  final bool free;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.normal, fontSize: bold ? 16 : 14);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(free && amount == 0 ? 'Free' : formatBdt(amount), style: style),
        ],
      ),
    );
  }
}
