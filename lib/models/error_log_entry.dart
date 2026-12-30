import '../core/l10n.dart';

/// Areas of the app that can report a problem to the local error log.
enum ErrorLogCategory {
  audio('Audio', 'Audio'),
  effects('Effects', 'Effekte'),
  youtube('YouTube', 'YouTube');

  const ErrorLogCategory(this.en, this.de);

  final String en;
  final String de;

  /// Label in the active interface language.
  String get label => tr(en, de);
}

/// One recorded problem in the local error log.
class ErrorLogEntry {
  const ErrorLogEntry({
    required this.time,
    required this.category,
    required this.message,
  });

  /// Local time when the problem happened, or last happened.
  final DateTime time;
  final ErrorLogCategory category;
  final String message;

  Map<String, Object> toJson() => <String, Object>{
    'time': time.toIso8601String(),
    'category': category.name,
    'message': message,
  };

  /// Reads a stored entry; returns null for broken data.
  static ErrorLogEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final time = DateTime.tryParse(raw['time']?.toString() ?? '');
    final category = _categoryNamed(raw['category']);
    final message = raw['message'];
    if (time == null ||
        category == null ||
        message is! String ||
        message.isEmpty) {
      return null;
    }
    return ErrorLogEntry(time: time, category: category, message: message);
  }

  static ErrorLogCategory? _categoryNamed(Object? name) {
    for (final category in ErrorLogCategory.values) {
      if (category.name == name) return category;
    }
    return null;
  }
}

/// Formats an entry time for display and copying, for example
/// `2026-12-30 10:12:03`. The format does not depend on the language, so a
/// copied log is easy to read for everyone.
String formatErrorLogTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final local = time.toLocal();
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}
