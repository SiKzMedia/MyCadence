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

/// Formats a total duration for headings, for example `32 Std. 14 Min.`.
String formatTotalDuration(Duration value) {
  final totalMinutes = value.inMinutes;
  if (totalMinutes < 1) return 'unter 1 Min.';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours > 0) {
    if (minutes == 0) return '$hours Std.';
    return '$hours Std. $minutes Min.';
  }
  return '$minutes Min.';
}

/// Formats a byte count with a German decimal comma.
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
  final text = size.toStringAsFixed(digits).replaceAll('.', ',');
  return '$text ${units[unit]}';
}

/// Formats an integer count with a German thousands separator.
String formatCount(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// A time-of-day greeting in German.
String greetingForHour(int hour) {
  if (hour < 11) return 'Guten Morgen';
  if (hour < 18) return 'Guten Tag';
  return 'Guten Abend';
}

String pluralize(int count, String singular, String plural) {
  return count == 1 ? '1 $singular' : '$count $plural';
}
