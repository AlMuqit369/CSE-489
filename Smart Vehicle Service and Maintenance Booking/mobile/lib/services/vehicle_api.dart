import '../models/vehicle.dart';
import 'api_client.dart';

/// My Vehicles endpoints. Tests swap in a fake implementation.
abstract class VehicleApi {
  Future<List<Vehicle>> list();
  Future<Vehicle> create(VehicleInput input);
  Future<Vehicle> update(int id, VehicleInput input);
  Future<void> delete(int id);
}

class HttpVehicleApi implements VehicleApi {
  HttpVehicleApi(this._client);

  final ApiClient _client;

  @override
  Future<List<Vehicle>> list() async {
    final data = await _client.get('/vehicles');
    return (data['vehicles'] as List)
        .map((v) => Vehicle.fromJson(v as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Vehicle> create(VehicleInput input) async {
    final data = await _client.post('/vehicles', input.toJson());
    return Vehicle.fromJson(data['vehicle'] as Map<String, dynamic>);
  }

  @override
  Future<Vehicle> update(int id, VehicleInput input) async {
    final data = await _client.put('/vehicles/$id', input.toJson());
    return Vehicle.fromJson(data['vehicle'] as Map<String, dynamic>);
  }

  @override
  Future<void> delete(int id) => _client.delete('/vehicles/$id');
}
