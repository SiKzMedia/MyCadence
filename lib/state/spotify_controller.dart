import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/l10n.dart';
import '../models/spotify.dart';
import '../services/app_storage.dart';
import '../services/spotify_service.dart';

/// State of the Spotify page: login, playlists, favourites, search and
/// remote control of the Spotify playback.
class SpotifyController extends ChangeNotifier {
  SpotifyController({this.provider, this.authenticator, this.storage});

  final SpotifyApi? provider;
  final SpotifyAuthenticator? authenticator;
  final AppStorage? storage;

  static final RegExp _clientIdPattern = RegExp(r'^[0-9a-fA-F]{32}$');
  static const Duration _volumeSyncGrace = Duration(seconds: 6);

  bool _initialized = false;
  bool _disposed = false;
  String _clientId = '';
  String? _accessToken;
  String? _refreshToken;
  DateTime? _expiresAt;
  SpotifyProfile? _profile;
  String? _error;
  String? _notice;
  bool _noticeIsError = false;
  bool _authorizing = false;
  bool _loading = false;
  bool _refreshing = false;
  bool _commandBusy = false;
  bool _playbackBusy = false;
  Future<String>? _tokenRefresh;

  /// True after Spotify refused a player command with PREMIUM_REQUIRED.
  bool _premiumRequired = false;

  /// Bumped on every sign-out so answers from older requests are ignored.
  int _sessionGeneration = 0;

  List<SpotifyPlaylist> _playlists = const <SpotifyPlaylist>[];
  bool _playlistsHasMore = false;
  bool _loadingMorePlaylists = false;
  List<SpotifyTrack> _likedTracks = const <SpotifyTrack>[];
  bool _likedHasMore = false;
  bool _loadingMoreLiked = false;
  int? _likedNextOffset;
  SpotifyPlayback? _playback;
  DateTime? _playbackSyncedAt;
  int? _pendingVolume;
  int? _volumeBefore;
  String? _volumeDeviceId;
  int? _volumeQueued;
  DateTime? _volumeSentAt;
  Future<void>? _volumeBusy;
  List<SpotifyDevice> _devices = const <SpotifyDevice>[];

  /// Device picked in the device menu while nothing was playing. The next
  /// play command starts Spotify there.
  String? _targetDeviceId;

  String _searchQuery = '';
  List<SpotifyTrack> _searchResults = const <SpotifyTrack>[];
  bool _hasSearched = false;
  bool _searching = false;
  bool _searchHasMore = false;
  bool _loadingMoreSearch = false;
  int? _searchNextOffset;
  String? _searchError;
  int _searchRequest = 0;

  SpotifyPlaylist? _selectedPlaylist;
  List<SpotifyTrack> _playlistTracks = const <SpotifyTrack>[];
  bool _playlistLoading = false;
  bool _playlistHasMore = false;
  bool _loadingMorePlaylist = false;
  String? _playlistError;
  int _playlistRequest = 0;
  int? _playlistNextOffset;

  // --- Read-only state -----------------------------------------------------

  bool get isInitialized => _initialized;
  bool get isConfigured => _clientId.isNotEmpty;
  String get clientId => _clientId;
  bool get isConnected => _profile != null && _accessToken != null;

  /// True when a refresh token from an earlier login is stored.
  bool get hasStoredSession => _refreshToken != null;
  bool get isPremium => _profile?.isPremium ?? false;

  /// True when Spotify named the plan (`premium` or `free`).
  bool get planKnown => _profile?.planKnown ?? false;

  /// True when the account is known to be on Spotify Free: either the profile
  /// said so, or Spotify refused a player command with PREMIUM_REQUIRED.
  /// Development Mode apps get no `product` from `/me` since February 2026.
  bool get freePlan => (planKnown && !isPremium) || _premiumRequired;

  /// True after Spotify refused a player command with PREMIUM_REQUIRED.
  bool get premiumRequired => _premiumRequired;

  SpotifyProfile? get profile => _profile;
  bool get authorizing => _authorizing;
  bool get loading => _loading;
  bool get refreshing => _refreshing;
  bool get commandBusy => _commandBusy;
  String? get error => _error;
  String? get notice => _notice;
  bool get noticeIsError => _noticeIsError;

  List<SpotifyPlaylist> get playlists => _playlists;
  bool get playlistsHasMore => _playlistsHasMore;
  bool get loadingMorePlaylists => _loadingMorePlaylists;
  List<SpotifyTrack> get likedTracks => _likedTracks;
  bool get likedHasMore => _likedHasMore;
  bool get loadingMoreLiked => _loadingMoreLiked;
  SpotifyPlayback? get playback => _playback;
  List<SpotifyDevice> get devices => _devices;

  /// The device the device menu marks and the next play uses first: the
  /// device that is playing right now, the device picked while Spotify was
  /// idle, the active device or else the first device in the list.
  SpotifyDevice? get selectedDevice {
    final active = _playback?.device;
    if (active != null && active.id.isNotEmpty) return active;
    final target = _targetDeviceId;
    if (target != null) {
      for (final device in _devices) {
        if (device.id == target) return device;
      }
    }
    for (final device in _devices) {
      if (device.isActive) return device;
    }
    if (_devices.isNotEmpty) return _devices.first;
    return null;
  }

  /// Playback position at [now]. While Spotify is playing, the time since the
  /// last answer from Spotify is added, so the progress in the player bar
  /// moves between the five-second polls.
  Duration playbackPositionAt(DateTime now) {
    final playback = _playback;
    if (playback == null) return Duration.zero;
    final synced = _playbackSyncedAt;
    if (!playback.isPlaying || synced == null) return playback.progress;
    final elapsed = now.difference(synced);
    if (elapsed <= Duration.zero) return playback.progress;
    final position = playback.progress + elapsed;
    final duration = playback.duration;
    if (duration > Duration.zero && position > duration) return duration;
    return position;
  }

