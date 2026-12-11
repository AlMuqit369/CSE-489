import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/garage.dart';
import '../../models/geo.dart';
import '../../models/product.dart';
import '../../models/review.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../services/links.dart';
import '../../services/product_api.dart';
import '../../state/auth_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
import '../../widgets/shop_map.dart';
import '../bookings/book_service_screen.dart';
import '../reviews/garage_reviews_screen.dart';
import '../reviews/review_widgets.dart';
import '../chat/chat_screen.dart';
import '../shop/product_details_screen.dart';
import '../shop/shop_screen.dart';

/// Public garage profile: contact details, hours, the service menu and reviews.
class GarageDetailsScreen extends StatefulWidget {
  const GarageDetailsScreen({super.key, required this.garageId, this.initial, this.near});

  final int garageId;

  /// The customer's position, to show how far the garage is.
  final GeoPoint? near;

  /// Shown immediately while the full details load.
  final Garage? initial;

  @override
  State<GarageDetailsScreen> createState() => _GarageDetailsScreenState();
}

class _GarageDetailsScreenState extends State<GarageDetailsScreen> {
  late Garage? _garage = widget.initial;
  String? _error;

  /// The latest few reviews; null while loading or if they failed to load.
  ReviewPage? _reviews;

  /// What the shop sells; empty while loading or if it has none.
  List<Product> _products = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = context.read<GarageApi>();
    try {
      final g = await api.details(widget.garageId, near: widget.near);
      if (mounted) setState(() => _garage = g.distanceKm == null ? g.withDistance(_garage?.distanceKm) : g);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    try {
      final page = await api.reviews(widget.garageId, limit: 3);
      if (mounted) setState(() => _reviews = page);
    } on ApiException {
      // The profile still works without its reviews.
    }
    if (!mounted) return;
    try {
      final products = await context.read<ProductApi>().search(garageId: widget.garageId, near: widget.near);
      if (mounted) setState(() => _products = products);
    } on ApiException {
      // Products are optional here too.
    }
  }

