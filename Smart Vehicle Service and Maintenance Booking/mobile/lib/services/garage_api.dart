import '../models/garage.dart';
import '../models/mechanic.dart';
import '../models/review.dart';
import 'api_client.dart';

/// Garage endpoints for owners and customers. Tests swap in a fake.
abstract class GarageApi {
  // Shared
  Future<List<ServiceCategory>> serviceCatalogue();

  // Garage owner
  Future<Garage?> myGarage();
  Future<Garage> saveMyGarage(GarageProfileInput input);
  Future<Garage> saveMyServices(List<OfferedService> services);

  /// The garage's mechanics (active ones first).
  Future<List<Mechanic>> mechanics();

  /// Creates a mechanic account on the garage's staff.
  Future<Mechanic> addMechanic(MechanicInput input);

  /// Removes (isActive false) or brings back a mechanic, or edits their specialty.
  Future<Mechanic> updateMechanic(int id, {bool? isActive, String? specialty});

  // Customer
  Future<List<Garage>> search({String query = '', int? serviceId});
  Future<Garage> details(int id);

  /// A garage's reviews, newest first. [stars] filters to one rating.
  Future<ReviewPage> reviews(int garageId, {int offset = 0, int limit = 20, int? stars});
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
  Future<List<Mechanic>> mechanics() async {
    final data = await _client.get('/garages/mine/mechanics');
    return (data['mechanics'] as List).map((m) => Mechanic.fromJson(m as Map<String, dynamic>)).toList();
  }

  @override
  Future<Mechanic> addMechanic(MechanicInput input) async => Mechanic.fromJson(
      (await _client.post('/garages/mine/mechanics', input.toJson()))['mechanic'] as Map<String, dynamic>);

  @override
  Future<Mechanic> updateMechanic(int id, {bool? isActive, String? specialty}) async => Mechanic.fromJson(
        (await _client.put('/garages/mine/mechanics/$id', {
          'is_active': ?isActive,
          'specialty': ?specialty,
        }))['mechanic'] as Map<String, dynamic>,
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

  @override
  Future<ReviewPage> reviews(int garageId, {int offset = 0, int limit = 20, int? stars}) async =>
      ReviewPage.fromJson(await _client.get('/garages/$garageId/reviews', query: {
        'offset': '$offset',
        'limit': '$limit',
        'stars': stars?.toString() ?? '',
      }));
}