  /// Playback position right now.
  Duration get liveProgress => playbackPositionAt(DateTime.now());

  /// True when the active Spotify device reports its volume and accepts
  /// volume commands.
  bool get canSetVolume {
    final device = _playback?.device;
    return device != null &&
        device.supportsVolume &&
        device.volumePercent != null;
  }

  /// Volume of the active Spotify device from 0 to 100. While a change is on
  /// its way to Spotify, the new value is returned right away.
  int? get volumePercent {
    final pending = _pendingVolume;
    if (pending != null) return pending;
    return _playback?.device?.volumePercent;
  }

  String get searchQuery => _searchQuery;
  List<SpotifyTrack> get searchResults => _searchResults;
  bool get hasSearched => _hasSearched;
  bool get searching => _searching;
  bool get searchHasMore => _searchHasMore;
  bool get loadingMoreSearch => _loadingMoreSearch;
  String? get searchError => _searchError;

  SpotifyPlaylist? get selectedPlaylist => _selectedPlaylist;
  bool get playlistOpen => _selectedPlaylist != null;
  List<SpotifyTrack> get playlistTracks => _playlistTracks;
  bool get playlistLoading => _playlistLoading;
  bool get playlistHasMore => _playlistHasMore;
  bool get loadingMorePlaylist => _loadingMorePlaylist;
  String? get playlistError => _playlistError;

  // --- Session -------------------------------------------------------------

