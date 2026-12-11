import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/geo.dart';
import '../../models/product.dart';
import '../../services/api_client.dart';
import '../../services/links.dart';
import '../../services/product_api.dart';
import '../../state/cart_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
import '../chat/chat_screen.dart';
import '../garages/garage_details_screen.dart';
import '../orders/cart_screen.dart';
import '../orders/order_widgets.dart';

/// A product in the shop: photos, price and discount, stock, description and
/// the shop selling it, with WhatsApp, call and directions to contact it.
class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({super.key, required this.productId, this.initial, this.near});

  final int productId;

  /// Shown immediately while the details load.
  final Product? initial;

  /// The customer's position, to show how far the shop is.
  final GeoPoint? near;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  late Product? _product = widget.initial;
  String? _error;
  int _photo = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await context.read<ProductApi>().details(widget.productId, near: widget.near);
      if (mounted) setState(() => _product = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _launch(Uri uri, String what) async {
    final opened = await context.read<Links>().open(uri);
    if (!opened && mounted) showSnack(context, 'Could not open $what on this device.');
  }

  @override
  Widget build(BuildContext context) {
    final p = _product;
    if (p == null) {
      return Scaffold(
        appBar: AppBar(backgroundColor: AppColors.mint),
        body: _error == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(icon: Icons.remove_shopping_cart_outlined, title: 'Product not available', message: _error),
      );
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Product'), actions: const [CartButton()]),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            _gallery(p),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (p.category != null)
                    Row(
                      children: [
                        Icon(p.category!.icon, size: 16, color: AppColors.muted),
                        const SizedBox(width: 4),
                        Text(p.category!.label, style: const TextStyle(color: AppColors.muted)),
                      ],
                    ),
                  const SizedBox(height: 4),
                  Text(p.name, key: const Key('product-name'), style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  PriceTag(key: const Key('product-price'), price: p.price, salePrice: p.salePrice, large: true),
                  Text('per ${p.unit}', style: const TextStyle(color: AppColors.muted)),
                  const SizedBox(height: 8),
                  StatusPill(
                    key: const Key('product-stock'),
                    label: p.stockLabel,
                    color: !p.inStock
                        ? AppColors.error
                        : p.fewLeft != null
                            ? AppColors.accent
                            : AppColors.primary,
                    icon: p.inStock ? Icons.check_circle_outline : Icons.remove_shopping_cart_outlined,
                  ),
                  if ((p.description ?? '').isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(p.description!, key: const Key('product-description'), style: const TextStyle(height: 1.4)),
                  ],
                  const SizedBox(height: 20),
                  Text('Sold by', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  _shopCard(p),
                  const SizedBox(height: 12),
                  _addToCart(p),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    key: const Key('product-message'),
                    onPressed: () => openShopChat(context, garageId: p.shop.id, product: p),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.forum_outlined),
                    label: const Text('Message the shop'),
                  ),
                  const SizedBox(height: 8),
                  _actions(p),
                  const SizedBox(height: 8),
                  const Text(
                    'Ask the shop here, on WhatsApp or by phone to check the part fits your car.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addToCart(Product p) {
    final cart = context.watch<CartController>();
    final inCart = cart.quantityOf(p.id);
    final full = inCart >= CartController.limitFor(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const Key('product-add-to-cart'),
          onPressed: !p.inStock || full
              ? null
              : () {
                  cart.add(p);
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(
                      persist: false, // a snack bar with an action would otherwise stay until dismissed
                      content: Text('${p.name} added to your cart.'),
                      action: SnackBarAction(
                        label: 'View cart',
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CartScreen())),
                      ),
                    ));
                },
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.add_shopping_cart),
          label: Text(!p.inStock
              ? 'Out of stock'
              : full
                  ? 'All ${CartController.limitFor(p)} left are in your cart'
                  : inCart > 0
                      ? 'Add another ($inCart in cart)'
                      : 'Add to cart · ${formatBdt(p.finalPrice)}'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            deliveryLabel(p.shop.delivery),
            key: const Key('product-delivery'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
      ],
    );
  }

  Widget _gallery(Product p) {
    if (p.photos.length < 2) {
      return SizedBox(height: 260, child: ProductImage(photo: p.cover, category: p.category, iconSize: 72));
    }
    return SizedBox(
      height: 260,
      child: Stack(
        children: [
          PageView(
            key: const Key('product-photos'),
            // Let a mouse swipe the photos too (on the web).
            scrollBehavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad},
            ),
            onPageChanged: (i) => setState(() => _photo = i),
            children: [for (final ph in p.photos) ProductImage(photo: ph, category: p.category, iconSize: 72)],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < p.photos.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _photo ? 18 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _photo ? AppColors.primary : Colors.white.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _shopCard(Product p) {
    final s = p.shop;
    return AppCard(
      key: const Key('product-shop'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => GarageDetailsScreen(garageId: s.id, near: widget.near),
      )),
      child: Row(
        children: [
          const CircleAvatar(
            backgroundColor: AppColors.mint,
            child: Icon(Icons.storefront_outlined, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  [
                    ?s.area,
                    s.reviewCount == 0 ? 'New' : '★ ${s.rating.toStringAsFixed(1)} (${s.reviewCount})',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                if (s.distanceLabel case final d?)
                  Text(
                    d,
                    key: const Key('product-shop-distance'),
                    style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.muted),
        ],
      ),
    );
  }

  Widget _actions(Product p) {
    final s = p.shop;
    Widget button(Key key, IconData icon, String label, VoidCallback onPressed) => Expanded(
      child: OutlinedButton(
        key: key,
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [Icon(icon), const SizedBox(height: 4), Text(label, style: const TextStyle(fontSize: 12))],
        ),
      ),
    );
    final message = 'Hello ${s.name}, is "${p.name}" (${formatBdt(p.finalPrice)}) available? '
        'I saw it on Smart Vehicle Service.';
    return Row(
      children: [
        if (s.whatsApp != null) ...[
          button(const Key('product-whatsapp'), Icons.chat_outlined, 'WhatsApp',
              () => _launch(Links.whatsApp(s.whatsApp!, text: message), 'WhatsApp')),
          const SizedBox(width: 8),
        ],
        if (s.phone != null)
          button(const Key('product-call'), Icons.call_outlined, 'Call', () => _launch(Links.call(s.phone!), 'the phone app')),
        if (s.location != null) ...[
          const SizedBox(width: 8),
          button(const Key('product-directions'), Icons.directions_outlined, 'Directions',
              () => _launch(Links.directions(s.location!), 'the map app')),
        ],
      ],
    );
  }
}
