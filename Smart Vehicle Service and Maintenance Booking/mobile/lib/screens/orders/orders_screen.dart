import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/order.dart';
import '../../state/auth_controller.dart';
import '../../state/orders_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'order_details_screen.dart';
import 'order_widgets.dart';

/// "My orders" for customers, or a shop owner's orders from all branches:
/// active, completed or cancelled, newest first.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<OrdersController>().load());
  }

  Future<void> _open(ShopOrder o) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderDetailsScreen(orderId: o.id, initial: o)));
    if (mounted) context.read<OrdersController>().load();
  }

  @override
  Widget build(BuildContext context) {
    final orders = context.watch<OrdersController>();
    final shop = context.watch<AuthController>().user?.role == UserRole.garageOwner;
    final Widget list;
    if (!orders.hasLoaded && orders.error == null) {
      list = const Center(child: CircularProgressIndicator());
    } else if (orders.error != null && orders.orders.isEmpty) {
      list = ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load orders', message: orders.error),
      ]);
    } else if (orders.orders.isEmpty) {
      list = ListView(children: [
        EmptyState(
          icon: Icons.receipt_long_outlined,
          title: switch (orders.filter) {
            OrderFilter.active => 'No active orders',
            OrderFilter.completed => 'No completed orders yet',
            OrderFilter.cancelled => 'No cancelled orders',
          },
          message: shop && orders.filter == OrderFilter.active
              ? 'Orders customers place for your listed products show up here.'
              : !shop && orders.filter == OrderFilter.active
                  ? 'Add parts to your cart in the Shop tab and check out.'
                  : null,
        ),
      ]);
    } else {
      list = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: orders.orders.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _OrderTile(order: orders.orders[i], shop: shop, onTap: () => _open(orders.orders[i])),
      );
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: Text(shop ? 'Shop orders' : 'My orders')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SegmentedButton<OrderFilter>(
              key: const Key('orders-filter'),
              showSelectedIcon: false,
              segments: [
                for (final f in OrderFilter.values)
                  ButtonSegment(
                    value: f,
                    label: Text(f == OrderFilter.active && orders.activeCount > 0
                        ? '${f.label} (${orders.activeCount})'
                        : f.label),
                  ),
              ],
              selected: {orders.filter},
              onSelectionChanged: (s) => orders.setFilter(s.first),
            ),
          ),
          Expanded(child: RefreshIndicator(onRefresh: orders.load, child: list)),
        ],
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order, required this.shop, this.onTap});

  final ShopOrder order;
  final bool shop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return AppCard(
      key: Key('order-${o.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(shop ? o.customerName : o.shop.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              OrderStatusPill(o),
            ],
          ),
          const SizedBox(height: 4),
          Text(o.summary, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                o.fulfilment == Fulfilment.pickup ? Icons.storefront_outlined : Icons.local_shipping_outlined,
                size: 16,
                color: AppColors.muted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  [
                    o.code,
                    if (shop) o.shop.name,
                    if (o.createdAt != null) formatWhen(o.createdAt!),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
              Text(formatBdt(o.total), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          if (o.status.isActive && !o.payment.isPaid)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                o.payment.method == OrderPayMethod.cash ? 'Cash · not paid yet' : 'Online · not paid yet',
                style: const TextStyle(fontSize: 12, color: AppColors.accent),
              ),
            ),
        ],
      ),
    );
  }
}
