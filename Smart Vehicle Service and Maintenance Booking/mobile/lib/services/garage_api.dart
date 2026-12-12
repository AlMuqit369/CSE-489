import '../models/geo.dart';
import '../models/garage.dart';
import '../models/mechanic.dart';
import '../models/order.dart';
import '../models/roadside.dart';
import '../models/service_request.dart';
import '../models/review.dart';
import 'api_client.dart';

/// Garage endpoints for owners and customers. Tests swap in a fake.
abstract class GarageApi {
  // Shared
  Future<List<ServiceCategory>> serviceCatalogue();

  // Garage owner
  /// The branch being worked on (see [useBranch]); null if they have no garage yet.
  Future<Garage?> myGarage();

  /// Every garage (branch) this owner runs, oldest first.
  Future<List<Garage>> branches();

  /// Opens a garage at another location. It waits for an admin like the first one.
  Future<Garage> openBranch(GarageProfileInput input);

  /// Makes later owner calls (profile, services, mechanics, bookings,
  /// inventory) work on branch [garageId].
  void useBranch(int? garageId);

  Future<Garage> saveMyGarage(GarageProfileInput input);
  Future<Garage> saveMyServices(List<OfferedService> services);

  /// Whether this branch delivers shop orders, its fee and range.
  Future<Garage> saveDelivery(DeliveryTerms terms);

  /// Whether this branch goes out to breakdowns, how far and the call-out fee.
  Future<Garage> saveRoadside(RoadsideTerms terms);

  /// New services this branch asked the admin to add, newest first.
  Future<List<ServiceRequest>> myServiceRequests();

  /// Asks the admin to add a service that is not in the catalogue.
  Future<ServiceRequest> requestService(ServiceRequestInput input);
  Future<ServiceRequest> withdrawServiceRequest(int id);

  /// The garage's mechanics (active ones first).
  Future<List<Mechanic>> mechanics();

  /// Creates a mechanic account on the garage's staff.
  Future<Mechanic> addMechanic(MechanicInput input);

  /// Removes (isActive false) or brings back a mechanic, or edits their specialty.
  Future<Mechanic> updateMechanic(int id, {bool? isActive, String? specialty});

  // Customer
  /// With [near], each garage has distanceKm and the nearest come first
  /// (unless [byRating]); [maxKm] leaves out garages farther away.
  Future<List<Garage>> search({String query = '', int? serviceId, GeoPoint? near, double? maxKm, bool byRating = false});
  Future<Garage> details(int id, {GeoPoint? near});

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
  Future<List<Garage>> branches() async {
    final data = await _client.get('/garages/mine/branches');
    return (data['branches'] as List).map((g) => Garage.fromJson(g as Map<String, dynamic>)).toList();
  }

  @override
  Future<Garage> openBranch(GarageProfileInput input) async =>
      _garage(await _client.post('/garages/mine/branches', input.toJson()));

  @override
  void useBranch(int? garageId) => _client.garageId = garageId;

  @override
  Future<Garage> saveMyGarage(GarageProfileInput input) async =>
      _garage(await _client.put('/garages/mine', input.toJson()));

  @override
  Future<Garage> saveDelivery(DeliveryTerms terms) async => _garage(await _client.put('/garages/mine/delivery', terms.toJson()));

  @override
  Future<List<ServiceRequest>> myServiceRequests() async {
    final data = await _client.get('/garages/mine/service-requests');
    return (data['requests'] as List).map((r) => ServiceRequest.fromJson(r as Map<String, dynamic>)).toList();
  }

  @override
  Future<ServiceRequest> requestService(ServiceRequestInput input) async => ServiceRequest.fromJson(
      (await _client.post('/garages/mine/service-requests', input.toJson()))['request'] as Map<String, dynamic>);

  @override
  Future<ServiceRequest> withdrawServiceRequest(int id) async => ServiceRequest.fromJson(
      (await _client.post('/garages/mine/service-requests/$id/withdraw', const {}))['request'] as Map<String, dynamic>);

  @override
  Future<Garage> saveRoadside(RoadsideTerms terms) async => _garage(await _client.put('/garages/mine/roadside', terms.toJson()));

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
  Future<List<Garage>> search({String query = '', int? serviceId, GeoPoint? near, double? maxKm, bool byRating = false}) async {
    final data = await _client.get('/garages', query: {
      'search': query.trim(),
      'service_id': serviceId?.toString() ?? '',
      if (near != null) ...{'lat': '${near.latitude}', 'lng': '${near.longitude}'},
      if (near != null && maxKm != null) 'max_km': '$maxKm',
      if (byRating) 'sort': 'rating',
    });
    return (data['garages'] as List)
        .map((g) => Garage.fromJson(g as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Garage> details(int id, {GeoPoint? near}) async => _garage(await _client.get('/garages/$id', query: {
    if (near != null) ...{'lat': '${near.latitude}', 'lng': '${near.longitude}'},
  }));

  @override
  Future<ReviewPage> reviews(int garageId, {int offset = 0, int limit = 20, int? stars}) async =>
      ReviewPage.fromJson(await _client.get('/garages/$garageId/reviews', query: {
        'offset': '$offset',
        'limit': '$limit',
        'stars': stars?.toString() ?? '',
      }));
}
