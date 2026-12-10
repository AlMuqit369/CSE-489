import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/vehicle.dart';
import '../services/api_client.dart';
import '../services/vehicle_api.dart';

/// The signed-in customer's vehicles. Shared by the Home and Vehicles tabs.
class VehiclesController extends ChangeNotifier {
  VehiclesController(this._api);

  final VehicleApi _api;

  List<Vehicle> _vehicles = const [];
  bool _loading = false;
  bool _loaded = false;
  String? _error;

  int? _userId;

  /// Called whenever the signed-in user changes: clears the previous user's
  /// vehicles and loads the new customer's list.
  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _vehicles = const [];
    _loaded = false;
    _error = null;
    if (user?.role == UserRole.customer) {
      load();
    } else {
      notifyListeners();
    }
  }

  List<Vehicle> get vehicles => _vehicles;
  bool get isLoading => _loading;
  bool get hasLoaded => _loaded;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _vehicles = await _api.list();
      _loaded = true;
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Throws [ApiException] so the form can show field errors.
  Future<Vehicle> add(VehicleInput input) async {
    final vehicle = await _api.create(input);
    _vehicles = [vehicle, ..._vehicles];
    notifyListeners();
    return vehicle;
  }

  /// Throws [ApiException] so the form can show field errors.
  Future<Vehicle> update(int id, VehicleInput input) async {
    final vehicle = await _api.update(id, input);
    _vehicles = [for (final v in _vehicles) v.id == id ? vehicle : v];
    notifyListeners();
    return vehicle;
  }

  /// Puts a vehicle the API sent back (new mileage, reminder summary) into the list.
  void replace(Vehicle vehicle) {
    _vehicles = [for (final v in _vehicles) v.id == vehicle.id ? vehicle : v];
    notifyListeners();
  }

  /// Reloads quietly (no spinner), e.g. after reminders changed.
  Future<void> refresh() async {
    try {
      _vehicles = await _api.list();
      notifyListeners();
    } on ApiException {
      // Keep what is shown; the next full load will try again.
    }
  }

  /// Throws [ApiException] on failure.
  Future<void> remove(int id) async {
    await _api.delete(id);
    _vehicles = _vehicles.where((v) => v.id != id).toList();
    notifyListeners();
  }
}
