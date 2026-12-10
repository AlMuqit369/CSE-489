import 'package:flutter/foundation.dart';

/// Tells the admin screens that data changed somewhere (a garage was
/// verified, a user deactivated, ...), so lists and the overview reload.
/// The admin tabs stay alive in an IndexedStack, so without this they would
/// keep showing old numbers.
class AdminChanges extends ChangeNotifier {
  void changed() => notifyListeners();
}
