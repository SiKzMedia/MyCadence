import 'package:flutter/foundation.dart';

import '../core/l10n.dart';
import '../models/track.dart';
import '../services/error_log.dart';
import '../services/youtube_service.dart';

/// Search state for the YouTube page.
class YoutubeController extends ChangeNotifier {
  YoutubeController({this.provider});

  final YoutubeProvider? provider;

  String _query = '';
  List<Track> _results = const <Track>[];
  bool _searching = false;
  bool _hasSearched = false;
  String? _error;
  int _requestId = 0;
  bool _disposed = false;

  String get query => _query;
  List<Track> get results => _results;

  /// True when the current query is a pasted YouTube link.
  bool get isLink => parseYouTubeVideoId(_query) != null;
  bool get searching => _searching;
  bool get hasSearched => _hasSearched;
  String? get error => _error;

  Future<void> search(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return;
    final provider = this.provider;
    if (provider == null) {
      _query = query;
      _hasSearched = true;
      _error = tr(
        'YouTube search is not set up.',
        'Die YouTube-Suche ist nicht eingerichtet.',
      );
      _results = const <Track>[];
      _searching = false;
      _notify();
      return;
    }
    final id = ++_requestId;
    _query = query;
    _searching = true;
    _hasSearched = true;
    _error = null;
    _notify();
    final videoId = parseYouTubeVideoId(query);
    try {
      if (videoId != null) {
        // A pasted link skips the search and opens the video directly.
        final track = await provider.videoFromLink(videoId);
        if (_disposed || id != _requestId) return;
        if (track == null) {
          _results = const <Track>[];
          _searching = false;
          _error = tr(
            'MyCadence could not read this YouTube link.',
            'Diesen YouTube-Link konnte ich nicht lesen.',
          );
          ErrorLog.instance.add(
            ErrorLogCategory.youtube,
            tr(
              'YouTube link could not be read',
              'YouTube-Link konnte nicht gelesen werden',
            ),
            error: query,
          );
          _notify();
          return;
        }
        _results = <Track>[track];
        _searching = false;
        _notify();
        return;
      }
      final results = await provider.search(query);
      if (_disposed || id != _requestId) return;
      _results = results;
      _searching = false;
      _notify();
    } on YoutubeException catch (error) {
      if (_disposed || id != _requestId) return;
      _results = const <Track>[];
      _searching = false;
      _error = error.message;
      ErrorLog.instance.add(
        ErrorLogCategory.youtube,
        tr('YouTube search failed', 'YouTube-Suche fehlgeschlagen'),
        error: '${error.detail ?? error.message} — "$query"',
      );
      _notify();
    } catch (error) {
      if (_disposed || id != _requestId) return;
      _results = const <Track>[];
      _searching = false;
      _error = tr(
        'YouTube search is not possible right now. Check your internet connection.',
        'Die YouTube-Suche ist gerade nicht möglich. Prüfe deine Internetverbindung.',
      );
      ErrorLog.instance.add(
        ErrorLogCategory.youtube,
        tr('YouTube search failed', 'YouTube-Suche fehlgeschlagen'),
        error: '$error — "$query"',
      );
      _notify();
    }
  }

  Future<void> retry() => search(_query);

  void clear() {
    _requestId++;
    _query = '';
    _results = const <Track>[];
    _searching = false;
    _hasSearched = false;
    _error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _requestId++;
    super.dispose();
  }
}
