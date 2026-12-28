import 'package:flutter/foundation.dart';

enum AppSection {
  home,
  albums,
  artists,
  songs,
  discover,
  youtube,
  spotify,
  playlists,
  favorites,
}

/// A place inside the app. Detail pages keep their parent section highlighted.
@immutable
class AppLocation {
  const AppLocation({
    required this.section,
    this.albumId,
    this.artistName,
    this.playlistId,
  });

  const AppLocation.home() : this(section: AppSection.home);
  const AppLocation.albums() : this(section: AppSection.albums);
  const AppLocation.artists() : this(section: AppSection.artists);
  const AppLocation.songs() : this(section: AppSection.songs);
  const AppLocation.discover() : this(section: AppSection.discover);
  const AppLocation.youtube() : this(section: AppSection.youtube);
  const AppLocation.spotify() : this(section: AppSection.spotify);
  const AppLocation.playlists() : this(section: AppSection.playlists);
  const AppLocation.favorites() : this(section: AppSection.favorites);
  const AppLocation.albumDetail(String albumId)
    : this(section: AppSection.albums, albumId: albumId);
  const AppLocation.artistDetail(String artistName)
    : this(section: AppSection.artists, artistName: artistName);
  const AppLocation.playlistDetail(String playlistId)
    : this(section: AppSection.playlists, playlistId: playlistId);

  final AppSection section;
  final String? albumId;
  final String? artistName;
  final String? playlistId;

  bool get isAlbumDetail => albumId != null;
  bool get isArtistDetail => artistName != null;
  bool get isPlaylistDetail => playlistId != null;

  @override
  bool operator ==(Object other) {
    return other is AppLocation &&
        other.section == section &&
        other.albumId == albumId &&
        other.artistName == artistName &&
        other.playlistId == playlistId;
  }

  @override
  int get hashCode => Object.hash(section, albumId, artistName, playlistId);
}

/// Keeps browser-like back and forward history for in-app pages.
class NavigationController extends ChangeNotifier {
  AppLocation _current = const AppLocation.home();
  final List<AppLocation> _backStack = <AppLocation>[];
  final List<AppLocation> _forwardStack = <AppLocation>[];

  AppLocation get current => _current;
  bool get canGoBack => _backStack.isNotEmpty;
  bool get canGoForward => _forwardStack.isNotEmpty;

  void openSection(AppSection section) {
    openLocation(AppLocation(section: section));
  }

  void openLocation(AppLocation location) {
    if (_current == location) return;
    _backStack.add(_current);
    if (_backStack.length > 40) _backStack.removeAt(0);
    _forwardStack.clear();
    _current = location;
    notifyListeners();
  }

  void openAlbum(String albumId) {
    openLocation(AppLocation.albumDetail(albumId));
  }

  void openArtist(String artistName) {
    openLocation(AppLocation.artistDetail(artistName));
  }

  void openPlaylist(String playlistId) {
    openLocation(AppLocation.playlistDetail(playlistId));
  }

  void goBack() {
    if (_backStack.isEmpty) return;
    _forwardStack.add(_current);
    _current = _backStack.removeLast();
    notifyListeners();
  }

  void goForward() {
    if (_forwardStack.isEmpty) return;
    _backStack.add(_current);
    _current = _forwardStack.removeLast();
    notifyListeners();
  }
}
