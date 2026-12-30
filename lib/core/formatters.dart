import 'l10n.dart';

/// Formats a clock position, for example `0:00` or `1:02:03`.
String formatClock(Duration value) {
  final safe = value.isNegative ? Duration.zero : value;
  final totalSeconds = safe.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Formats a track duration. Unknown durations show a quiet placeholder.
String formatDuration(Duration value) {
  if (value <= Duration.zero) return '–:––';
  return formatClock(value);
}

/// Formats a total duration for headings, for example `32 hr 14 min`.
String formatTotalDuration(Duration value) {
  final totalMinutes = value.inMinutes;
  if (totalMinutes < 1) return tr('under 1 min', 'unter 1 Min.');
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours > 0) {
    if (minutes == 0) {
      return trf('{hours} hr', '{hours} Std.', <String, Object?>{
        'hours': hours,
      });
    }
    return trf(
      '{hours} hr {minutes} min',
      '{hours} Std. {minutes} Min.',
      <String, Object?>{'hours': hours, 'minutes': minutes},
    );
  }
  return trf('{minutes} min', '{minutes} Min.', <String, Object?>{
    'minutes': minutes,
  });
}

/// Formats a byte count with a decimal separator of the active language.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = bytes.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final digits = unit >= 3 ? 1 : 0;
  final raw = size.toStringAsFixed(digits);
  final text = L10n.language == AppLanguage.en ? raw : raw.replaceAll('.', ',');
  return '$text ${units[unit]}';
}

/// Formats an integer count with the thousands separator of the active language.
String formatCount(int value) {
  final digits = value.toString();
  final separator = switch (L10n.language) {
    AppLanguage.en => ',',
    AppLanguage.de || AppLanguage.es || AppLanguage.it => '.',
    AppLanguage.cs || AppLanguage.fr => ' ',
  };
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(separator);
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// Formats a date and time for status lines, for example `12/28/2026, 20:15`.
String formatDateTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  final time = '${two(value.hour)}:${two(value.minute)}';
  switch (L10n.language) {
    case AppLanguage.en:
      return '${value.month}/${value.day}/${value.year}, $time';
    case AppLanguage.de:
      return '${two(value.day)}.${two(value.month)}.${value.year}, $time';
    case AppLanguage.cs:
      return '${value.day}. ${value.month}. ${value.year}, $time';
    case AppLanguage.es:
    case AppLanguage.it:
      return '${two(value.day)}/${two(value.month)}/${value.year}, $time';
    case AppLanguage.fr:
      return '${two(value.day)}/${two(value.month)}/${value.year} $time';
  }
}

/// Formats a date without time, for example `12/28/2026` or `28.12.2026`.
String formatDate(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  switch (L10n.language) {
    case AppLanguage.en:
      return '${value.month}/${value.day}/${value.year}';
    case AppLanguage.de:
      return '${two(value.day)}.${two(value.month)}.${value.year}';
    case AppLanguage.cs:
      return '${value.day}. ${value.month}. ${value.year}';
    case AppLanguage.es:
    case AppLanguage.it:
    case AppLanguage.fr:
      return '${two(value.day)}/${two(value.month)}/${value.year}';
  }
}

/// A time-of-day greeting in the active language.
String greetingForHour(int hour) {
  if (hour < 11) return tr('Good morning', 'Guten Morgen');
  if (hour < 18) return tr('Good afternoon', 'Guten Tag');
  return tr('Good evening', 'Guten Abend');
}

String pluralize(int count, String singular, String plural) {
  return count == 1 ? '1 $singular' : '$count $plural';
}
