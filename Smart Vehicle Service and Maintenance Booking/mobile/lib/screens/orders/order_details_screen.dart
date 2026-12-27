import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/order.dart';
import '../../services/api_client.dart';
import '../../services/links.dart';
import '../../services/order_api.dart';
import '../../state/auth_controller.dart';
import '../../state/orders_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/reason_dialog.dart';
import '../chat/chat_screen.dart';
import 'order_widgets.dart';

/// One order, for the customer or the shop: progress, items and totals,
/// payment, pickup or delivery details, contact, and the next step. Once paid
/// the summary is the receipt.
class OrderDetailsScreen extends StatefulWidget {
  const OrderDetailsScreen({super.key, required this.orderId, this.initial});

  final int orderId;
  final ShopOrder? initial;

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  late ShopOrder? _order = widget.initial;
  String? _error;
  bool _busy = false;

  bool get _isShop => context.read<AuthController>().user?.role == UserRole.garageOwner;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final o = await context.read<OrderApi>().get(widget.orderId);
      if (mounted) setState(() => _order = o);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Runs an action that returns the updated order.
  Future<void> _run(Future<ShopOrder> Function(OrderApi api) action, String done) async {
    setState(() => _busy = true);
    final orders = context.read<OrdersController>();
    try {
      final o = await action(context.read<OrderApi>());
      if (!mounted) return;
      setState(() => _order = o);
      showSnack(context, done);
      orders.load();
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.fieldErrors['reason'] ?? e.message);
      _load(); // e.g. a declined payment is noted on the order
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay(ShopOrder o) async {
    final choice = await showSandboxPayment(context, o.total);
    if (choice == null || !mounted) return;
    await _run((api) => api.pay(o.id, choice.$1, simulateFailure: !choice.$2), 'Paid ${formatBdt(o.total)}. Thank you!');
  }

  Future<void> _cancel(ShopOrder o) async {
    final reason = await askForReason(
      context,
      title: 'Cancel order ${o.code}?',
      message: _isShop
          ? 'The items go back into your stock${o.payment.isPaid ? ' and the online payment is refunded (sandbox)' : ''}. '
              'The customer sees your reason.'
          : 'The items go back to the shop${o.payment.isPaid ? ' and your online payment is refunded (sandbox)' : ''}.',
      confirmLabel: 'Cancel order',
      reasonRequired: _isShop,
      reasonLabel: _isShop ? 'Reason for the customer' : 'Reason (optional)',
    );
    if (reason == null || !mounted) return;
    await _run(
      (api) => api.setStatus(o.id, OrderStatus.cancelled, reason: reason.trim().isEmpty ? null : reason.trim()),
      'Order cancelled.',
    );
  }

  String _nextLabel(ShopOrder o, OrderStatus next) => switch (next) {
    OrderStatus.confirmed => 'Confirm order',
    OrderStatus.ready => 'Mark ready for pickup',
    OrderStatus.outForDelivery => 'Send out for delivery',
    OrderStatus.completed => o.fulfilment == Fulfilment.pickup ? 'Mark picked up' : 'Mark delivered',
    _ => next.label,
  };

  Future<void> _launch(Uri uri, String what) async {
    final opened = await context.read<Links>().open(uri);
    if (!opened && mounted) showSnack(context, 'Could not open $what on this device.');
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    if (o == null) {
      return Scaffold(
        appBar: AppBar(),
        body: _error == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(icon: Icons.receipt_long_outlined, title: 'Order not found', message: _error),
      );
    }
    final shop = _isShop;
    return Scaffold(
      appBar: AppBar(title: Text(o.code)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    shop ? o.customerName : o.shop.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                OrderStatusPill(o, key: const Key('order-status')),
              ],
            ),
            if (o.createdAt != null)
              Text('Placed ${formatWhen(o.createdAt!)}${shop ? ' · ${o.shop.name}' : ''}',
                  style: const TextStyle(color: AppColors.muted)),
            if (o.status == OrderStatus.cancelled) ...[
              const SizedBox(height: 12),
              _notice(
                '${o.cancelledAutomatically ? 'Cancelled automatically' : 'Cancelled by ${o.cancelledByShop ? 'the shop' : shop ? 'the customer' : 'you'}'}'
                '${o.cancelReason == null ? '' : ': ${o.cancelReason}'}'
                '${o.payment.status == OrderPayStatus.refunded ? '\n${formatBdt(o.total)} was refunded (sandbox).' : ''}',
                AppColors.error,
              ),
            ] else ...[
              const SizedBox(height: 16),
              _Progress(order: o),
            ],
            const SizedBox(height: 16),
            _fulfilmentCard(o, shop),
            const SizedBox(height: 12),
            _summary(o),
            const SizedBox(height: 12),
            ..._actions(o, shop),
            if (o.history.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Updates', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final h in o.history.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Icon(Icons.circle, size: 8, color: AppColors.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(h.note ?? h.status?.label ?? ''),
                            Text(
                              [if (h.at != null) formatWhen(h.at!), if (h.by != null) h.by!].join(' · '),
                              style: const TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _notice(String text, Color color) => Container(
    key: const Key('order-notice'),
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
    child: Text(text),
  );

  Widget _fulfilmentCard(ShopOrder o, bool shop) {
    final pickup = o.fulfilment == Fulfilment.pickup;
    return AppCard(
      key: const Key('order-fulfilment'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(pickup ? Icons.storefront_outlined : Icons.local_shipping_outlined, color: AppColors.primary),
              const SizedBox(width: 10),
              Text(o.fulfilment.label, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          if (pickup)
            Text([o.shop.name, if (o.shop.address != null) o.shop.address!].join('\n'))
          else
            Text(o.deliveryAddress ?? '', key: const Key('order-address')),
          if (shop) Text('Customer phone: ${o.contactPhone}') else Text('Your phone: ${o.contactPhone}'),
          if ((o.note ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Note: ${o.note}', style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (shop)
                OutlinedButton.icon(
                  key: const Key('order-call-customer'),
                  onPressed: () => _launch(Links.call(o.contactPhone), 'the phone app'),
                  icon: const Icon(Icons.call_outlined),
                  label: const Text('Call'),
                )
              else ...[
                OutlinedButton.icon(
                  key: const Key('order-message-shop'),
                  onPressed: () => openShopChat(context, garageId: o.shop.id),
                  icon: const Icon(Icons.forum_outlined),
                  label: const Text('Message'),
                ),
                if (o.shop.phone != null)
                  OutlinedButton.icon(
                    onPressed: () => _launch(Links.call(o.shop.phone!), 'the phone app'),
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Call'),
                  ),
              ],
              if (shop && !pickup && o.deliveryLocation != null)
                OutlinedButton.icon(
                  key: const Key('order-directions'),
                  onPressed: () => _launch(Links.directions(o.deliveryLocation!), 'maps'),
                  icon: const Icon(Icons.directions_outlined),
                  label: const Text('Directions'),
                ),
              if (!shop && pickup && o.shop.location != null)
                OutlinedButton.icon(
                  key: const Key('order-directions'),
                  onPressed: () => _launch(Links.directions(o.shop.location!), 'maps'),
                  icon: const Icon(Icons.directions_outlined),
                  label: const Text('Directions'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Items, totals and payment: the receipt once paid.
  Widget _summary(ShopOrder o) {
    final paid = o.payment.isPaid;
    return AppCard(
      key: const Key('order-summary'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(paid ? Icons.receipt_long : Icons.shopping_bag_outlined, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(paid ? 'Receipt' : 'Order summary', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Text(o.code, style: const TextStyle(color: AppColors.muted)),
            ],
          ),
          const Divider(height: 20),
          for (final i in o.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${i.quantity} × ${formatBdt(i.unitPrice)}'
                          '${i.discount != null ? ' (${i.discount}% off ${formatBdt(i.originalPrice)})' : ''}',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  Text(formatBdt(i.lineTotal)),
                ],
              ),
            ),
          const Divider(height: 16),
          AmountRow('Items', o.itemsTotal),
          if (o.fulfilment == Fulfilment.delivery) AmountRow('Delivery', o.deliveryFee, free: true),
          AmountRow('Total', o.total, bold: true),
          const Divider(height: 16),
          Row(
            children: [
              Expanded(child: Text('Payment: ${o.payment.methodLabel}')),
              StatusPill(
                key: const Key('order-payment-status'),
                label: o.payment.status.label,
                color: switch (o.payment.status) {
                  OrderPayStatus.paid => AppColors.primary,
                  OrderPayStatus.refunded => AppColors.muted,
                  OrderPayStatus.unpaid => AppColors.pending,
                },
              ),
            ],
          ),
          if (o.payment.payBy != null)
            Text(
              'If it is not paid by ${formatTime(o.payment.payBy!)}, the order is cancelled.',
              key: const Key('order-pay-by'),
              style: const TextStyle(fontSize: 12, color: AppColors.pending),
            ),
          if (o.payment.paidAt != null)
            Text('Paid ${formatWhen(o.payment.paidAt!)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          if (o.payment.reference != null)
            Text('Transaction ${o.payment.reference}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          if (o.completedAt != null)
            Text('${o.fulfilment == Fulfilment.pickup ? 'Picked up' : 'Delivered'} ${formatWhen(o.completedAt!)}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }

  List<Widget> _actions(ShopOrder o, bool shop) {
    final a = o.actions;
    final buttons = <Widget>[];
    void gap() => buttons.add(const SizedBox(height: 8));
    if (!shop) {
      if (a.canPay) {
        buttons.add(FilledButton.icon(
          key: const Key('order-pay'),
          onPressed: _busy ? null : () => _pay(o),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.lock_outline),
          label: Text('Pay ${formatBdt(o.total)} online'),
        ));
        gap();
      }
    } else {
      if (a.canMarkCash) {
        buttons.add(FilledButton.tonalIcon(
          key: const Key('order-cash'),
          onPressed: _busy ? null : () => _run((api) => api.cashReceived(o.id), 'Cash recorded.'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.payments_outlined),
          label: Text('Cash received · ${formatBdt(o.total)}'),
        ));
        gap();
      }
      final next = a.nextStatus;
      if (next != null) {
        final blocked = next == OrderStatus.completed && !a.canComplete;
        buttons.add(FilledButton(
          key: const Key('order-next'),
          onPressed: _busy || blocked ? null : () => _run((api) => api.setStatus(o.id, next), 'Order updated.'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: Text(_nextLabel(o, next)),
        ));
        if (blocked) {
          buttons.add(Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              o.payment.method == OrderPayMethod.cash
                  ? 'Record the cash first.'
                  : 'Waiting for the customer to pay online.',
              key: const Key('order-blocked'),
              style: const TextStyle(color: AppColors.muted),
              textAlign: TextAlign.center,
            ),
          ));
        }
        gap();
      }
    }
    if (a.canCancel) {
      buttons.add(TextButton(
        key: const Key('order-cancel'),
        onPressed: _busy ? null : () => _cancel(o),
        style: TextButton.styleFrom(foregroundColor: AppColors.error),
        child: const Text('Cancel order'),
      ));
    } else if (!shop && o.status.isActive) {
      buttons.add(const Text(
        'To change or cancel a confirmed order, message the shop.',
        style: TextStyle(fontSize: 12, color: AppColors.muted),
        textAlign: TextAlign.center,
      ));
    }
    return buttons;
  }
}

/// Placed → Confirmed → Ready / On the way → Picked up / Delivered.
class _Progress extends StatelessWidget {
  const _Progress({required this.order});

  final ShopOrder order;

  @override
  Widget build(BuildContext context) {
    final pickup = order.fulfilment == Fulfilment.pickup;
    final steps = [
      (OrderStatus.placed, 'Placed'),
      (OrderStatus.confirmed, 'Confirmed'),
      pickup ? (OrderStatus.ready, 'Ready') : (OrderStatus.outForDelivery, 'On the way'),
      (OrderStatus.completed, pickup ? 'Picked up' : 'Delivered'),
    ];
    final at = steps.indexWhere((s) => s.$1 == order.status);
    return Row(
      key: const Key('order-progress'),
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                Icon(
                  i <= at ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: i <= at ? AppColors.primary : AppColors.muted,
                ),
                const SizedBox(height: 4),
                Text(
                  steps[i].$2,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: i == at ? FontWeight.w700 : FontWeight.normal,
                    color: i <= at ? AppColors.primaryDark : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
