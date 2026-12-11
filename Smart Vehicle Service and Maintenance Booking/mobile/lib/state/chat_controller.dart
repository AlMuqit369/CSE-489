import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/chat.dart';
import '../services/api_client.dart';
import '../services/chat_api.dart';

/// How often chats are checked for new messages; null turns polling off (tests).
class ChatSettings {
  const ChatSettings({
    this.unreadEvery = const Duration(seconds: 30),
    this.openChatEvery = const Duration(seconds: 4),
  });

  const ChatSettings.noPolling() : unreadEvery = null, openChatEvery = null;

  final Duration? unreadEvery;
  final Duration? openChatEvery;
}

/// The signed-in customer's or shop owner's chats and the unread badge.
class ChatController extends ChangeNotifier {
  ChatController(this._api, this._settings);

  final ChatApi _api;
  final ChatSettings _settings;

  List<Conversation> _conversations = const [];
  int _unread = 0;
  bool _loading = false;
  bool _loaded = false;
  String? _error;
  int? _userId;
  Timer? _timer;

  static bool canChat(AppUser? user) => user?.role == UserRole.customer || user?.role == UserRole.garageOwner;

  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _timer?.cancel();
    _timer = null;
    _conversations = const [];
    _unread = 0;
    _loaded = false;
    _error = null;
    if (canChat(user)) {
      refreshUnread();
      final every = _settings.unreadEvery;
      if (every != null) _timer = Timer.periodic(every, (_) => refreshUnread());
    } else {
      notifyListeners();
    }
  }

  List<Conversation> get conversations => _conversations;
  int get unread => _unread;
  bool get isLoading => _loading;
  bool get hasLoaded => _loaded;
  String? get error => _error;

  Future<void> refreshUnread() async {
    try {
      final n = await _api.unread();
      if (n != _unread) {
        _unread = n;
        notifyListeners();
      }
    } on ApiException {
      // The badge just stays as it was.
    }
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final (list, unread) = await _api.conversations();
      _conversations = list;
      _unread = unread;
      _loaded = true;
    } on ApiException catch (e) {
      _error = e.message;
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
