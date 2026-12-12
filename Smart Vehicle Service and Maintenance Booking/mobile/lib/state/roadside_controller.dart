import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/roadside.dart';
import '../services/api_client.dart';
import '../services/roadside_api.dart';

/// How often roadside lists and an open request refresh; null turns it off (tests).
class RoadsideSettings {
  const RoadsideSettings({
    this.listEvery = const Duration(seconds: 30),
    this.requestEvery = const Duration(seconds: 8),
  });

  const RoadsideSettings.noPolling() : listEvery = null, requestEvery = null;

  final Duration? listEvery;
  final Duration? requestEvery;
}

/// The customer's roadside requests, or the open requests near a shop
/// owner's branches and the jobs they took. Refreshed in the background so
/// Home can show "2 roadside requests near you" or "Help is on the way".
class RoadsideController extends ChangeNotifier {
  RoadsideController(this._api, this._settings);

  final RoadsideApi _api;
  final RoadsideSettings _settings;

  List<RoadsideRequest> _requests = const [];
  int _openCount = 0;
  int _activeCount = 0;
  bool _loading = false;
  bool _loaded = false;
  String? _error;
  int? _userId;
  Timer? _timer;

  static bool canUse(AppUser? user) => user?.role == UserRole.customer || user?.role == UserRole.garageOwner;

  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _timer?.cancel();
    _timer = null;
    _requests = const [];
    _openCount = 0;
    _activeCount = 0;
    _loaded = false;
    _error = null;
    if (canUse(user)) {
      load();
      final every = _settings.listEvery;
      if (every != null) _timer = Timer.periodic(every, (_) => load(quiet: true));
    } else {
      notifyListeners();
    }
  }

  /// Active requests (customer) or open requests and jobs in progress (shop).
  List<RoadsideRequest> get requests => _requests;
  int get openCount => _openCount;
  int get activeCount => _activeCount;
  bool get isLoading => _loading;
  bool get hasLoaded => _loaded;
  String? get error => _error;

  /// The customer's request in progress, if any.
  RoadsideRequest? get current => _requests.where((r) => r.status.isActive).firstOrNull;

  Future<void> load({bool quiet = false}) async {
    if (!quiet) {
      _loading = true;
      _error = null;
      notifyListeners();
    }
    try {
      final list = await _api.list();
      _requests = list.requests;
      _openCount = list.openCount;
      _activeCount = list.activeCount;
      _loaded = true;
      _error = null;
    } on ApiException catch (e) {
      if (!quiet) _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
