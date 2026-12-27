import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/geo.dart';
import '../../models/order.dart';
import '../../services/api_client.dart';
import '../../services/order_api.dart';
import '../../state/auth_controller.dart';
import '../../state/cart_controller.dart';
import '../../state/orders_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../location_picker_screen.dart';
import 'order_details_screen.dart';
import 'order_widgets.dart';

/// Checkout for one shop's items: pickup or home delivery (if the shop
/// delivers), contact phone, cash or online (sandbox) payment, then place it.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.shopId});

  final int shopId;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _form = GlobalKey<FormState>();
  late final _phone = TextEditingController(text: context.read<AuthController>().user?.phone ?? '');
  final _address = TextEditingController();
  final _note = TextEditingController();
  Fulfilment _fulfilment = Fulfilment.pickup;
  OrderPayMethod _pay = OrderPayMethod.cash;
  GeoPoint? _location;
  bool _placing = false;
  Map<String, String> _serverErrors = const {};

  @override
  void dispose() {
    _phone.dispose();
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickLocation() async {
    final p = await Navigator.of(context).push<GeoPoint>(MaterialPageRoute(
      builder: (_) => LocationPickerScreen(
        initial: _location,
        title: 'Delivery location',
        hint: 'Move the map so the pin is where the order should go.',
      ),
    ));
    if (p != null && mounted) setState(() => _location = p);
  }

  Future<void> _place(CartShop group) async {
    setState(() => _serverErrors = const {});
    if (!(_form.currentState?.validate() ?? false)) return;
    final delivery = group.shop.delivery;
    if (_fulfilment == Fulfilment.delivery && delivery.radiusKm != null && _location == null) {
      showSnack(context, 'Pick the delivery location on the map.');
      return;
    }
    setState(() => _placing = true);
    final api = context.read<OrderApi>();
    final cart = context.read<CartController>();
    final orders = context.read<OrdersController>();
    try {
      final input = CheckoutInput(
        shopId: group.shop.id,
        lines: [for (final l in group.lines) CheckoutLine(l.product.id, l.quantity)],
        fulfilment: _fulfilment,
        payMethod: _pay,
        contactPhone: _phone.text.trim(),
        deliveryAddress: _address.text.trim(),
        deliveryLocation: _location,
        note: _note.text,
      );
      var order = await api.place(input, requestId: cart.checkoutId(input));
      cart.clearShop(group.shop.id);
      var message = 'Order ${order.code} placed.';
      if (_pay == OrderPayMethod.online && mounted) {
        final choice = await showSandboxPayment(context, order.total);
        if (choice != null) {
          try {
            order = await api.pay(order.id, choice.$1, simulateFailure: !choice.$2);
            message = 'Order ${order.code} placed and paid.';
          } on ApiException catch (e) {
            message = '${e.message} You can pay from the order page.';
          }
        } else {
          message = 'Order ${order.code} placed. Pay from the order page'
              '${order.payment.payBy == null ? '' : ' by ${formatTime(order.payment.payBy!)}'}.';
        }
      }
      orders.load();
      if (!mounted) return;
      showSnack(context, message);
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => OrderDetailsScreen(orderId: order.id, initial: order),
      ));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      final itemProblems = e.fieldErrors.entries.where((x) => x.key.startsWith('items.')).map((x) => x.value);
      showSnack(context, itemProblems.isNotEmpty ? itemProblems.join('\n') : e.message);
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = context.watch<CartController>().shop(widget.shopId);
    if (group == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Checkout')),
        body: const EmptyState(icon: Icons.shopping_cart_outlined, title: 'Nothing to check out'),
      );
    }
    final delivery = group.shop.delivery;
    final fee = _fulfilment == Fulfilment.delivery ? delivery.fee : 0.0;
    final total = group.itemsTotal + fee;
    final shopPoint = group.shop.location;
    final km = _location != null && shopPoint != null ? _location!.distanceTo(shopPoint) : null;
    final tooFar = km != null && delivery.radiusKm != null && km > delivery.radiusKm!;

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.shop.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (group.shop.address != null)
                    Text(group.shop.address!, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  const Divider(height: 20),
                  for (final l in group.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(child: Text('${l.quantity} × ${l.product.name}')),
                          Text(formatBdt(l.total)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text('How do you want it?', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _choice(
              key: const Key('checkout-pickup'),
              selected: _fulfilment == Fulfilment.pickup,
              icon: Icons.storefront_outlined,
              title: 'Pick up at the shop',
              subtitle: 'Free · the shop tells you when it is ready',
              onTap: () => setState(() => _fulfilment = Fulfilment.pickup),
            ),
            _choice(
              key: const Key('checkout-delivery'),
              selected: _fulfilment == Fulfilment.delivery,
              icon: Icons.local_shipping_outlined,
              title: 'Home delivery',
              subtitle: delivery.offered ? deliveryLabel(delivery) : 'This shop does not deliver',
              onTap: delivery.offered ? () => setState(() => _fulfilment = Fulfilment.delivery) : null,
            ),
            if (_fulfilment == Fulfilment.delivery) ...[
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('checkout-address'),
                controller: _address,
                maxLength: 255,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Delivery address',
                  hintText: 'House, road, area',
                  counterText: '',
                  errorText: _serverErrors['delivery_address'],
                ),
                validator: (v) => (v ?? '').trim().length < 5 ? 'Enter the delivery address.' : null,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('checkout-location'),
                onPressed: _pickLocation,
                icon: const Icon(Icons.pin_drop_outlined),
                label: Text(_location == null
                    ? (delivery.radiusKm == null ? 'Pin it on the map (optional)' : 'Pin it on the map')
                    : 'Pinned${km == null ? '' : ' · ${formatDistance(km)} from the shop'}'),
              ),
              if (tooFar || _serverErrors['delivery_location'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tooFar
                        ? 'The shop delivers up to ${delivery.radiusKm!.toStringAsFixed(0)} km away. Choose pickup or another address.'
                        : _serverErrors['delivery_location']!,
                    key: const Key('checkout-too-far'),
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('checkout-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Phone for this order',
                helperText: 'The shop calls this number about the order.',
                errorText: _serverErrors['contact_phone'],
              ),
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'[\s-]'), '').replaceFirst(RegExp(r'^\+?880(?=1)'), '0');
                return RegExp(r'^01[3-9]\d{8}$').hasMatch(digits) ? null : 'Enter an 11-digit mobile number, e.g. 01712345678.';
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('checkout-note'),
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Note for the shop (optional)', counterText: ''),
            ),
            const SizedBox(height: 16),
            Text('Payment', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _choice(
              key: const Key('checkout-pay-cash'),
              selected: _pay == OrderPayMethod.cash,
              icon: Icons.payments_outlined,
              title: 'Cash',
              subtitle: _fulfilment == Fulfilment.delivery ? 'Pay the rider on delivery' : 'Pay at the shop when you pick it up',
              onTap: () => setState(() => _pay = OrderPayMethod.cash),
            ),
            _choice(
              key: const Key('checkout-pay-online'),
              selected: _pay == OrderPayMethod.online,
              icon: Icons.lock_outline,
              title: 'Pay online now',
              subtitle: 'Mobile banking or card · sandbox, no real money',
              onTap: () => setState(() => _pay = OrderPayMethod.online),
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                children: [
                  AmountRow('Items', group.itemsTotal),
                  if (_fulfilment == Fulfilment.delivery) AmountRow('Delivery', fee, free: true),
                  const Divider(height: 16),
                  AmountRow('Total', total, bold: true),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('checkout-place'),
              onPressed: _placing || tooFar ? null : () => _place(group),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: Text(_placing
                  ? 'Placing…'
                  : _pay == OrderPayMethod.online
                      ? 'Place order and pay ${formatBdt(total)}'
                      : 'Place order · ${formatBdt(total)}'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice({
    required Key key,
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: AppCard(
          key: key,
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: selected ? AppColors.primary : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