  void _allProducts(Garage g) => Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ShopScreen(garageId: g.id, garageName: g.name, near: widget.near),
  ));

  /// A row of the shop's products (shown only when it sells some).
  List<Widget> _productsSection(Garage g) {
    if (_products.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      Row(
        children: [
          Expanded(child: Text('Products', style: Theme.of(context).textTheme.titleMedium)),
          TextButton(
            key: const Key('garage-all-products'),
            onPressed: () => _allProducts(g),
            child: Text('See all ${_products.length}'),
          ),
        ],
      ),
      SizedBox(
        height: ProductCard.height - 20,
        child: ListView.separated(
          key: const Key('garage-products'),
          scrollDirection: Axis.horizontal,
          itemCount: _products.length.clamp(0, 8),
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) => SizedBox(
            width: 160,
            child: ProductCard(
              product: _products[i],
              showShop: false,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ProductDetailsScreen(productId: _products[i].id, initial: _products[i], near: widget.near),
              )),
            ),
          ),
        ),
      ),
    ];
  }

  void _allReviews(Garage g) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => GarageReviewsScreen(garageId: g.id, garageName: g.name)),
  );

  Future<void> _launch(Uri uri, String what) async {
    final opened = await context.read<Links>().open(uri);
    if (!opened && mounted) showSnack(context, 'Could not open $what on this device.');
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    showSnack(context, '$label copied: $value');
  }

  @override
  Widget build(BuildContext context) {
    final g = _garage;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Garage details')),
      body: g == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : EmptyState(icon: Icons.error_outline, title: 'Could not load garage', message: _error),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  _header(context, g),
                  const SizedBox(height: 16),
                  _actions(g),
                  if (context.read<AuthController>().user?.role == UserRole.customer) ...[
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      key: const Key('garage-message'),
                      onPressed: () => openShopChat(context, garageId: g.id),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                      icon: const Icon(Icons.forum_outlined),
                      label: const Text('Message the shop'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _contact(g),
                  if (g.location != null) ...[
                    const SizedBox(height: 12),
                    _mapCard(g),
                  ],
                  const SizedBox(height: 24),
                  Text('Services', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (g.services.isEmpty)
                    const AppCard(
                      child: Text(
                        'This garage has not listed any services yet.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    )
                  else
                    for (final s in g.services) ...[
                      _ServiceTile(service: s, onTap: () => _book(g, s.serviceId)),
                      const SizedBox(height: 8),
                    ],
                  ..._productsSection(g),
                  ..._reviewsSection(g),
                ],
              ),
            ),
      bottomNavigationBar: g == null || g.services.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton.icon(
                key: const Key('garage-book'),
                onPressed: () => _book(g, null),
                icon: const Icon(Icons.event_available),
                label: const Text('Book a service'),
              ),
            ),
    );
  }

  void _book(Garage g, int? serviceId) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BookServiceScreen(garage: g, initialServiceId: serviceId),
    ));
  }

  Widget _header(BuildContext context, Garage g) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            g.name,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Icon(
                g.isVerified ? Icons.verified : Icons.hourglass_top,
                color: g.isVerified ? Colors.white : AppColors.accent,
                size: 16,
              ),
              Text(
                g.isVerified ? 'Verified garage' : g.status.label,
                style: const TextStyle(color: Colors.white70),
              ),
              if (g.area != null) Text('·  ${g.area}', style: const TextStyle(color: Colors.white70)),
              if (g.distanceLabel != null)
                Text('·  ${g.distanceLabel}', key: const Key('garage-details-distance'),
                    style: const TextStyle(color: Colors.white70)),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: g.hasReviews ? () => _allReviews(g) : null,
            child: RatingBadge(average: g.averageRating, count: g.reviewCount, onDark: true),
          ),
          if (g.description != null && g.description!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(g.description!, style: const TextStyle(color: Colors.white)),
          ],
        ],
      ),
    );
  }

  List<Widget> _reviewsSection(Garage g) {
    final page = _reviews;
    if (page == null) return const [];
    return [
      const SizedBox(height: 24),
      Row(
        children: [
          Expanded(child: Text('Reviews', style: Theme.of(context).textTheme.titleMedium)),
          if (page.summary.count > page.reviews.length)
            TextButton(
              key: const Key('garage-all-reviews'),
              onPressed: () => _allReviews(g),
              child: Text('See all ${page.summary.count}'),
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (page.summary.count == 0)
        const AppCard(
          child: Text(
            'No reviews yet. Customers can rate the garage after their vehicle is delivered.',
            style: TextStyle(color: AppColors.muted),
          ),
        )
      else ...[
        ReviewSummaryCard(summary: page.summary),
        for (final r in page.reviews) ...[
          const SizedBox(height: 10),
          ReviewTile(review: r),
        ],
      ],
    ];
  }

  /// Call, WhatsApp and directions in one row.
  Widget _actions(Garage g) {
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
    return Row(
      children: [
        button(const Key('garage-call'), Icons.call_outlined, 'Call',
            () => _launch(Links.call(g.businessPhone), 'the phone app')),
        if (g.whatsappNumber != null) ...[
          const SizedBox(width: 8),
          button(const Key('garage-whatsapp'), Icons.chat_outlined, 'WhatsApp', () => _launch(
              Links.whatsApp(g.whatsappNumber!, text: 'Hello ${g.name}, I found you on Smart Vehicle Service.'),
              'WhatsApp')),
        ],
        if (g.location != null) ...[
          const SizedBox(width: 8),
          button(const Key('garage-directions'), Icons.directions_outlined, 'Directions',
              () => _launch(Links.directions(g.location!), 'the map app')),
        ],
      ],
    );
  }

  Widget _mapCard(Garage g) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 180,
        child: ShopMap(
          key: const Key('garage-details-map'),
          center: g.location!,
          zoom: 15,
          fitPins: true,
          pins: [
            if (widget.near != null) MapPin(point: widget.near!, icon: Icons.person_pin_circle, color: AppColors.accent),
            MapPin(point: g.location!, icon: Icons.location_on, color: AppColors.error),
          ],
        ),
      ),
    );
  }

  Widget _contact(Garage g) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.place_outlined, color: AppColors.primary),
            title: Text(g.address),
            subtitle: g.area == null ? null : Text(g.area!),
          ),
          if (g.openingHoursLabel != null)
            ListTile(
              leading: const Icon(Icons.schedule, color: AppColors.primary),
              title: Text('Open ${g.openingHoursLabel}'),
            ),
          ListTile(
            leading: const Icon(Icons.call_outlined, color: AppColors.primary),
            title: Text(g.businessPhone),
            subtitle: const Text('Business phone'),
            trailing: IconButton(
              tooltip: 'Copy number',
              icon: const Icon(Icons.copy, size: 20),
              onPressed: () => _copy('Phone', g.businessPhone),
            ),
          ),
          if (g.whatsappNumber != null)
            ListTile(
              leading: const Icon(Icons.chat_outlined, color: AppColors.primary),
              title: Text(g.whatsappNumber!),
              subtitle: const Text('WhatsApp'),
              trailing: IconButton(
                tooltip: 'Copy WhatsApp number',
                icon: const Icon(Icons.copy, size: 20),
                onPressed: () => _copy('WhatsApp', g.whatsappNumber!),
              ),
            ),
          if (g.email != null)
            ListTile(
              leading: const Icon(Icons.mail_outline, color: AppColors.primary),
              title: Text(g.email!),
              subtitle: const Text('Email'),
            ),
        ],
      ),
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.service, this.onTap});

  final OfferedService service;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          const Icon(Icons.build_outlined, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(service.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (service.estimatedMinutes != null)
                  Text(
                    'About ${service.estimatedMinutes} min',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          Text(
            '${formatBdt(service.startingPrice)}+',
            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
          ),
        ],
      ),
    );
  }
}