  /// Loads the saved Client ID and restores an existing Spotify session.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    final storage = this.storage;
    if (storage == null) return;
    try {
      _clientId = await storage.loadSpotifyClientId() ?? '';
      _refreshToken = await storage.loadSpotifyRefreshToken();
      _accessToken = await storage.loadSpotifyAccessToken();
      final expires = await storage.loadSpotifyTokenExpiresAt();
      _expiresAt = expires == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expires);
    } catch (_) {
      // The setup stays empty when preferences cannot be read.
    }
    if (_disposed) return;
    _notify();
    if (_clientId.isNotEmpty && _refreshToken != null) {
      await _loadAccount();
    }
  }

  /// Validates and saves the Client ID. Returns a problem text or null.
  Future<String?> saveClientId(String raw) async {
    final value = raw.trim();
    if (value.isEmpty) {
      return tr(
        'Enter your Spotify Client ID.',
        'Bitte gib deine Spotify-Client-ID ein.',
      );
    }
    if (!_clientIdPattern.hasMatch(value)) {
      return tr(
        'The Client ID must have 32 hex characters. You can find it in your Spotify developer dashboard.',
        'Die Client-ID muss aus 32 Hex-Zeichen bestehen. Du findest sie in deinem Spotify-Entwickler-Dashboard.',
      );
    }
    _clientId = value;
    try {
      await storage?.saveSpotifyClientId(value);
    } catch (_) {
      // The Client ID still works for this run.
    }
    _error = null;
    _notice = null;
    _notify();
    return null;
  }

  /// Starts the browser login and loads the account afterwards.
  Future<void> connect({String? clientId}) async {
    if (_authorizing) return;
    final provider = this.provider;
    final authenticator = this.authenticator;
    if (provider == null || authenticator == null) {
      _setError(
        tr('Spotify is not set up.', 'Spotify ist nicht eingerichtet.'),
      );
      return;
    }
    if (clientId != null) {
      final problem = await saveClientId(clientId);
      if (problem != null) {
        _setError(problem);
        return;
      }
    }
    if (_clientId.isEmpty) {
      _setError(
        tr(
          'Enter your Spotify Client ID first.',
          'Bitte gib zuerst deine Spotify-Client-ID ein.',
        ),
      );
      return;
    }
    _authorizing = true;
    _error = null;
    _notice = null;
    _notify();
    final generation = _sessionGeneration;
    try {
      final verifier = createSpotifyCodeVerifier();
      final state = createSpotifyState();
      final auth = await authenticator.authorize(
        clientId: _clientId,
        codeChallenge: spotifyCodeChallenge(verifier),
        state: state,
      );
      final tokens = await provider.exchangeAuthorizationCode(
        clientId: _clientId,
        code: auth.code,
        codeVerifier: verifier,
        redirectUri: auth.redirectUri,
      );
      if (_stale(generation)) {
        _authorizing = false;
        return;
      }
      _accessToken = tokens.accessToken;
      _expiresAt = tokens.expiresAt;
      _refreshToken = tokens.refreshToken ?? _refreshToken;
      await _persistTokens();
      if (_disposed) return;
      _authorizing = false;
      await _loadAccount();
    } on SpotifyException catch (error) {
      _authorizing = false;
      _error = error.message;
      _notify();
    } catch (_) {
      _authorizing = false;
      _error = tr(
        'Spotify sign-in failed. Check your internet connection.',
        'Die Spotify-Anmeldung ist gescheitert. Prüfe deine Internetverbindung.',
      );
      _notify();
    }
  }

  /// Stops a running browser login.
  void cancelAuthorization() {
    authenticator?.cancel();
  }

  /// Loads the account again, for example after a network error.
  Future<void> reloadAccount() async {
    if (_refreshing || _loading || _authorizing) return;
    if (_refreshToken == null) return;
    _refreshing = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      await _loadAccount(keepData: true);
    } finally {
      if (!_disposed) {
        _refreshing = false;
        _notify();
      }
    }
  }

  /// Signs out and removes the stored tokens. The Client ID stays saved.
  Future<void> disconnect() async {
    authenticator?.cancel();
    await _clearSession();
    _authorizing = false;
    _error = null;
    _notice = null;
    _notify();
  }

  /// Signs out and forgets the Client ID as well.
  Future<void> forgetClientId() async {
    await disconnect();
    _clientId = '';
    try {
      await storage?.saveSpotifyClientId(null);
    } catch (_) {
      // Nothing else to clean up.
    }
    _notify();
  }

  void dismissNotice() {
    if (_notice == null) return;
    _notice = null;
    _notify();
  }

  Future<void> _loadAccount({bool keepData = false}) async {
    final provider = this.provider;
    if (provider == null) return;
    final generation = _sessionGeneration;
    final premiumRequiredBefore = _premiumRequired;
    // A fresh account load re-evaluates the plan: try player commands again.
    _premiumRequired = false;
    if (!keepData) {
      _profile = null;
      _playlists = const <SpotifyPlaylist>[];
      _playlistsHasMore = false;
      _likedTracks = const <SpotifyTrack>[];
      _likedHasMore = false;
      _likedNextOffset = null;
      _playback = null;
      _playbackSyncedAt = null;
      _devices = const <SpotifyDevice>[];
      _targetDeviceId = null;
      _resetVolumeState();
      _resetInnerViews();
    }
    _loading = true;
    _error = null;
    _notify();
    try {
      final profile = await _withToken((token) => provider.fetchProfile(token));
      if (_stale(generation)) return;
      final playlists = await _withToken(
        (token) => provider.fetchPlaylists(token),
      );
      if (_stale(generation)) return;
      final liked = await _withToken(
        (token) => provider.fetchLikedTracks(token),
      );
      if (_stale(generation)) return;
      _profile = profile;
      _playlists = <SpotifyPlaylist>[
        for (final playlist in playlists.items) playlist.forUser(profile.id),
      ];
      _playlistsHasMore = playlists.hasNext;
      _likedTracks = liked.items;
      _likedHasMore = liked.hasNext;
      _likedNextOffset = liked.nextOffset ?? liked.items.length;
      _loading = false;
      _notice ??= trf(
        'Connected to Spotify as {name}.',
        'Mit Spotify verbunden als {name}.',
        <String, Object?>{'name': profile.displayName},
      );
      _noticeIsError = false;
      _notify();
      unawaited(refreshPlayback(silent: true));
      unawaited(_refreshDevices());
    } on SpotifyException catch (error) {
      if (_stale(generation)) return;
      _loading = false;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      // No new answer from Spotify: keep what the last player command said.
      _premiumRequired = premiumRequiredBefore;
      _error = error.message;
      _notify();
    } catch (_) {
      if (_stale(generation)) return;
      _loading = false;
      _premiumRequired = premiumRequiredBefore;
      _error = tr(
        'Spotify cannot be reached right now. Check your internet connection.',
        'Spotify ist gerade nicht erreichbar. Prüfe deine Internetverbindung.',
      );
      _notify();
    }
  }

  Future<void> _persistTokens() async {
    final storage = this.storage;
    final token = _accessToken;
    final expires = _expiresAt;
    if (storage == null || token == null || expires == null) return;
    try {
      await storage.saveSpotifyTokens(
        accessToken: token,
        expiresAtMs: expires.millisecondsSinceEpoch,
        refreshToken: _refreshToken,
      );
    } catch (_) {
      // The session still works for this run.
    }
  }

  Future<void> _clearSession() async {
    _sessionGeneration++;
    _playlistRequest++;
    _likedNextOffset = null;
    _accessToken = null;
    _refreshToken = null;
    _expiresAt = null;
    _profile = null;
    _playlists = const <SpotifyPlaylist>[];
    _playlistsHasMore = false;
    _loadingMorePlaylists = false;
    _likedTracks = const <SpotifyTrack>[];
    _likedHasMore = false;
    _loadingMoreLiked = false;
    _playback = null;
    _playbackSyncedAt = null;
    _devices = const <SpotifyDevice>[];
    _targetDeviceId = null;
    _commandBusy = false;
    _playbackBusy = false;
    _premiumRequired = false;
    _resetVolumeState();
    _loading = false;
    _refreshing = false;
    _tokenRefresh = null;
    _resetInnerViews();
    try {
      await storage?.clearSpotifyTokens();
    } catch (_) {
      // Nothing else to clean up.
    }
  }

  Future<void> _handleUnauthorized(String message) async {
    await _clearSession();
    _authorizing = false;
    _error = message;
    _notify();
  }

  void _resetInnerViews() {
    _playlistRequest++;
    _searchRequest++;
    _selectedPlaylist = null;
    _playlistTracks = const <SpotifyTrack>[];
    _playlistError = null;
    _playlistLoading = false;
    _playlistHasMore = false;
    _loadingMorePlaylist = false;
    _playlistNextOffset = null;
    _searchQuery = '';
    _searchNextOffset = null;
    _searchResults = const <SpotifyTrack>[];
    _hasSearched = false;
    _searching = false;
    _searchHasMore = false;
    _loadingMoreSearch = false;
    _searchError = null;
  }

  // --- Tokens --------------------------------------------------------------

  Future<T> _withToken<T>(Future<T> Function(String accessToken) call) async {
    var token = await _refreshAccessToken();
    try {
      return await call(token);
    } on SpotifyException catch (error) {
      if (!error.isUnauthorized) rethrow;
      token = await _refreshAccessToken(force: true);
      return await call(token);
    }
  }

  /// Returns a valid access token and refreshes it when it is about to expire.
  Future<String> _refreshAccessToken({bool force = false}) {
    if (!force) {
      final token = _accessToken;
      final expires = _expiresAt;
      if (token != null &&
          token.isNotEmpty &&
          expires != null &&
          DateTime.now().isBefore(
            expires.subtract(const Duration(seconds: 60)),
          )) {
        return Future<String>.value(token);
      }
    }
    final inFlight = _tokenRefresh;
    if (inFlight != null) return inFlight;
    late final Future<String> future;
    future = _refreshAccessTokenNow().whenComplete(() {
      if (identical(_tokenRefresh, future)) _tokenRefresh = null;
    });
    _tokenRefresh = future;
    return future;
  }

  Future<String> _refreshAccessTokenNow() async {
    final provider = this.provider;
    final refresh = _refreshToken;
    if (provider == null || refresh == null) {
      throw SpotifyException(
        tr(
          'Your Spotify sign-in has expired. Connect again.',
          'Deine Spotify-Anmeldung ist abgelaufen. Bitte verbinde dich neu.',
        ),
        isUnauthorized: true,
      );
    }
    final generation = _sessionGeneration;
    final tokens = await provider.refreshAccessToken(
      clientId: _clientId,
      refreshToken: refresh,
    );
    if (_stale(generation)) {
      // The user signed out while the refresh was running. Never write these
      // tokens back.
      throw SpotifyException(
        tr(
          'Spotify sign-in was cancelled.',
          'Die Spotify-Anmeldung wurde abgebrochen.',
        ),
      );
    }
    _accessToken = tokens.accessToken;
    _expiresAt = tokens.expiresAt;
    if (tokens.refreshToken != null && tokens.refreshToken!.isNotEmpty) {
      _refreshToken = tokens.refreshToken;
    }
    await _persistTokens();
    return tokens.accessToken;
  }

  // --- Playback state ------------------------------------------------------

  /// Reads what is playing on Spotify. Silent calls are used for polling.
  Future<void> refreshPlayback({bool silent = false}) async {
    final provider = this.provider;
    if (provider == null || !isConnected || _playbackBusy) return;
    final generation = _sessionGeneration;
    _playbackBusy = true;
    if (!silent) _notify();
    try {
      final playback = await _withToken(
        (token) => provider.fetchPlayback(token),
      );
      _playbackBusy = false;
      if (_stale(generation)) return;
      final changed =
          _playbackSignature(playback) != _playbackSignature(_playback);
      _syncPendingVolume(playback);
      _playback = playback;
      _playbackSyncedAt = DateTime.now();
      if (changed || !silent) _notify();
      if (!silent) unawaited(_refreshDevices());
    } on SpotifyException catch (error) {
      _playbackBusy = false;
      if (_stale(generation)) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      if (!silent) {
        _notice = error.message;
        _noticeIsError = true;
        _notify();
      }
    } catch (_) {
      _playbackBusy = false;
      if (!silent && !_stale(generation)) {
        _notice = tr(
          'Spotify cannot be reached right now.',
          'Spotify ist gerade nicht erreichbar.',
        );
        _noticeIsError = true;
        _notify();
      }
    }
  }

  void _clearPendingVolume() {
    _pendingVolume = null;
    _volumeBefore = null;
    _volumeDeviceId = null;
    _volumeSentAt = null;
  }

  void _resetVolumeState() {
    _volumeQueued = null;
    _clearPendingVolume();
  }

  /// Drops the optimistic volume once Spotify reports the new value, a
  /// different value from another controller, another device, or simply too
  /// much time has passed (a device that ignores or clamps the command). An
  /// unchanged old value is treated as a poll that started before the volume
  /// command.
  void _syncPendingVolume(SpotifyPlayback? playback) {
    final pending = _pendingVolume;
    if (pending == null || _volumeQueued != null) return;
    final device = playback?.device;
    final reported = device?.volumePercent;
    final sentAt = _volumeSentAt;
    final expired =
        sentAt != null && DateTime.now().difference(sentAt) > _volumeSyncGrace;
    if (device == null ||
        device.id != _volumeDeviceId ||
        reported == pending ||
        (reported != null && reported != _volumeBefore) ||
        expired) {
      _clearPendingVolume();
    }
  }

  String _playbackSignature(SpotifyPlayback? playback) {
    if (playback == null) return 'none';
    return <Object?>[
      playback.isPlaying,
      playback.track?.uri ?? '',
      playback.contextUri ?? '',
      playback.device?.id ?? '',
      playback.device?.name ?? '',
      playback.device?.volumePercent ?? -1,
      playback.device?.supportsVolume ?? false,
      playback.shuffle,
      playback.repeatMode,
      playback.progress.inSeconds ~/ 5,
      playback.duration.inMilliseconds,
    ].join('|');
  }

  /// Reloads the Spotify Connect device list, for example before the device
  /// menu in the player bar opens.
  Future<void> refreshDevices() => _refreshDevices();

  Future<void> _refreshDevices() async {
    final provider = this.provider;
    if (provider == null || !isConnected) return;
    final generation = _sessionGeneration;
    try {
      final devices = await _withToken((token) => provider.fetchDevices(token));
      if (_stale(generation)) return;
      final changed = _devicesSignature(devices) != _devicesSignature(_devices);
      _devices = devices;
      if (changed) _notify();
    } on SpotifyException catch (error) {
      if (!_stale(generation) && error.isUnauthorized) {
        await _handleUnauthorized(error.message);
      }
    } catch (_) {
      // The device list is optional for the page.
    }
  }

  String _devicesSignature(List<SpotifyDevice> devices) {
    return devices
        .map(
          (device) =>
              '${device.id}:${device.isActive}:${device.name}:'
              '${device.volumePercent}:${device.supportsVolume}',
        )
        .join(',');
  }

  /// Sets the volume of the active Spotify device to [percent] (0 to 100).
  /// Only one command is in flight at a time; while it runs, newer values
  /// replace each other and the newest is sent next, so rapid slider moves
  /// cannot arrive at Spotify out of order.
  Future<void> setPlaybackVolume(int percent) {
    final target = percent.clamp(0, 100);
    final provider = this.provider;
    if (provider == null) return Future<void>.value();
    final blocked = _premiumProblem();
    if (blocked != null) {
      _notice = blocked;
      _noticeIsError = true;
      _notify();
      return Future<void>.value();
    }
    _volumeBefore ??= _playback?.device?.volumePercent;
    _volumeDeviceId ??= _playback?.device?.id;
    _pendingVolume = target;
    _volumeQueued = target;
    _volumeSentAt = null;
    _notice = null;
    _notify();
    return _ensureVolumeDrain();
  }

  Future<void> _ensureVolumeDrain() {
    final busy = _volumeBusy;
    if (busy != null) return busy;
    late final Future<void> future;
    future = _drainVolume().whenComplete(() {
      if (identical(_volumeBusy, future)) _volumeBusy = null;
      // A value queued while the old drain was finishing still gets sent.
      if (_volumeQueued != null && !_disposed && isConnected) {
        unawaited(_ensureVolumeDrain());
      }
    });
    _volumeBusy = future;
    return future;
  }

  Future<void> _drainVolume() async {
    final provider = this.provider;
    if (provider == null) return;
    final generation = _sessionGeneration;
    while (!_stale(generation)) {
      while (_volumeQueued != null) {
        final target = _volumeQueued!;
        _volumeQueued = null;
        try {
          await _withToken((token) => provider.setVolume(token, target));
        } on SpotifyException catch (error) {
          if (_stale(generation)) return;
          if (error.isUnauthorized) {
            await _handleUnauthorized(error.message);
            return;
          }
          if (error.premiumRequired) _premiumRequired = true;
          _volumeQueued = null;
          _clearPendingVolume();
          _notice = error.message;
          _noticeIsError = true;
          _notify();
          return;
        } catch (_) {
          if (_stale(generation)) return;
          _volumeQueued = null;
          _clearPendingVolume();
          _notice = tr(
            'Spotify cannot be reached right now. Check your internet connection.',
            'Spotify ist gerade nicht erreichbar. Prüfe deine Internetverbindung.',
          );
          _noticeIsError = true;
          _notify();
          return;
        }
        if (_stale(generation)) return;
        _volumeSentAt = DateTime.now();
        if (_volumeQueued == null) {
          _notice = trf(
            'Volume set to {volume}%.',
            'Lautstärke auf {volume} % gesetzt.',
            <String, Object?>{'volume': target},
          );
          _noticeIsError = false;
          _notify();
        }
      }
      if (_pendingVolume == null) return;
      await refreshPlayback();
      if (_stale(generation) || _volumeQueued == null) return;
    }
  }

  // --- Remote control ------------------------------------------------------

  String? _premiumProblem() {
    if (freePlan) {
      return tr(
        'Playback through Spotify requires Spotify Premium. You can still view playlists and search for tracks in MyCadence.',
        'Wiedergabe über Spotify braucht Spotify Premium. Du kannst Playlists ansehen und Titel in MyCadence suchen.',
      );
    }
    return null;
  }

  /// Device ids to try for a play command, best first: the device that is
  /// playing right now, the device picked in the device menu, the active
  /// device and then the rest. The list is fetched again, because a Spotify
  /// app can start or stop between the slow device refreshes.
  Future<List<String>> _playbackDeviceIds(SpotifyApi provider) async {
    final generation = _sessionGeneration;
    final ordered = <String>[];
    final seen = <String>{};
    void add(String? id) {
      if (id == null || id.isEmpty || !seen.add(id)) return;
      ordered.add(id);
    }

    add(_playback?.device?.id);
    try {
      final fresh = await _withToken((token) => provider.fetchDevices(token));
      if (!_stale(generation)) {
        final changed = _devicesSignature(fresh) != _devicesSignature(_devices);
        _devices = fresh;
        if (changed) _notify();
      }
    } on SpotifyException catch (error) {
      if (error.isUnauthorized) rethrow;
      // Keep the last known devices.
    } catch (_) {
      // Keep the last known devices.
    }
    final devices = _devices;
    final target = _targetDeviceId;
    if (target != null && devices.any((device) => device.id == target)) {
      add(target);
    }
    for (final device in devices) {
      if (device.isActive) add(device.id);
    }
    for (final device in devices) {
      add(device.id);
    }
    return ordered;
  }

  /// Runs a play command on the first device that accepts it. A device that
  /// is gone or restricted is skipped, so one stale entry does not stop
  /// playback while another Spotify app is available.
  Future<void> _playOnDevice(
    SpotifyApi provider,
    Future<void> Function(String? deviceId) command,
  ) async {
    final deviceIds = await _playbackDeviceIds(provider);
    if (deviceIds.isEmpty) {
      // No device list (no Spotify app seen yet or the request failed): let
      // Spotify target the active device itself.
      await command(null);
      return;
    }
    SpotifyException? failure;
    for (final deviceId in deviceIds) {
      try {
        await command(deviceId);
        return;
      } on SpotifyException catch (error) {
        if (error.isUnauthorized || error.premiumRequired) rethrow;
        // 404: the device is gone. 403: Spotify refuses the device (offline
        // or restricted).
        if (error.statusCode != 403 && error.statusCode != 404) rethrow;
        failure = error;
      }
    }
    throw failure!;
  }

  Future<void> _runPlay(Future<String> Function() action) async {
    final blocked = _premiumProblem();
    if (blocked != null) {
      _notice = blocked;
      _noticeIsError = true;
      _notify();
      return;
    }
    if (_commandBusy) return;
    final generation = _sessionGeneration;
    _commandBusy = true;
    _notice = null;
    _notify();
    try {
      final message = await action();
      if (_stale(generation)) {
        _commandBusy = false;
        return;
      }
      _notice = message;
      _noticeIsError = false;
      _commandBusy = false;
      _notify();
      await refreshPlayback();
    } on SpotifyException catch (error) {
      _commandBusy = false;
      if (_stale(generation)) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      if (error.premiumRequired) _premiumRequired = true;
      _notice = error.message;
      _noticeIsError = true;
      _notify();
    } catch (_) {
      _commandBusy = false;
      if (_stale(generation)) return;
      _notice = tr(
        'Spotify cannot be reached right now. Check your internet connection.',
        'Spotify ist gerade nicht erreichbar. Prüfe deine Internetverbindung.',
      );
      _noticeIsError = true;
      _notify();
    }
  }

  Future<void> _runCommand(
    String successMessage,
    Future<void> Function(SpotifyApi api) action,
  ) {
    final provider = this.provider;
    if (provider == null) return Future<void>.value();
    return _runPlay(() async {
      await action(provider);
      return successMessage;
    });
  }

  Future<void> pausePlayback() => _runCommand(
    tr('Playback paused.', 'Wiedergabe pausiert.'),
    (api) => _withToken((token) => api.pause(token)),
  );

  /// Starts or resumes the Spotify playback, also when nothing has played
  /// yet. The command goes to the active device or to the device picked in
  /// the device menu, so the play button in the player bar works without
  /// pressing play in the Spotify app first.
  Future<void> resumePlayback() {
    final provider = this.provider;
    if (provider == null) return Future<void>.value();
    return _runPlay(() async {
      await _playOnDevice(
        provider,
        (deviceId) =>
            _withToken((token) => provider.play(token, deviceId: deviceId)),
      );
      return tr(
        'Playback is running on Spotify.',
        'Wiedergabe läuft auf Spotify.',
      );
    });
  }

  Future<void> togglePlayback() {
    final playing = _playback?.isPlaying ?? false;
    return playing ? pausePlayback() : resumePlayback();
  }

  Future<void> skipNext() => _runCommand(
    tr('Next track.', 'Nächster Titel.'),
    (api) => _withToken((token) => api.skipNext(token)),
  );

  Future<void> skipPrevious() => _runCommand(
    tr('Previous track.', 'Vorheriger Titel.'),
    (api) => _withToken((token) => api.skipPrevious(token)),
  );

  /// Jumps to [position] in the current Spotify track.
  Future<void> seekPlayback(Duration position) {
    final target = position.isNegative ? Duration.zero : position;
    return _runCommand(
      tr('Position changed.', 'Position geändert.'),
      (api) => _withToken((token) => api.seek(token, target)),
    );
  }

  /// Seeks forward or back by [offset], clamped to the current Spotify track.
  Future<void> seekPlaybackBy(Duration offset) {
    final playback = _playback;
    if (playback == null) return Future<void>.value();
    var target = liveProgress + offset;
    if (target.isNegative) target = Duration.zero;
    final duration = playback.duration;
    if (duration > Duration.zero && target > duration) target = duration;
    return seekPlayback(target);
  }

  /// Turns shuffle on or off in the active Spotify device.
  Future<void> toggleShuffle() {
    final next = !(_playback?.shuffle ?? false);
    return _runCommand(
      next
          ? tr('Shuffle on.', 'Zufallswiedergabe an.')
          : tr('Shuffle off.', 'Zufallswiedergabe aus.'),
      (api) => _withToken((token) => api.setShuffle(token, next)),
    );
  }

  /// Cycles the repeat mode like MyCadence's own player: off, all, one.
  Future<void> cycleRepeat() {
    final next = switch (_playback?.repeatMode ?? 'off') {
      'context' => 'track',
      'track' => 'off',
      _ => 'context',
    };
    return _runCommand(switch (next) {
      'context' => tr('Repeat all.', 'Alle wiederholen.'),
      'track' => tr('Repeat one track.', 'Einen Titel wiederholen.'),
      _ => tr('Repeat off.', 'Wiederholen aus.'),
    }, (api) => _withToken((token) => api.setRepeat(token, next)));
  }

  /// Starts a playlist, or one of its tracks, on the active Spotify device.
  Future<void> playPlaylist(SpotifyPlaylist playlist, {SpotifyTrack? track}) {
    final provider = this.provider;
    if (provider == null) return Future<void>.value();
    return _runPlay(() async {
      await _playOnDevice(
        provider,
        (deviceId) => _withToken(
          (token) => provider.play(
            token,
            contextUri: playlist.uri,
            offsetUri: track?.uri,
            deviceId: deviceId,
          ),
        ),
      );
      return track == null
          ? trf(
              '“{name}” is playing on Spotify.',
              '„{name}“ läuft auf Spotify.',
              <String, Object?>{'name': playlist.name},
            )
          : trf(
              '“{title}” is playing on Spotify.',
              '„{title}“ läuft auf Spotify.',
              <String, Object?>{'title': track.title},
            );
    });
  }

  /// Plays a single track, optionally followed by the rest of [queue].
  Future<void> playTrack(SpotifyTrack track, {List<SpotifyTrack>? queue}) {
    final provider = this.provider;
    if (provider == null) return Future<void>.value();
    final uris = <String>[track.uri];
    if (queue != null) {
      final start = queue.indexWhere((item) => item.uri == track.uri);
      if (start >= 0) {
        for (var i = start + 1; i < queue.length && uris.length < 100; i++) {
          uris.add(queue[i].uri);
        }
      }
    }
    return _runPlay(() async {
      await _playOnDevice(
        provider,
        (deviceId) => _withToken(
          (token) => provider.play(token, uris: uris, deviceId: deviceId),
        ),
      );
      return uris.length > 1
          ? trf(
              '“{title}” and the following tracks are playing on Spotify.',
              '„{title}“ und die folgenden Titel laufen auf Spotify.',
              <String, Object?>{'title': track.title},
            )
          : trf(
              '“{title}” is playing on Spotify.',
              '„{title}“ läuft auf Spotify.',
              <String, Object?>{'title': track.title},
            );
    });
  }

  /// Moves the Spotify playback to [device] and keeps its state. While
  /// nothing is playing, [device] is only remembered for the next play, so
  /// the play button in the player bar starts Spotify there.
  Future<void> transferTo(SpotifyDevice device) {
    _targetDeviceId = device.id;
    final provider = this.provider;
    if (provider == null) return Future<void>.value();
    if (_playback == null) {
      _notice = trf(
        'Playback starts on “{device}” when you press play.',
        'Die Wiedergabe startet auf „{device}“, sobald du auf Abspielen drückst.',
        <String, Object?>{'device': device.name},
      );
      _noticeIsError = false;
      _notify();
      return Future<void>.value();
    }
    return _runPlay(() async {
      await _withToken((token) => provider.transfer(token, device.id));
      return trf(
        'Playback is now running on “{device}”.',
        'Wiedergabe läuft jetzt auf „{device}“.',
        <String, Object?>{'device': device.name},
      );
    });
  }

  // --- Lists ---------------------------------------------------------------

  Future<void> loadMorePlaylists() async {
    final provider = this.provider;
    if (provider == null ||
        !isConnected ||
        !_playlistsHasMore ||
        _loadingMorePlaylists) {
      return;
    }
    final generation = _sessionGeneration;
    _loadingMorePlaylists = true;
    _notify();
    try {
      final page = await _withToken(
        (token) => provider.fetchPlaylists(token, offset: _playlists.length),
      );
      if (_stale(generation)) {
        _loadingMorePlaylists = false;
        return;
      }
      _playlists = <SpotifyPlaylist>[..._playlists, ...page.items];
      _playlistsHasMore = page.hasNext;
      _loadingMorePlaylists = false;
      _notify();
    } on SpotifyException catch (error) {
      _loadingMorePlaylists = false;
      if (_stale(generation)) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      _notice = error.message;
      _noticeIsError = true;
      _notify();
    } catch (_) {
      _loadingMorePlaylists = false;
      if (_stale(generation)) return;
      _notice = tr(
        'More playlists could not be loaded.',
        'Weitere Playlists konnten nicht geladen werden.',
      );
      _noticeIsError = true;
      _notify();
    }
  }

  Future<void> loadMoreLiked() async {
    final provider = this.provider;
    if (provider == null ||
        !isConnected ||
        !_likedHasMore ||
        _loadingMoreLiked) {
      return;
    }
    final generation = _sessionGeneration;
    _loadingMoreLiked = true;
    _notify();
    try {
      final page = await _withToken(
        (token) => provider.fetchLikedTracks(
          token,
          offset: _likedNextOffset ?? _likedTracks.length,
        ),
      );
      if (_stale(generation)) {
        _loadingMoreLiked = false;
        return;
      }
      _likedTracks = <SpotifyTrack>[..._likedTracks, ...page.items];
      _likedHasMore = page.hasNext;
      _likedNextOffset = page.nextOffset ?? _likedTracks.length;
      _loadingMoreLiked = false;
      _notify();
    } on SpotifyException catch (error) {
      _loadingMoreLiked = false;
      if (_stale(generation)) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      _notice = error.message;
      _noticeIsError = true;
      _notify();
    } catch (_) {
      _loadingMoreLiked = false;
      if (_stale(generation)) return;
      _notice = tr(
        'More favorites could not be loaded.',
        'Weitere Favoriten konnten nicht geladen werden.',
      );
      _noticeIsError = true;
      _notify();
    }
  }

  /// Opens a playlist and loads its tracks.
  Future<void> openPlaylist(SpotifyPlaylist playlist) async {
    final provider = this.provider;
    if (provider == null) return;
    final id = ++_playlistRequest;
    final generation = _sessionGeneration;
    _selectedPlaylist = playlist;
    _playlistTracks = const <SpotifyTrack>[];
    _playlistHasMore = false;
    _loadingMorePlaylist = false;
    _playlistNextOffset = null;
    _playlistError = null;
    _playlistLoading = true;
    _notice = null;
    _notify();
    try {
      final page = await _withToken(
        (token) => provider.fetchPlaylistTracks(token, playlist.id),
      );
      if (_stale(generation) || id != _playlistRequest) return;
      _playlistTracks = page.items;
      _playlistHasMore = page.hasNext;
      _playlistNextOffset = page.nextOffset ?? page.items.length;
      _playlistLoading = false;
      _notify();
    } on SpotifyException catch (error) {
      if (_stale(generation) || id != _playlistRequest) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      _playlistLoading = false;
      _playlistError = error.statusCode == 403
          ? tr(
              'Spotify does not allow reading this playlist. This only works for your own or shared playlists.',
              'Spotify gibt diese Wiedergabeliste nicht zum Lesen frei. Das klappt nur bei eigenen oder geteilten Listen.',
            )
          : error.message;
      _notify();
    } catch (_) {
      if (_stale(generation) || id != _playlistRequest) return;
      _playlistLoading = false;
      _playlistError = tr(
        'The playlist could not be loaded.',
        'Die Wiedergabeliste konnte nicht geladen werden.',
      );
      _notify();
    }
  }

  Future<void> retryPlaylist() async {
    final playlist = _selectedPlaylist;
    if (playlist == null) return;
    await openPlaylist(playlist);
  }

  Future<void> loadMorePlaylistTracks() async {
    final provider = this.provider;
    final playlist = _selectedPlaylist;
    if (provider == null ||
        playlist == null ||
        !_playlistHasMore ||
        _loadingMorePlaylist ||
        _playlistLoading) {
      return;
    }
    final id = _playlistRequest;
    final generation = _sessionGeneration;
    _loadingMorePlaylist = true;
    _notify();
    try {
      final page = await _withToken(
        (token) => provider.fetchPlaylistTracks(
          token,
          playlist.id,
          offset: _playlistNextOffset ?? _playlistTracks.length,
        ),
      );
      if (_stale(generation) || id != _playlistRequest) return;
      _playlistTracks = <SpotifyTrack>[..._playlistTracks, ...page.items];
      _playlistHasMore = page.hasNext;
      _playlistNextOffset = page.nextOffset ?? _playlistTracks.length;
      _loadingMorePlaylist = false;
      _notify();
    } on SpotifyException catch (error) {
      _loadingMorePlaylist = false;
      if (_stale(generation) || id != _playlistRequest) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      _notice = error.message;
      _noticeIsError = true;
      _notify();
    } catch (_) {
      _loadingMorePlaylist = false;
      if (_stale(generation) || id != _playlistRequest) return;
      _notice = tr(
        'More tracks could not be loaded.',
        'Weitere Titel konnten nicht geladen werden.',
      );
      _noticeIsError = true;
      _notify();
    }
  }

  /// Loads every remaining track of the open playlist (up to [max]) so the
  /// whole list can be matched against the local library.
  Future<List<SpotifyTrack>> loadAllPlaylistTracks({int max = 300}) async {
    var guard = 0;
    while (_selectedPlaylist != null &&
        _playlistHasMore &&
        _playlistTracks.length < max &&
        guard < 40) {
      guard++;
      final before = _playlistTracks.length;
      await loadMorePlaylistTracks();
      if (_selectedPlaylist == null) break;
      if (_playlistTracks.length == before) break;
    }
    return List<SpotifyTrack>.of(_playlistTracks);
  }

  /// Closes the playlist view and returns to the tabs.
  void closePlaylist() {
    _playlistRequest++;
    _selectedPlaylist = null;
    _playlistNextOffset = null;
    _playlistTracks = const <SpotifyTrack>[];
    _playlistHasMore = false;
    _loadingMorePlaylist = false;
    _playlistError = null;
    _playlistLoading = false;
    _notify();
  }

  // --- Search --------------------------------------------------------------

  Future<void> search(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return;
    final provider = this.provider;
    final id = ++_searchRequest;
    final generation = _sessionGeneration;
    _searchQuery = query;
    _searching = true;
    _hasSearched = true;
    _searchError = null;
    _searchHasMore = false;
    _searchNextOffset = null;
    _loadingMoreSearch = false;
    _searchResults = const <SpotifyTrack>[];
    _notice = null;
    _notify();
    if (provider == null || !isConnected) {
      _searching = false;
      _searchError = tr(
        'Spotify is not connected.',
        'Spotify ist nicht verbunden.',
      );
      _notify();
      return;
    }
    try {
      final page = await _withToken(
        (token) => provider.searchTracks(token, query),
      );
      if (_stale(generation) || id != _searchRequest) return;
      _searchResults = page.items;
      _searchHasMore = page.hasNext;
      _searchNextOffset = page.nextOffset ?? page.items.length;
      _searching = false;
      _notify();
    } on SpotifyException catch (error) {
      if (_stale(generation) || id != _searchRequest) return;
      _searching = false;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      _searchError = error.message;
      _notify();
    } catch (_) {
      if (_stale(generation) || id != _searchRequest) return;
      _searching = false;
      _searchError = tr(
        'Spotify search is not possible right now. Check your internet connection.',
        'Die Spotify-Suche ist gerade nicht möglich. Prüfe deine Internetverbindung.',
      );
      _notify();
    }
  }

  Future<void> retrySearch() => search(_searchQuery);

  Future<void> loadMoreSearch() async {
    final provider = this.provider;
    if (provider == null ||
        !_searchHasMore ||
        _searching ||
        _loadingMoreSearch ||
        _searchQuery.isEmpty) {
      return;
    }
    final id = _searchRequest;
    final generation = _sessionGeneration;
    _loadingMoreSearch = true;
    _notify();
    try {
      final page = await _withToken(
        (token) => provider.searchTracks(
          token,
          _searchQuery,
          offset: _searchNextOffset ?? _searchResults.length,
        ),
      );
      if (_stale(generation) || id != _searchRequest) return;
      _searchResults = <SpotifyTrack>[..._searchResults, ...page.items];
      _searchHasMore = page.hasNext;
      _searchNextOffset = page.nextOffset ?? _searchResults.length;
      _loadingMoreSearch = false;
      _notify();
    } on SpotifyException catch (error) {
      _loadingMoreSearch = false;
      if (_stale(generation) || id != _searchRequest) return;
      if (error.isUnauthorized) {
        await _handleUnauthorized(error.message);
        return;
      }
      _searchError = error.message;
      _notify();
    } catch (_) {
      _loadingMoreSearch = false;
      if (_stale(generation) || id != _searchRequest) return;
      _searchError = tr(
        'More results could not be loaded.',
        'Weitere Treffer konnten nicht geladen werden.',
      );
      _notify();
    }
  }

  void clearSearch() {
    _searchRequest++;
    _searchNextOffset = null;
    _searchQuery = '';
    _searchResults = const <SpotifyTrack>[];
    _hasSearched = false;
    _searching = false;
    _searchHasMore = false;
    _loadingMoreSearch = false;
    _searchError = null;
    _notify();
  }

  void _setError(String message) {
    _error = message;
    _notify();
  }

  /// True when the controller was disposed or the user signed out since
  /// [generation] was captured.
  bool _stale(int generation) => _disposed || generation != _sessionGeneration;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _playlistRequest++;
    _searchRequest++;
    authenticator?.cancel();
    super.dispose();
  }
}
