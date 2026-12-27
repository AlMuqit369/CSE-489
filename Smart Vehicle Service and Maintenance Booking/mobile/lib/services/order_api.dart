import '../models/order.dart';
import 'api_client.dart';

/// Shop orders (/api/orders). Tests swap in a fake implementation.
abstract class OrderApi {
  /// Customers: their orders. Shop owners: orders for all their branches.
  Future<OrderList> list({OrderFilter? filter});
  Future<ShopOrder> get(int id);

  /// Sending the same [requestId] again returns the order already placed.
  Future<ShopOrder> place(CheckoutInput input, {required String requestId});

  /// Shop: next step or cancel (with [reason]); customer: cancel while placed.
  Future<ShopOrder> setStatus(int id, OrderStatus status, {String? reason});

  /// Shop: the customer paid in cash.
  Future<ShopOrder> cashReceived(int id);

  /// Customer: pays the full total through the SANDBOX gateway (no real
  /// money). With [simulateFailure] the gateway declines (an ApiException).
  Future<ShopOrder> pay(int id, OnlinePayVia via, {bool simulateFailure = false});
}

class HttpOrderApi implements OrderApi {
  HttpOrderApi(this._client);

  final ApiClient _client;

  ShopOrder _order(Map<String, dynamic> data) => ShopOrder.fromJson(data['order'] as Map<String, dynamic>);

  @override
  Future<OrderList> list({OrderFilter? filter}) async {
    final data = await _client.get('/orders', query: {'status': filter?.apiValue ?? ''});
    final counts = data['counts'] as Map<String, dynamic>? ?? const {};
    return OrderList(
      orders: (data['orders'] as List? ?? const []).map((o) => ShopOrder.fromJson(o as Map<String, dynamic>)).toList(),
      newCount: (counts['new'] as num?)?.toInt() ?? 0,
      activeCount: (counts['active'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<ShopOrder> get(int id) async => _order(await _client.get('/orders/$id'));

  @override
  Future<ShopOrder> place(CheckoutInput input, {required String requestId}) async =>
      _order(await _client.post('/orders', input.toJson(requestId: requestId)));

  @override
  Future<ShopOrder> setStatus(int id, OrderStatus status, {String? reason}) async =>
      _order(await _client.post('/orders/$id/status', {'status': status.apiValue, 'reason': ?reason}));

  @override
  Future<ShopOrder> cashReceived(int id) async => _order(await _client.post('/orders/$id/cash-received', const {}));

  @override
  Future<ShopOrder> pay(int id, OnlinePayVia via, {bool simulateFailure = false}) async => _order(
    await _client.post('/orders/$id/pay', {
      'method': via.apiValue,
      'simulate': simulateFailure ? 'failure' : 'success',
    }),
  );
}
