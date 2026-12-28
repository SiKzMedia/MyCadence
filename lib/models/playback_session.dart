import 'track.dart';

/// The queue and position of the last session, saved for the next start.
class PlaybackSession {
  const PlaybackSession({
    required this.queue,
    required this.order,
    required this.cursor,
    required this.position,
    this.queuedOnly = false,
  });

  final List<Track> queue;

  /// Playback order as indices into [queue]. Empty means sequential order.
  final List<int> order;

  /// Index into [order] that points at the current track.
  final int cursor;
  final Duration position;

  /// True when nothing has played yet and the queue was only filled with
  /// "add to queue"; the newest added track is the current pending one.
  final bool queuedOnly;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': 1,
    'queue': queue.map((track) => track.toJson()).toList(growable: false),
    'order': order,
    'cursor': cursor,
    'positionMs': position.inMilliseconds,
    'queuedOnly': queuedOnly,
  };

  static PlaybackSession? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (raw['version'] != 1) return null;
    final rawQueue = raw['queue'];
    if (rawQueue is! List || rawQueue.isEmpty) return null;
    try {
      final queue = rawQueue
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList(growable: false);
      if (queue.isEmpty) return null;
      final rawOrder = raw['order'];
      final order = rawOrder is List
          ? rawOrder.whereType<num>().map((value) => value.toInt()).toList()
          : <int>[];
      final positionMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
      return PlaybackSession(
        queue: queue,
        order: order,
        cursor: (raw['cursor'] as num?)?.toInt() ?? 0,
        position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
        queuedOnly: raw['queuedOnly'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
