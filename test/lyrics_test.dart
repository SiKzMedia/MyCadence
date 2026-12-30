import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/services/lyrics_service.dart';

void main() {
  group('parseLyrics', () {
    test('reads timed LRC lines, metadata and multiple stamps', () {
      const raw =
          '[ar:Ada]\r\n'
          '[ti:Song]\r\n'
          '[00:01.50]First line\r\n'
          '[00:12.345][00:20.00]Second line\r\n'
          '[100:05]Late\r\n'
          '[00:03]   \r\n'
          '[00:05.1]Short fraction\r\n';
      final lyrics = parseLyrics(raw)!;
      expect(lyrics.synced, isTrue);
      expect(lyrics.lines.map((line) => line.text).toList(), <String>[
        'First line',
        'Short fraction',
        'Second line',
        'Second line',
        'Late',
      ]);
      expect(lyrics.lines[0].time, const Duration(milliseconds: 1500));
      expect(lyrics.lines[1].time, const Duration(milliseconds: 5100));
      expect(lyrics.lines[2].time, const Duration(milliseconds: 12345));
      expect(lyrics.lines[3].time, const Duration(seconds: 20));
      expect(lyrics.lines[4].time, const Duration(minutes: 100, seconds: 5));
    });

    test('returns plain lyrics when there are no timestamps', () {
      final lyrics = parseLyrics('Zeile eins\n\nZeile zwei\n')!;
      expect(lyrics.synced, isFalse);
      expect(lyrics.lines.map((line) => line.text).toList(), <String>[
        'Zeile eins',
        'Zeile zwei',
      ]);
      expect(lyrics.indexAt(const Duration(seconds: 10)), -1);
    });

    test('returns null for empty or metadata-only text', () {
      expect(parseLyrics(''), isNull);
      expect(parseLyrics('   \n  '), isNull);
      expect(parseLyrics('[ar:Ada]\n[ti:Song]\n'), isNull);
    });

    test('indexAt follows the playback position', () {
      final lyrics = parseLyrics('[00:01]A\n[00:05]B\n[00:10]C\n')!;
      expect(lyrics.indexAt(Duration.zero), -1);
      expect(lyrics.indexAt(const Duration(seconds: 1)), 0);
      expect(lyrics.indexAt(const Duration(milliseconds: 4999)), 0);
      expect(lyrics.indexAt(const Duration(seconds: 5)), 1);
      expect(lyrics.indexAt(const Duration(minutes: 5)), 2);
    });
  });

  group('LyricsService', () {
    test('loads a sidecar .lrc file next to the audio file', () async {
      final dir = await Directory.systemTemp.createTemp('mycadence_lyrics_');
      addTearDown(() => dir.delete(recursive: true));
      final audio = File(p.join(dir.path, 'song.mp3'));
      await audio.writeAsBytes(<int>[0, 1, 2, 3]);
      final lrc = File(p.join(dir.path, 'song.lrc'));
      await lrc.writeAsString('\uFEFF[00:02.00]Hallo\n[00:04.00]Welt\n');

      final lyrics = await const LyricsService().load(audio.path);
      expect(lyrics, isNotNull);
      expect(lyrics!.synced, isTrue);
      expect(lyrics.lines.map((line) => line.text).toList(), <String>[
        'Hallo',
        'Welt',
      ]);
    });

    test('falls back to a .txt sidecar for plain lyrics', () async {
      final dir = await Directory.systemTemp.createTemp('mycadence_lyrics_');
      addTearDown(() => dir.delete(recursive: true));
      final audio = File(p.join(dir.path, 'song.mp3'));
      await audio.writeAsBytes(<int>[0, 1, 2]);
      await File(p.join(dir.path, 'song.txt'))
          .writeAsString('Nur Text\nZeile 2');

      final lyrics = await const LyricsService().load(audio.path);
      expect(lyrics, isNotNull);
      expect(lyrics!.synced, isFalse);
      expect(lyrics.lines.first.text, 'Nur Text');
    });

    test('returns null when no lyrics exist', () async {
      final dir = await Directory.systemTemp.createTemp('mycadence_lyrics_');
      addTearDown(() => dir.delete(recursive: true));
      final audio = File(p.join(dir.path, 'song.mp3'));
      await audio.writeAsBytes(<int>[0, 1, 2]);
      expect(await const LyricsService().load(audio.path), isNull);
      expect(await const LyricsService().load(''), isNull);
    });
  });
}
