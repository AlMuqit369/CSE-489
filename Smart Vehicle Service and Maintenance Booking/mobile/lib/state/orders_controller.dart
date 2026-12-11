import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/order.dart';
import '../services/api_client.dart';
import '../services/order_api.dart';

/// The signed-in customer's or shop owner's orders, by filter, and the count
/// of new orders the shop has not confirmed yet (Home).
class OrdersController extends ChangeNotifier {
  OrdersController(this._api);

  final OrderApi _api;

  OrderFilter _filter = OrderFilter.active;
  List<ShopOrder> _orders = const [];
  int _newCount = 0;
  int _activeCount = 0;
  bool _loading = false;
  bool _loaded = false;
  String? _error;
  int? _userId;

  static bool canOrder(AppUser? user) => user?.role == UserRole.customer || user?.role == UserRole.garageOwner;

  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _filter = OrderFilter.active;
    _orders = const [];
    _newCount = 0;
    _activeCount = 0;
    _loaded = false;
    _error = null;
    if (canOrder(user)) {
      load();
    } else {
      notifyListeners();
    }
  }

  OrderFilter get filter => _filter;
  List<ShopOrder> get orders => _orders;
  int get newCount => _newCount;
  int get activeCount => _activeCount;
  bool get isLoading => _loading;
  bool get hasLoaded => _loaded;
  String? get error => _error;

  void setFilter(OrderFilter f) {
    if (f == _filter) return;
    _filter = f;
    _orders = const [];
    _loaded = false;
    load();
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final list = await _api.list(filter: _filter);
      _orders = list.orders;
      _newCount = list.newCount;
      _activeCount = list.activeCount;
      _loaded = true;
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
