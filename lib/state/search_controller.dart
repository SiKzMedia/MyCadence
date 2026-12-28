import 'package:flutter/foundation.dart';

/// Holds the active search text and tells the shell when to show results.
class LibrarySearchController extends ChangeNotifier {
  String _query = '';

  String get query => _query;
  bool get isActive => _query.trim().isNotEmpty;

  void update(String value) {
    if (_query == value) return;
    _query = value;
    notifyListeners();
  }

  void clear() {
    if (_query.isEmpty) return;
    _query = '';
    notifyListeners();
  }
}
