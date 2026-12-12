import '../models/geo.dart';
import '../models/order.dart' show OnlinePayVia;
import '../models/roadside.dart';
import 'api_client.dart';

/// Roadside help (/api/roadside). Tests swap in a fake implementation.
abstract class RoadsideApi {
  /// Shops that can come to [at], nearest first.
  Future<List<RoadsideHelper>> nearby(GeoPoint at);

  /// Customers: their requests. Shop owners: open requests near their
  /// branches and the jobs they took. [done]: finished and cancelled ones.
  Future<RoadsideList> list({bool done = false});
  Future<RoadsideRequest> get(int id);
  Future<RoadsideRequest> create(RoadsideInput input);

  /// Shop: takes an open request with branch [garageId] (nearest if null).
  Future<RoadsideRequest> accept(int id, {int? garageId, required int etaMinutes});
  Future<void> decline(int id);

  /// Shop: next step; completing needs [amount]. Customer: cancel.
  Future<RoadsideRequest> setStatus(int id, RoadsideStatus status,
      {String? reason, double? amount, String? workNote, bool cashReceived = false});

  /// Shop: cannot come after all; the request is open for other shops again.
  Future<void> release(int id, String reason);
  Future<RoadsideRequest> cashReceived(int id);

  /// Customer: pays through the SANDBOX gateway (no real money).
  Future<RoadsideRequest> pay(int id, OnlinePayVia via, {bool simulateFailure = false});
}

class HttpRoadsideApi implements RoadsideApi {
  HttpRoadsideApi(this._client);

  final ApiClient _client;

  RoadsideRequest _request(Map<String, dynamic> data) =>
      RoadsideRequest.fromJson(data['request'] as Map<String, dynamic>);

  @override
  Future<List<RoadsideHelper>> nearby(GeoPoint at) async {
    final data = await _client.get('/roadside/nearby', query: {'lat': '${at.latitude}', 'lng': '${at.longitude}'});
    return (data['shops'] as List? ?? const []).map((s) => RoadsideHelper.fromJson(s as Map<String, dynamic>)).toList();
  }

  @override
  Future<RoadsideList> list({bool done = false}) async {
    final data = await _client.get('/roadside', query: {'status': done ? 'done' : 'active'});
    final counts = data['counts'] as Map<String, dynamic>? ?? const {};
    return RoadsideList(
      requests: (data['requests'] as List? ?? const [])
          .map((r) => RoadsideRequest.fromJson(r as Map<String, dynamic>))
          .toList(),
      openCount: (counts['open'] as num?)?.toInt() ?? 0,
      activeCount: (counts['active'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<RoadsideRequest> get(int id) async => _request(await _client.get('/roadside/$id'));

  @override
  Future<RoadsideRequest> create(RoadsideInput input) async => _request(await _client.post('/roadside', input.toJson()));

  @override
  Future<RoadsideRequest> accept(int id, {int? garageId, required int etaMinutes}) async =>
      _request(await _client.post('/roadside/$id/accept', {'garage_id': ?garageId, 'eta_minutes': etaMinutes}));

  @override
  Future<void> decline(int id) async => _client.post('/roadside/$id/decline', const {});

  @override
  Future<RoadsideRequest> setStatus(int id, RoadsideStatus status,
          {String? reason, double? amount, String? workNote, bool cashReceived = false}) async =>
      _request(await _client.post('/roadside/$id/status', {
        'status': status.apiValue,
        'reason': ?reason,
        'amount': ?amount,
        'work_note': ?workNote,
        if (cashReceived) 'cash_received': true,
      }));

  @override
  Future<void> release(int id, String reason) async =>
      _client.post('/roadside/$id/status', {'status': 'open', 'reason': reason});

  @override
  Future<RoadsideRequest> cashReceived(int id) async => _request(await _client.post('/roadside/$id/cash-received', const {}));

  @override
  Future<RoadsideRequest> pay(int id, OnlinePayVia via, {bool simulateFailure = false}) async => _request(
    await _client.post('/roadside/$id/pay', {
      'method': via.apiValue,
      'simulate': simulateFailure ? 'failure' : 'success',
    }),
  );
}
