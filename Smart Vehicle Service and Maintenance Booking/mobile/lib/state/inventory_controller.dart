import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/inventory.dart';
import '../services/api_client.dart';
import '../services/inventory_api.dart';

/// The garage owner's parts list and stock summary, shared by the Home
/// low-stock alert and the Inventory tab.
class InventoryController extends ChangeNotifier {
  InventoryController(this._api);

  final InventoryApi _api;

  List<Part> _parts = const [];
  InventorySummary _summary = const InventorySummary();
  PartFilter _filter = PartFilter.all;
  String _search = '';
  bool _loading = false;
  bool _loaded = false;
  String? _error;
  int? _userId;

  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _parts = const [];
    _summary = const InventorySummary();
    _filter = PartFilter.all;
    _search = '';
    _loaded = false;
    _error = null;
    if (user?.role == UserRole.garageOwner) {
      load();
    } else {
      notifyListeners();
    }
  }

  List<Part> get parts => _parts;
  InventorySummary get summary => _summary;
  PartFilter get filter => _filter;
  String get search => _search;
  bool get isLoading => _loading;
  bool get hasLoaded => _loaded;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final list = await _api.list(search: _search, filter: _filter);
      _parts = list.parts;
      _summary = list.summary;
      _loaded = true;
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> setFilter(PartFilter filter) {
    _filter = filter;
    return load();
  }

  Future<void> setSearch(String search) {
    _search = search;
    return load();
  }

  /// Reloads after a change elsewhere (a part saved, stock used on a job).
  Future<void> refresh() => load();
}
