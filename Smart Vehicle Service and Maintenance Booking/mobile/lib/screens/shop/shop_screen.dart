import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/geo.dart';
import '../../models/product.dart';
import '../../services/api_client.dart';
import '../../services/product_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
import '../location_picker_screen.dart';
import '../orders/order_widgets.dart';
import 'product_details_screen.dart';
import '../../widgets/glass.dart';

/// Customer tab: parts and accessories that verified shops sell. Search,
/// filter by category or "on sale", sort, and with "Near me" see how far each
/// shop is, nearest first. With [garageId] it shows one shop's products.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, this.garageId, this.garageName, this.near});

  final int? garageId;
  final String? garageName;

  /// A position the customer already chose (e.g. on the garage page).
  final GeoPoint? near;

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  final _search = TextEditingController();
  Timer? _debounce;

  ProductCategory? _category;
  bool _onSale = false;
  ProductSort? _sort;
  late GeoPoint? _here = widget.near;
  bool _hereFromGps = false;
  bool _locating = false;

  List<Product> _products = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  bool get _oneShop => widget.garageId != null;

  /// The order the list is in (the API's default when none was chosen).
  ProductSort get _effectiveSort => _sort ?? (_here != null ? ProductSort.nearest : ProductSort.newest);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final products = await context.read<ProductApi>().search(
        query: _search.text,
        category: _category,
        garageId: widget.garageId,
        near: _here,
        onSale: _onSale,
        sort: _sort,
      );
      if (!mounted || id != _requestId) return;
      setState(() => _products = products);
    } on ApiException catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  Future<void> _nearMe() async {
    setState(() => _locating = true);
    try {
      final found = await askMyLocation(context, initial: _here, onGpsFailed: () => setState(() => _locating = false));
      if (found == null || !mounted) return;
      setState(() {
        _here = found.$1;
        _hereFromGps = found.$2;
        if (_sort == ProductSort.newest) _sort = null;
      });
      _load();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _clearLocation() {
    setState(() {
      _here = null;
      if (_sort == ProductSort.nearest) _sort = null;
    });
    _load();
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  void _open(Product p) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductDetailsScreen(productId: p.id, initial: p, near: _here),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_oneShop ? 'Products at ${widget.garageName ?? 'this shop'}' : 'Shop'),
        actions: const [CartButton()],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _filters()),
            ..._results(),
          ],
        ),
      ),
    );
  }

  Widget _filters() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: TextField(
            key: const Key('shop-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: _oneShop ? 'Search this shop' : 'Search parts, oil, accessories…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _load();
                      },
                    ),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              _categoryChip(null),
              for (final c in ProductCategory.values) _categoryChip(c),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
          child: Row(
            children: [
              if (!_oneShop) ...[
                _here == null
                      ? OutlinedButton.icon(
                          key: const Key('shop-near-me'),
                          onPressed: _locating ? null : _nearMe,
                          icon: _locating
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.near_me_outlined, size: 18),
                          label: const Text('Near me'),
                        )
                      : InputChip(
                          key: const Key('shop-near-chip'),
                          avatar: const Icon(Icons.near_me, size: 16),
                          label: Text(_hereFromGps ? 'Near me' : 'Near picked place'),
                          onPressed: _locating ? null : _nearMe,
                          onDeleted: _clearLocation,
                          deleteButtonTooltipMessage: 'Stop sorting by distance',
                        ),
                const SizedBox(width: 8),
              ],
              FilterChip(
                key: const Key('shop-on-sale'),
                label: const Text('On sale'),
                selected: _onSale,
                onSelected: (v) {
                  setState(() => _onSale = v);
                  _load();
                },
              ),
              const Spacer(),
              PopupMenuButton<ProductSort>(
                key: const Key('shop-sort'),
                tooltip: 'Sort: ${_effectiveSort.label}',
                icon: const Icon(Icons.sort, color: AppColors.primary),
                initialValue: _effectiveSort,
                onSelected: (s) {
                  setState(() => _sort = s);
                  _load();
                },
                itemBuilder: (_) => [
                  for (final s in ProductSort.values)
                    if (s != ProductSort.nearest || _here != null)
                      PopupMenuItem(value: s, key: Key('shop-sort-${s.apiValue}'), child: Text(s.label)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _categoryChip(ProductCategory? c) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: Key('shop-cat-${c?.apiValue ?? 'all'}'),
        label: Text(c?.label ?? 'All'),
        showCheckmark: false,
        selected: _category == c,
        onSelected: (_) {
          setState(() => _category = c);
          _load();
        },
      ),
    );
  }

  List<Widget> _results() {
    if (_loading && _products.isEmpty) {
      return const [SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))];
    }
    if (_error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            children: [
              EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the shop', message: _error),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      ];
    }
    if (_products.isEmpty) {
      final filtered = _search.text.isNotEmpty || _category != null || _onSale;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.storefront_outlined,
            title: filtered ? 'Nothing matches' : 'No products yet',
            message: filtered
                ? 'Try another category or search.'
                : _oneShop
                    ? 'This shop has not listed any products yet.'
                    : 'Shops have not listed any parts yet. Check back soon.',
          ),
        ),
      ];
    }
    final n = _products.length;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        sliver: SliverToBoxAdapter(
          child: Text(
            '$n ${n == 1 ? 'product' : 'products'} · ${_effectiveSort.label}',
            key: const Key('shop-count'),
            style: const TextStyle(color: AppColors.muted),
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + bottomInset(context)),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 240,
            mainAxisExtent: ProductCard.height,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) => ProductCard(product: _products[i], showShop: !_oneShop, onTap: () => _open(_products[i])),
            childCount: n,
          ),
        ),
      ),
    ];
  }
}
