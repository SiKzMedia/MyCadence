import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/l10n.dart';
import '../models/error_log_entry.dart';
import 'app_storage.dart';

export '../models/error_log_entry.dart';

/// Small local log of problems with audio, effects and YouTube.
///
/// Entries stay on the device and survive a restart. App code uses
/// [ErrorLog.instance]; tests can replace it with a fresh log.
class ErrorLog extends ChangeNotifier {
  ErrorLog({this.storage, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Newest entries kept; older ones are dropped.
  static const int maxEntries = 100;

  /// Longest message kept, in characters.
  static const int maxMessageLength = 400;

  /// The shared log of the running app. Tests can replace it with a fresh
  /// log.
  static ErrorLog instance = ErrorLog();

  final AppStorage? storage;
  final DateTime Function() _clock;

  /// Oldest first; the UI and [exportText] show the newest first.
  final List<ErrorLogEntry> _entries = <ErrorLogEntry>[];

  /// Entries with the newest first.
  List<ErrorLogEntry> get entries =>
      List<ErrorLogEntry>.unmodifiable(_entries.reversed);

  bool get isEmpty => _entries.isEmpty;
  int get length => _entries.length;

  /// Loads the stored entries. Broken data is skipped.
  Future<void> initialize() async {
    final storage = this.storage;
    if (storage == null) return;
    try {
      final loaded = await storage.loadErrorLog();
      if (loaded.isEmpty) return;
      final start = loaded.length > maxEntries ? loaded.length - maxEntries : 0;
      _entries
        ..clear()
        ..addAll(loaded.sublist(start));
      notifyListeners();
    } catch (_) {
      // A broken log only means the list starts empty.
    }
  }

  /// Records a problem. A problem that is already in the log moves to the
  /// newest position with the current time instead of adding a copy.
  void add(ErrorLogCategory category, String message, {Object? error}) {
    final messageText = _clean(message);
    if (messageText.isEmpty) return;
    final errorText = error == null ? '' : _clean(error.toString());
    final joiner = RegExp(r'[.!?]$').hasMatch(messageText) ? ' ' : ': ';
    final text = _limit(
      errorText.isEmpty || errorText == messageText
          ? messageText
          : '$messageText$joiner$errorText',
    );
    final entry = ErrorLogEntry(
      time: _clock(),
      category: category,
      message: text,
    );
    _entries.removeWhere(
      (existing) => existing.category == category && existing.message == text,
    );
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    notifyListeners();
    unawaited(_persist());
  }

  /// Removes every entry, in memory and in storage.
  Future<void> clear() async {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
    await _persist();
  }

  /// All entries as plain text, newest first, ready for the clipboard.
  String exportText() {
    final buffer = StringBuffer(
      tr('MyCadence error log', 'MyCadence-Fehlerprotokoll'),
    );
    for (final entry in _entries.reversed) {
      buffer
        ..writeln()
        ..write(
          '${formatErrorLogTime(entry.time)} · ${entry.category.label} · '
          '${entry.message}',
        );
    }
    return buffer.toString();
  }

  Future<void> _persist() async {
    final storage = this.storage;
    if (storage == null) return;
    try {
      await storage.saveErrorLog(_entries);
    } catch (_) {
      // The log stays in memory for this session when saving fails.
    }
  }

  static String _clean(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _limit(String text) {
    if (text.length <= maxMessageLength) return text;
    return '${text.substring(0, maxMessageLength - 1).trimRight()}…';
  }
}
