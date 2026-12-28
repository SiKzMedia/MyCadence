/// How often a track was played and when it played last.
class PlayStat {
  const PlayStat({this.count = 0, this.lastPlayed});

  final int count;
  final DateTime? lastPlayed;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'count': count,
    if (lastPlayed != null) 'last': lastPlayed!.toIso8601String(),
  };

  factory PlayStat.fromJson(Map<String, dynamic> json) {
    final rawCount = json['count'];
    final count = rawCount is num ? rawCount.toInt() : 0;
    return PlayStat(
      count: count < 0 ? 0 : count,
      lastPlayed: DateTime.tryParse(json['last'] as String? ?? ''),
    );
  }
}
