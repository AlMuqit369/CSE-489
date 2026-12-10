import '../models/inventory.dart';
import 'api_client.dart';

/// Spare-parts inventory (/api/inventory). Tests swap in a fake implementation.
abstract class InventoryApi {
  Future<InventoryList> list({String search = '', PartFilter filter = PartFilter.all});
  Future<InventorySummary> summary();

  /// The part and its newest stock movements.
  Future<(Part, List<StockMovement>)> part(int id);
  Future<Part> create(PartInput input);
  Future<Part> update(int id, PartInput input);

  /// Hides the part from the list; its history is kept.
  Future<void> archive(int id);
  Future<(Part, List<StockMovement>)> move(int id, MovementInput input);
}

class HttpInventoryApi implements InventoryApi {
  HttpInventoryApi(this._client);

  final ApiClient _client;

  (Part, List<StockMovement>) _withMovements(Map<String, dynamic> data) => (
    Part.fromJson(data['part'] as Map<String, dynamic>),
    (data['movements'] as List? ?? const []).map((m) => StockMovement.fromJson(m as Map<String, dynamic>)).toList(),
  );

  Part _part(Map<String, dynamic> data) => Part.fromJson(data['part'] as Map<String, dynamic>);

  @override
  Future<InventoryList> list({String search = '', PartFilter filter = PartFilter.all}) async =>
      InventoryList.fromJson(await _client.get('/inventory', query: {'search': search.trim(), 'filter': filter.apiValue}));

  @override
  Future<InventorySummary> summary() async =>
      InventorySummary.fromJson((await _client.get('/inventory/summary'))['summary'] as Map<String, dynamic>);

  @override
  Future<(Part, List<StockMovement>)> part(int id) async => _withMovements(await _client.get('/inventory/$id'));

  @override
  Future<Part> create(PartInput input) async => _part(await _client.post('/inventory', input.toJson()));

  @override
  Future<Part> update(int id, PartInput input) async => _part(await _client.put('/inventory/$id', input.toJson()));

  @override
  Future<void> archive(int id) => _client.delete('/inventory/$id');

  @override
  Future<(Part, List<StockMovement>)> move(int id, MovementInput input) async =>
      _withMovements(await _client.post('/inventory/$id/movements', input.toJson()));
}
