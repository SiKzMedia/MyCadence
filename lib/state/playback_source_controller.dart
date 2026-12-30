import 'package:flutter/foundation.dart';

/// Which playback the bottom player bar shows and controls.
enum PlaybackSource { local, spotify }

/// Keeps the bottom player bar in step with what is playing: MyCadence's own
/// player or the Spotify playback on a connected device.
///
/// Local playback in MyCadence takes over the bar when it starts. Spotify takes
/// over when it starts while MyCadence is idle. The source switch in the bar can
/// pick either source at any time.
class PlaybackSourceController extends ChangeNotifier {
  PlaybackSource _source = PlaybackSource.local;
  bool _connected = false;
  bool _localActive = false;
  bool _spotifyActive = false;
  bool _spotifyHasTrack = false;

  /// The source chosen by the user or by the last automatic switch.
  PlaybackSource get source => _source;

  /// True when the bar shows and controls Spotify playback. Falls back to
  /// MyCadence's own player while Spotify is not connected.
  bool get showsSpotify => _connected && _source == PlaybackSource.spotify;

  /// User picks a source in the bar. Spotify can only be picked while it is
  /// connected.
  void select(PlaybackSource source) {
    if (source == PlaybackSource.spotify && !_connected) return;
    if (_source == source) return;
    _source = source;
    notifyListeners();
  }

  /// Feeds the current state into the automatic switch.
  ///
  /// [localPlaying] is true while MyCadence plays or prepares a track, and
  /// [spotifyPlaying] is true while Spotify plays a track on the connected
  /// account. When Spotify playback disappears completely (no track any
  /// more) and MyCadence still has a track loaded, the bar returns to MyCadence.
  void update({
    required bool spotifyConnected,
    required bool spotifyPlaying,
    required bool localPlaying,
    bool spotifyHasTrack = true,
    bool localHasTrack = true,
  }) {
    final localStarted = localPlaying && !_localActive;
    final spotifyStarted = spotifyPlaying && !_spotifyActive;
    final spotifyEnded = !spotifyHasTrack && _spotifyHasTrack;
    _localActive = localPlaying;
    _spotifyActive = spotifyPlaying;
    _spotifyHasTrack = spotifyHasTrack;
    _connected = spotifyConnected;

    var next = _source;
    if (!spotifyConnected) {
      next = PlaybackSource.local;
    } else if (localStarted) {
      next = PlaybackSource.local;
    } else if (spotifyStarted && !localPlaying) {
      next = PlaybackSource.spotify;
    } else if (spotifyEnded &&
        _source == PlaybackSource.spotify &&
        localHasTrack) {
      next = PlaybackSource.local;
    }
    if (next != _source) {
      _source = next;
      notifyListeners();
    }
  }
}
