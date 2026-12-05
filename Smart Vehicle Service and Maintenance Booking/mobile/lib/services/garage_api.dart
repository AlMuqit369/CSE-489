import '../models/garage.dart';
import 'api_client.dart';

/// Garage endpoints for owners and customers. Tests swap in a fake.
abstract class GarageApi {
  // Shared
  Future<List<ServiceCategory>> serviceCatalogue();

  // Garage owner
  Future<Garage?> myGarage();
  Future<Garage> saveMyGarage(GarageProfileInput input);
  Future<Garage> saveMyServices(List<OfferedService> services);

  // Customer
  Future<List<Garage>> search({String query = '', int? serviceId});
  Future<Garage> details(int id);
}

class HttpGarageApi implements GarageApi {
  HttpGarageApi(this._client);

  final ApiClient _client;

  Garage _garage(Map<String, dynamic> data) =>
      Garage.fromJson(data['garage'] as Map<String, dynamic>);

  @override
  Future<List<ServiceCategory>> serviceCatalogue() async {
    final data = await _client.get('/services');
    return (data['services'] as List)
        .map((s) => ServiceCategory.fromJson(s as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Garage?> myGarage() async {
    final data = await _client.get('/garages/mine');
    return data['garage'] == null ? null : _garage(data);
  }

  @override
  Future<Garage> saveMyGarage(GarageProfileInput input) async =>
      _garage(await _client.put('/garages/mine', input.toJson()));

  @override
  Future<Garage> saveMyServices(List<OfferedService> services) async => _garage(
        await _client.put('/garages/mine/services', {
          'services': services.map((s) => s.toJson()).toList(),
        }),
      );

  @override
  Future<List<Garage>> search({String query = '', int? serviceId}) async {
    final data = await _client.get('/garages', query: {
      'search': query.trim(),
      'service_id': serviceId?.toString() ?? '',
    });
    return (data['garages'] as List)
        .map((g) => Garage.fromJson(g as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Garage> details(int id) async => _garage(await _client.get('/garages/$id'));
}
