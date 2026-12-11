import 'package:flutter/material.dart';

import '../models/product.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// A product photo from the API, or a placeholder with the category icon.
class ProductImage extends StatelessWidget {
  const ProductImage({super.key, this.photo, this.category, this.iconSize = 40, this.fit = BoxFit.cover});

  final ProductPhoto? photo;
  final ProductCategory? category;
  final double iconSize;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: AppColors.mint,
      child: Center(
        child: Icon(category?.icon ?? Icons.inventory_2_outlined, size: iconSize, color: AppColors.primary),
      ),
    );
    final p = photo;
    if (p == null) return placeholder;
    return Image.network(
      p.fullUrl,
      fit: fit,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (context, child, progress) => progress == null ? child : placeholder,
    );
  }
}

/// "৳3,900  ৳4,200  7% off" (or just the price without a sale).
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.price, this.salePrice, this.large = false, this.showBadge = true});

  final double price;
  final double? salePrice;
  final bool large;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final off = discountPercent(price, salePrice);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 2,
      children: [
        Text(
          formatBdt(off == null ? price : salePrice!),
          style: TextStyle(
            fontSize: large ? 24 : 15,
            fontWeight: FontWeight.w700,
            color: AppColors.primaryDark,
          ),
        ),
        if (off != null) ...[
          Text(
            formatBdt(price),
            style: TextStyle(
              fontSize: large ? 14 : 12,
              color: AppColors.muted,
              decoration: TextDecoration.lineThrough,
            ),
          ),
          if (showBadge) DiscountBadge(off),
        ],
      ],
    );
  }
}

class DiscountBadge extends StatelessWidget {
  const DiscountBadge(this.percent, {super.key});

  final int percent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(6)),
      child: Text(
        '$percent% off',
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// A product in the shop grid: photo, name, price, shop and distance.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, this.onTap, this.showShop = true});

  final Product product;
  final VoidCallback? onTap;
  final bool showShop;

  static const imageHeight = 120.0;

  /// Height of a card in a grid (photo, two lines of name, price, shop, distance).
  static const height = 262.0;

  @override
  Widget build(BuildContext context) {
    final p = product;
    return Card(
      key: Key('product-${p.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: ProductCard.imageHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProductImage(photo: p.cover, category: p.category),
                  if (p.discount case final off?) Positioned(left: 8, top: 8, child: DiscountBadge(off)),
                  if (!p.inStock)
                    Container(
                      color: Colors.white.withValues(alpha: 0.6),
                      alignment: Alignment.center,
                      child: const StatusPill(label: 'Out of stock', color: Color(0xFFC0392B)),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, height: 1.2),
                  ),
                  const SizedBox(height: 4),
                  PriceTag(price: p.price, salePrice: p.salePrice, showBadge: false),
                  if (showShop) ...[
                    const SizedBox(height: 4),
                    Text(
                      p.shop.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                  if (p.shop.distanceLabel case final d?)
                    Row(
                      key: Key('product-distance-${p.id}'),
                      children: [
                        const Icon(Icons.near_me, size: 12, color: AppColors.primary),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            d,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
