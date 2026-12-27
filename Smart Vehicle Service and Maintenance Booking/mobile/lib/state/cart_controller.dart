import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/order.dart';
import '../models/product.dart';

/// A product in the cart and how many.
class CartLine {
  const CartLine(this.product, this.quantity);

  final Product product;
  final int quantity;

  double get total => product.finalPrice * quantity;
}

/// Products in the cart from one shop: they are checked out together.
class CartShop {
  const CartShop(this.shop, this.lines);

  final ProductShop shop;
  final List<CartLine> lines;

  double get itemsTotal => lines.fold(0, (sum, l) => sum + l.total);
  int get units => lines.fold(0, (sum, l) => sum + l.quantity);
}

/// The customer's cart, kept on the phone while they shop (cleared on
/// sign-out). Orders are placed shop by shop.
class CartController extends ChangeNotifier {
  static const maxQuantity = 99;

  final Map<int, CartLine> _lines = {}; // by product id, in the order added
  int? _userId;

  /// Per shop: the last checkout sent and its request id.
  final Map<int, (String, String)> _checkouts = {};

  /// The id to send with [input]. It stays the same while the checkout does, so
  /// if the answer never arrives and the customer tries again (even after
  /// leaving the page), the server does not place the order twice.
  String checkoutId(CheckoutInput input) {
    final content = jsonEncode(input.toJson());
    final last = _checkouts[input.shopId];
    if (last != null && last.$1 == content) return last.$2;
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    _checkouts[input.shopId] = (content, id);
    return id;
  }

  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _checkouts.clear();
    if (_lines.isNotEmpty) {
      _lines.clear();
      notifyListeners();
    }
  }

  bool get isEmpty => _lines.isEmpty;

  /// Units in the cart (for the badge).
  int get count => _lines.values.fold(0, (sum, l) => sum + l.quantity);

  int quantityOf(int productId) => _lines[productId]?.quantity ?? 0;

  /// The most of [p] a customer can put in the cart: what is left when only a few are.
  static int limitFor(Product p) {
    final few = p.fewLeft;
    return few == null ? maxQuantity : few.floor().clamp(0, maxQuantity);
  }

  /// Grouped by shop, in the order shops were first added.
  List<CartShop> get shops {
    final grouped = <int, List<CartLine>>{};
    for (final l in _lines.values) {
      grouped.putIfAbsent(l.product.shop.id, () => []).add(l);
    }
    return [for (final lines in grouped.values) CartShop(lines.first.product.shop, lines)];
  }

  CartShop? shop(int shopId) => shops.where((s) => s.shop.id == shopId).firstOrNull;

  /// Adds [quantity] more of [p]; returns false when that is more than can be bought.
  bool add(Product p, {int quantity = 1}) {
    if (!p.inStock) return false;
    final next = quantityOf(p.id) + quantity;
    if (next > limitFor(p)) return false;
    _lines[p.id] = CartLine(p, next);
    notifyListeners();
    return true;
  }

  void setQuantity(int productId, int quantity) {
    final line = _lines[productId];
    if (line == null) return;
    if (quantity <= 0) {
      _lines.remove(productId);
    } else {
      _lines[productId] = CartLine(line.product, quantity.clamp(1, limitFor(line.product)));
    }
    notifyListeners();
  }

  void remove(int productId) => setQuantity(productId, 0);

  /// After an order with the shop is placed.
  void clearShop(int shopId) {
    _lines.removeWhere((_, l) => l.product.shop.id == shopId);
    _checkouts.remove(shopId); // buying the same things again is a new order
    notifyListeners();
  }
}
