import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/spotify.dart';
import '../../services/local_playlist_builder.dart';
import '../../services/spotify_service.dart';
import '../../state/library_controller.dart';
import '../../state/playback_source_controller.dart';
import '../../state/playlist_controller.dart';
import '../../state/search_controller.dart';
import '../../state/spotify_controller.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import '../widgets/now_playing_cover.dart';
import '../widgets/spotify_controls.dart';
import 'layout_utils.dart';

/// Native Spotify page: playlists, favourites, search and remote control.
///
/// MyCadence cannot play Spotify audio itself (Spotify streams are protected), so
/// this page controls the playback in the Spotify app on a Connect device.
class SpotifyScreen extends StatefulWidget {
  const SpotifyScreen({super.key});

  @override
  State<SpotifyScreen> createState() => _SpotifyScreenState();
}

class _SpotifyScreenState extends State<SpotifyScreen> {
  final TextEditingController _clientIdController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _clientIdFocus = FocusNode(debugLabel: 'spotify-client-id');
  final FocusNode _searchFocus = FocusNode(debugLabel: 'spotify-search');
  SpotifyController? _spotify;
  bool _synced = false;
  bool _savingPlaylist = false;
  int _tab = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_synced) return;
    _synced = true;
    final spotify = context.read<SpotifyController>();
    _spotify = spotify;
    spotify.addListener(_onSpotifyChanged);
    if (spotify.clientId.isNotEmpty) {
      _clientIdController.text = spotify.clientId;
    }
    if (spotify.searchQuery.isNotEmpty) {
      _searchController.text = spotify.searchQuery;
    }
    unawaited(spotify.initialize());
  }

  /// Keeps the Client ID field in sync, for example after the saved ID was
  /// loaded or removed.
  void _onSpotifyChanged() {
    if (!mounted) return;
    final spotify = _spotify;
    if (spotify == null) return;
    final saved = spotify.clientId;
    if (saved.isEmpty) {
      if (_clientIdController.text.isNotEmpty) _clientIdController.clear();
    } else if (_clientIdController.text.isEmpty || spotify.isConnected) {
      if (_clientIdController.text != saved) _clientIdController.text = saved;
    }
  }

  @override
  void dispose() {
    _spotify?.removeListener(_onSpotifyChanged);
    _clientIdFocus.dispose();
    _searchFocus.dispose();
    _clientIdController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _connect(String rawClientId) {
    final spotify = context.read<SpotifyController>();
    final trimmed = rawClientId.trim();
    if (trimmed.isEmpty && spotify.clientId.isNotEmpty) {
      // Use the saved Client ID when the field was left empty.
      unawaited(spotify.connect());
    } else {
      unawaited(spotify.connect(clientId: trimmed));
    }
  }

  Future<void> _copyRedirectUri() async {
    try {
      await Clipboard.setData(const ClipboardData(text: kSpotifyRedirectUri));
    } catch (_) {
      // The clipboard may not be available; the URI is visible on screen.
    }
    if (!mounted) return;
    showAppSnack(context, tr('Redirect URI copied.', 'Redirect-URI kopiert.'));
  }

  void _submitSearch() {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    unawaited(context.read<SpotifyController>().search(query));
  }

  void _clearSearch() {
    _searchController.clear();
    context.read<SpotifyController>().clearSearch();
    _searchFocus.requestFocus();
  }

  void _searchInMyCadence(SpotifyTrack track) {
    try {
      context.read<LibrarySearchController>().update(track.searchQuery);
    } catch (_) {
      // Search is not available in this context.
    }
    showAppSnack(
      context,
      trf(
        'MyCadence searches for “{query}”.',
        'MyCadence sucht nach „{query}“.',
        <String, Object?>{'query': track.searchQuery},
      ),
    );
  }

  /// Finds the tracks of [playlist] in the local library and saves them as a
  /// MyCadence playlist. Tracks that are missing are named in the message.
  Future<void> _saveAsMyCadencePlaylist(
    SpotifyController spotify,
    SpotifyPlaylist playlist,
  ) async {
    if (_savingPlaylist) return;
    final library = context.read<LibraryController>();
    final playlists = Provider.of<PlaylistController?>(context, listen: false);
    if (playlists == null) return;
    setState(() => _savingPlaylist = true);
    try {
      if (spotify.playlistHasMore) {
        await spotify.loadAllPlaylistTracks();
      }
      if (!mounted) return;
      final source = spotify.playlistTracks;
      if (source.isEmpty) {
        showAppSnack(
          context,
          tr(
            'This playlist has no tracks.',
            'Diese Wiedergabeliste enthält keine Titel.',
          ),
          error: true,
        );
        return;
      }
      final result = matchSpotifyToLibrary(source, library.tracks);
      if (result.matched.isEmpty) {
        showAppSnack(
          context,
          tr(
            'None of the tracks are in your library.',
            'Keiner der Titel ist in deiner Bibliothek.',
          ),
          error: true,
        );
        return;
      }
      final base = 'Spotify: ${playlist.name}';
      final existing = playlists.playlists
          .map((item) => item.name.toLowerCase())
          .toSet();
      var name = base;
      var suffix = 2;
      while (existing.contains(name.toLowerCase())) {
        name = '$base ($suffix)';
        suffix++;
      }
      await playlists.create(name, tracks: result.matched);
      if (!mounted) return;
      final missing = result.missingCount;
      showAppSnack(
        context,
        missing == 0
            ? trPlural(
                result.matched.length,
                'Saved “{name}” with {count} track.',
                'Saved “{name}” with {count} tracks.',
                '„{name}“ mit {count} Titel gespeichert.',
                '„{name}“ mit {count} Titeln gespeichert.',
                <String, Object?>{'name': name, 'count': result.matched.length},
              )
            : trPlural(
                missing,
                'Saved “{name}” with {matched} of {total} tracks. {count} track is missing from your library.',
                'Saved “{name}” with {matched} of {total} tracks. {count} tracks are missing from your library.',
                '„{name}“ mit {matched} von {total} Titeln gespeichert. {count} Titel fehlt in deiner Bibliothek.',
                '„{name}“ mit {matched} von {total} Titeln gespeichert. {count} Titel fehlen in deiner Bibliothek.',
                <String, Object?>{
                  'name': name,
                  'matched': result.matched.length,
                  'total': result.total,
                  'count': missing,
                },
              ),
      );
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          tr(
            'The playlist could not be saved.',
            'Die Wiedergabeliste konnte nicht gespeichert werden.',
          ),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _savingPlaylist = false);
    }
  }

  void _selectTab(int tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
    if (tab != 2) {
      _searchFocus.unfocus();
    }
  }

  String _subtitle(SpotifyController spotify) {
    if (spotify.isConnected) {
      return tr(
        'Playlists, favorites and search from your Spotify account. Playback runs in the Spotify app on your device.',
        'Playlists, Favoriten und Suche aus deinem Spotify-Konto. Die Wiedergabe steuert Spotify auf deinem Gerät.',
      );
    }
    return tr(
      'Connect your own Spotify account and use playlists, favorites and search directly in MyCadence.',
      'Eigenes Spotify-Konto verbinden und Playlists, Favoriten und Suche direkt in MyCadence nutzen.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final spotify = context.watch<SpotifyController>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final narrow = contentWidth < 700;
        final listInset = (horizontal - 8).clamp(4.0, 100.0);
        final slivers = <Widget>[];
        _extraSlivers = const <Widget>[];

        void addBox(Widget child, {double bottom = 16}) {
          slivers.add(
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, bottom),
              sliver: SliverToBoxAdapter(child: child),
            ),
          );
        }

        void addStatus(Widget child, {bool fill = true}) {
          if (fill) {
            slivers.add(
              SliverFillRemaining(hasScrollBody: false, child: child),
            );
          } else {
            addBox(child, bottom: 36);
          }
        }

        slivers.add(
          SliverPadding(
            padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  PageHeading(title: 'Spotify', subtitle: _subtitle(spotify)),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );

        if (spotify.authorizing) {
          addStatus(
            _StatusView(
              icon: Icons.login_rounded,
              spinner: true,
              title: tr(
                'Waiting for sign-in in the browser…',
                'Warte auf die Anmeldung im Browser …',
              ),
              message: tr(
                'Sign in to Spotify in the browser window that opened. MyCadence signs you in automatically afterwards.',
                'Melde dich im geöffneten Browserfenster bei Spotify an. MyCadence meldet dich danach automatisch an.',
              ),
              actionLabel: tr('Cancel', 'Abbrechen'),
              actionIcon: Icons.close_rounded,
              onAction: spotify.cancelAuthorization,
            ),
          );
        } else if (!spotify.isConfigured) {
          addBox(
            _SetupCard(
              clientIdController: _clientIdController,
              clientIdFocus: _clientIdFocus,
              error: spotify.error,
              onConnect: _connect,
              onCopyRedirect: _copyRedirectUri,
            ),
            bottom: 24,
          );
          addBox(const _SetupFootnote(), bottom: 36);
        } else if (spotify.isConnected) {
          addBox(
            _AccountCard(
              profile: spotify.profile!,
              planKnown: spotify.planKnown,
              freePlan: spotify.freePlan,
              busy: spotify.commandBusy,
              refreshing: spotify.refreshing || spotify.loading,
              onRefresh: () => unawaited(spotify.reloadAccount()),
              onDisconnect: () => unawaited(spotify.disconnect()),
            ),
          );
          // After a rejected player command the error notice below already
          // explains the Free plan, so the static banner stays hidden then.
          if (spotify.freePlan && !spotify.premiumRequired) {
            addBox(
              _NoticeBanner(
                text: tr(
                  'Spotify Free: you can view playlists, search and look up tracks in MyCadence. Playback control requires Spotify Premium.',
                  'Spotify Free: Du kannst Playlists ansehen, suchen und Titel in MyCadence suchen. Für die Wiedergabe-Steuerung brauchst du Spotify Premium.',
                ),
                isError: false,
              ),
            );
          }
          if (spotify.notice != null) {
            addBox(
              _NoticeBanner(
                text: spotify.notice!,
                isError: spotify.noticeIsError,
                onDismiss: spotify.dismissNotice,
              ),
            );
          }
          addBox(
            _NowPlayingCard(
              spotify: spotify,
              playback: spotify.playback,
              devices: spotify.devices,
              selectedDeviceId: spotify.selectedDevice?.id,
              freePlan: spotify.freePlan,
              busy: spotify.commandBusy,
              narrow: narrow,
              onToggle: () => unawaited(spotify.togglePlayback()),
              onPrevious: () => unawaited(spotify.skipPrevious()),
              onNext: () => unawaited(spotify.skipNext()),
              onTransfer: (device) => unawaited(spotify.transferTo(device)),
            ),
            bottom: 22,
          );

          final selected = spotify.selectedPlaylist;
          if (selected != null) {
            _addPlaylistDetail(
              spotify,
              selected,
              narrow: narrow,
              horizontal: horizontal,
              listInset: listInset,
              addBox: addBox,
            );
          } else {
            addBox(
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilterPill(
                    key: const Key('spotify-tab-playlists'),
                    label: 'Playlists',
                    selected: _tab == 0,
                    onTap: () => _selectTab(0),
                  ),
                  FilterPill(
                    key: const Key('spotify-tab-liked'),
                    label: tr('Favorites', 'Favoriten'),
                    selected: _tab == 1,
                    onTap: () => _selectTab(1),
                  ),
                  FilterPill(
                    key: const Key('spotify-tab-search'),
                    label: tr('Search', 'Suche'),
                    selected: _tab == 2,
                    onTap: () => _selectTab(2),
                  ),
                ],
              ),
              bottom: 18,
            );

            if (_tab == 0) {
              _addPlaylistsTab(
                spotify,
                contentWidth: contentWidth,
                horizontal: horizontal,
                addBox: addBox,
                addStatus: addStatus,
              );
            } else if (_tab == 1) {
              _addLikedTab(
                spotify,
                narrow: narrow,
                horizontal: horizontal,
                listInset: listInset,
                addBox: addBox,
                addStatus: addStatus,
              );
            } else {
              _addSearchTab(
                spotify,
                narrow: narrow,
                horizontal: horizontal,
                listInset: listInset,
                addBox: addBox,
                addStatus: addStatus,
              );
            }
          }
        } else if (spotify.loading || spotify.refreshing) {
          addStatus(
            _StatusView(
              icon: Icons.cloud_sync_rounded,
              spinner: true,
              title: tr(
                'Loading Spotify account…',
                'Spotify-Konto wird geladen …',
              ),
              message: tr(
                'MyCadence fetches your profile, playlists and favorites.',
                'MyCadence holt dein Profil, deine Playlists und deine Favoriten.',
              ),
            ),
          );
        } else {
          addBox(
            _ConnectCard(
              clientIdController: _clientIdController,
              clientIdFocus: _clientIdFocus,
              savedClientId: spotify.clientId,
              error: spotify.error,
              hasStoredSession: spotify.hasStoredSession,
              onConnect: _connect,
              onRetry: () => unawaited(spotify.reloadAccount()),
              onForget: () => unawaited(spotify.forgetClientId()),
            ),
            bottom: 36,
          );
        }

        slivers.addAll(_extraSlivers);
        return CustomScrollView(
          key: const PageStorageKey<String>('spotify-scroll'),
          slivers: slivers,
        );
      },
    );
  }

  void _addPlaylistsTab(
    SpotifyController spotify, {
    required double contentWidth,
    required double horizontal,
    required void Function(Widget child) addBox,
    required void Function(Widget child, {bool fill}) addStatus,
  }) {
    if (spotify.playlists.isEmpty) {
      addStatus(
        _StatusView(
          icon: Icons.queue_music_rounded,
          title: tr('No playlists found', 'Keine Playlists gefunden'),
          message: tr(
            'Your Spotify account has no playlists that MyCadence can read. Create a playlist in Spotify or follow one.',
            'In deinem Spotify-Konto gibt es keine Playlists, die MyCadence lesen darf. Lege in Spotify eine Playlist an oder folge einer anderen.',
          ),
          actionLabel: tr('Refresh', 'Aktualisieren'),
          actionIcon: Icons.refresh_rounded,
          onAction: () => unawaited(spotify.reloadAccount()),
        ),
      );
      return;
    }
    final columns = gridColumnsFor(contentWidth);
    final itemWidth = gridItemWidthFor(contentWidth, columns);
    final slivers = <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 0),
        sliver: SliverToBoxAdapter(
          child: SectionHeader(
            title: tr('Your playlists', 'Deine Playlists'),
            subtitle: trPlural(
              spotify.playlists.length,
              '{count} playlist · tap to open',
              '{count} playlists · tap to open',
              '{count} Playlist · antippen zum Öffnen',
              '{count} Playlists · antippen zum Öffnen',
              <String, Object?>{'count': spotify.playlists.length},
            ),
          ),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 14)),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 12),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: itemWidth + 62,
            crossAxisSpacing: kGridSpacing,
            mainAxisSpacing: 22,
          ),
          delegate: SliverChildBuilderDelegate((context, index) {
            final playlist = spotify.playlists[index];
            return _SpotifyPlaylistCard(
              playlist: playlist,
              onOpen: () => unawaited(spotify.openPlaylist(playlist)),
              onPlay: () => unawaited(spotify.playPlaylist(playlist)),
            );
          }, childCount: spotify.playlists.length),
        ),
      ),
    ];
    if (spotify.playlistsHasMore) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 36),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: PillButton(
                label: spotify.loadingMorePlaylists
                    ? tr('Loading…', 'Lädt …')
                    : tr('Load more playlists', 'Mehr Playlists laden'),
                icon: Icons.expand_more_rounded,
                dense: true,
                primary: false,
                onPressed: spotify.loadingMorePlaylists
                    ? null
                    : () => unawaited(spotify.loadMorePlaylists()),
              ),
            ),
          ),
        ),
      );
    } else {
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 36)));
    }
    // The grid uses its own spacing; append directly to the scroll view.
    _extraSlivers = slivers;
  }

  // Slivers built by the tab helpers, appended in the build method.
  List<Widget> _extraSlivers = const <Widget>[];

  void _addLikedTab(
    SpotifyController spotify, {
    required bool narrow,
    required double horizontal,
    required double listInset,
    required void Function(Widget child) addBox,
    required void Function(Widget child, {bool fill}) addStatus,
  }) {
    if (spotify.likedTracks.isEmpty) {
      addStatus(
        _StatusView(
          icon: Icons.favorite_border_rounded,
          title: tr('No saved tracks', 'Keine gespeicherten Titel'),
          message: tr(
            'Tap the heart on tracks in Spotify. They will show up here as favorites.',
            'Tippe in Spotify bei Titeln auf das Herz. Sie erscheinen dann hier als Favoriten.',
          ),
          actionLabel: tr('Refresh', 'Aktualisieren'),
          actionIcon: Icons.refresh_rounded,
          onAction: () => unawaited(spotify.reloadAccount()),
        ),
      );
      return;
    }
    _trackList(
      spotify,
      tracks: spotify.likedTracks,
      title: tr('Your favorites', 'Deine Favoriten'),
      subtitle: spotify.likedHasMore
          ? trPlural(
              spotify.likedTracks.length,
              '{count} track · more available',
              '{count} tracks · more available',
              '{count} Titel · weitere verfügbar',
              '{count} Titel · weitere verfügbar',
              <String, Object?>{'count': spotify.likedTracks.length},
            )
          : trPlural(
              spotify.likedTracks.length,
              '{count} track',
              '{count} tracks',
              '{count} Titel',
              '{count} Titel',
              <String, Object?>{'count': spotify.likedTracks.length},
            ),
      hasMore: spotify.likedHasMore,
      loadingMore: spotify.loadingMoreLiked,
      onLoadMore: () => unawaited(spotify.loadMoreLiked()),
      narrow: narrow,
      horizontal: horizontal,
      listInset: listInset,
    );
  }

  void _addSearchTab(
    SpotifyController spotify, {
    required bool narrow,
    required double horizontal,
    required double listInset,
    required void Function(Widget child) addBox,
    required void Function(Widget child, {bool fill}) addStatus,
  }) {
    addBox(
      _SearchRow(
        controller: _searchController,
        focusNode: _searchFocus,
        searching: spotify.searching,
        onSubmitted: _submitSearch,
        onClear: _clearSearch,
      ),
    );
    if (spotify.searching) {
      addStatus(
        _StatusView(
          icon: Icons.search_rounded,
          spinner: true,
          title: tr('Searching Spotify…', 'Spotify wird durchsucht …'),
          message: trf(
            'Looking for “{query}”.',
            'Die Suche nach „{query}“ läuft.',
            <String, Object?>{'query': spotify.searchQuery},
          ),
        ),
      );
      return;
    }
    final error = spotify.searchError;
    if (error != null) {
      addBox(
        _NoticeBanner(
          text: error,
          isError: true,
          actionLabel: tr('Try again', 'Erneut versuchen'),
          onAction: spotify.retrySearch,
        ),
      );
      return;
    }
    if (!spotify.hasSearched) {
      addStatus(
        _StatusView(
          icon: Icons.search_rounded,
          title: tr('Search Spotify for tracks', 'Titel auf Spotify suchen'),
          message: tr(
            'Search for songs, artists or albums. You can play every result on Spotify or look it up in your MyCadence library.',
            'Suche nach Songs, Künstlern oder Alben. Jeden Treffer kannst du auf Spotify abspielen oder in deiner MyCadence-Bibliothek suchen.',
          ),
        ),
        fill: false,
      );
      return;
    }
    if (spotify.searchResults.isEmpty) {
      addStatus(
        _StatusView(
          icon: Icons.music_off_rounded,
          title: tr('No tracks found', 'Keine Titel gefunden'),
          message: trf(
            'Spotify returned no results for “{query}”. Try another word.',
            'Für „{query}“ hat Spotify keine Treffer geliefert. Versuche einen anderen Begriff.',
            <String, Object?>{'query': spotify.searchQuery},
          ),
        ),
        fill: false,
      );
      return;
    }
    _trackList(
      spotify,
      tracks: spotify.searchResults,
      title: tr('Results', 'Treffer'),
      subtitle: trPlural(
        spotify.searchResults.length,
        '{count} track for “{query}”',
        '{count} tracks for “{query}”',
        '{count} Titel für „{query}“',
        '{count} Titel für „{query}“',
        <String, Object?>{
          'count': spotify.searchResults.length,
          'query': spotify.searchQuery,
        },
      ),
      hasMore: spotify.searchHasMore,
      loadingMore: spotify.loadingMoreSearch,
      onLoadMore: () => unawaited(spotify.loadMoreSearch()),
      narrow: narrow,
      horizontal: horizontal,
      listInset: listInset,
    );
  }

  void _addPlaylistDetail(
    SpotifyController spotify,
    SpotifyPlaylist playlist, {
    required bool narrow,
    required double horizontal,
    required double listInset,
    required void Function(Widget child) addBox,
  }) {
    final slivers = <Widget>[];
    void detailBox(Widget child, {double bottom = 16}) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, bottom),
          sliver: SliverToBoxAdapter(child: child),
        ),
      );
    }

    final tracks = spotify.playlistTracks;
    // The API total stays correct while only the first page is loaded.
    final count = playlist.trackCount > 0 ? playlist.trackCount : tracks.length;
    final meta = <String>[
      trPlural(
        count,
        '{count} track',
        '{count} tracks',
        '{count} Titel',
        '{count} Titel',
        <String, Object?>{'count': count},
      ),
      if (playlist.ownerName.isNotEmpty) playlist.ownerName,
    ].join(' · ');
    final coverSize = narrow ? 96.0 : 140.0;

    detailBox(
      Row(
        children: <Widget>[
          AppIconButton(
            key: const Key('spotify-back-button'),
            icon: Icons.arrow_back_rounded,
            tooltip: tr('Back', 'Zurück'),
            onPressed: spotify.closePlaylist,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('Back to your playlists', 'Zurück zu deinen Playlists'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.small.copyWith(color: AppColors.textDim),
            ),
          ),
        ],
      ),
      bottom: 12,
    );

    detailBox(
      _SpotifyPanel(
        padding: EdgeInsets.all(narrow ? 16 : 20),
        child: narrow
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _playlistCover(coverSize, playlist),
                      const SizedBox(width: 14),
                      Expanded(child: _playlistInfo(playlist, meta)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _playlistActions(spotify, playlist),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _playlistCover(coverSize, playlist),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _playlistInfo(playlist, meta),
                        const SizedBox(height: 16),
                        _playlistActions(spotify, playlist),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      bottom: 20,
    );

    final error = spotify.playlistError;
    if (spotify.playlistLoading) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
          sliver: SliverToBoxAdapter(
            child: _StatusView(
              icon: Icons.queue_music_rounded,
              spinner: true,
              title: tr('Loading tracks…', 'Titel werden geladen …'),
              message: tr(
                'MyCadence fetches the tracks of this playlist from Spotify.',
                'MyCadence holt die Titel dieser Playlist von Spotify.',
              ),
            ),
          ),
        ),
      );
    } else if (error != null) {
      detailBox(
        _NoticeBanner(
          text: error,
          isError: true,
          actionLabel: tr('Try again', 'Erneut versuchen'),
          onAction: () => unawaited(spotify.retryPlaylist()),
        ),
        bottom: 36,
      );
    } else if (tracks.isEmpty) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(24, 4, 24, 48),
          sliver: SliverToBoxAdapter(
            child: _StatusView(
              icon: Icons.music_off_rounded,
              title: tr('No playable tracks', 'Keine abspielbaren Titel'),
              message: tr(
                'This playlist has no tracks that MyCadence can show or play. Local files and podcast episodes are skipped.',
                'Diese Playlist enthält keine Titel, die MyCadence anzeigen oder abspielen kann. Lokale Dateien und Podcast-Folgen werden übersprungen.',
              ),
            ),
          ),
        ),
      );
    } else {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 0),
          sliver: SliverToBoxAdapter(
            child: SectionHeader(
              title: tr('Tracks', 'Titel'),
              subtitle: spotify.playlistHasMore
                  ? trf(
                      '{count} loaded · more available',
                      '{count} geladen · weitere verfügbar',
                      <String, Object?>{'count': tracks.length},
                    )
                  : trPlural(
                      tracks.length,
                      '{count} track',
                      '{count} tracks',
                      '{count} Titel',
                      '{count} Titel',
                      <String, Object?>{'count': tracks.length},
                    ),
            ),
          ),
        ),
      );
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 10)));
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(listInset, 0, listInset, 10),
          sliver: SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _trackTile(
                spotify,
                tracks[index],
                index + 1,
                narrow,
                queue: tracks,
              ),
            ),
          ),
        ),
      );
      if (spotify.playlistHasMore) {
        slivers.add(
          SliverPadding(
            padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 36),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: PillButton(
                  label: spotify.loadingMorePlaylist
                      ? tr('Loading…', 'Lädt …')
                      : tr('Load more tracks', 'Mehr Titel laden'),
                  icon: Icons.expand_more_rounded,
                  dense: true,
                  primary: false,
                  onPressed: spotify.loadingMorePlaylist
                      ? null
                      : () => unawaited(spotify.loadMorePlaylistTracks()),
                ),
              ),
            ),
          ),
        );
      } else {
        slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 36)));
      }
    }
    _extraSlivers = slivers;
  }

  Widget _playlistCover(double size, SpotifyPlaylist playlist) {
    return SizedBox(
      width: size,
      height: size,
      child: CoverArt(
        seed: playlist.coverSeed,
        imageUrl: playlist.imageUrl,
        borderRadius: BorderRadius.circular(16),
      ),
    );
  }

  Widget _playlistInfo(SpotifyPlaylist playlist, String meta) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(tr('PLAYLIST', 'WIEDERGABELISTE'), style: AppText.label),
        const SizedBox(height: 6),
        Text(
          playlist.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.title,
        ),
        if (playlist.description.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            playlist.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppText.small,
          ),
        ],
        const SizedBox(height: 8),
        Text(meta, style: AppText.smallStrong),
      ],
    );
  }

  Widget _playlistActions(SpotifyController spotify, SpotifyPlaylist playlist) {
    final empty = spotify.playlistTracks.isEmpty && playlist.trackCount == 0;
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: <Widget>[
        PillButton(
          label: tr('Play on Spotify', 'Auf Spotify abspielen'),
          icon: Icons.play_arrow_rounded,
          dense: true,
          onPressed: spotify.commandBusy || empty
              ? null
              : () => unawaited(spotify.playPlaylist(playlist)),
        ),
        PillButton(
          label: tr('Search in MyCadence', 'In MyCadence suchen'),
          icon: Icons.search_rounded,
          dense: true,
          primary: false,
          onPressed: () => _searchInMyCadence(
            SpotifyTrack(
              id: playlist.id,
              uri: playlist.uri,
              title: playlist.name,
              artists: playlist.ownerName.isEmpty
                  ? const <String>[]
                  : <String>[playlist.ownerName],
              album: '',
              duration: Duration.zero,
            ),
          ),
        ),
        PillButton(
          key: const ValueKey<String>('spotify-save-local'),
          label: _savingPlaylist
              ? tr('Saving…', 'Speichert …')
              : tr(
                  'Save as MyCadence playlist',
                  'Als MyCadence-Liste speichern',
                ),
          icon: Icons.playlist_add_rounded,
          dense: true,
          primary: false,
          onPressed: _savingPlaylist || spotify.playlistLoading || empty
              ? null
              : () => unawaited(_saveAsMyCadencePlaylist(spotify, playlist)),
        ),
      ],
    );
  }

  void _trackList(
    SpotifyController spotify, {
    required List<SpotifyTrack> tracks,
    required String title,
    required String subtitle,
    required bool hasMore,
    required bool loadingMore,
    required VoidCallback onLoadMore,
    required bool narrow,
    required double horizontal,
    required double listInset,
  }) {
    final slivers = <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 0),
        sliver: SliverToBoxAdapter(
          child: SectionHeader(title: title, subtitle: subtitle),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(listInset, 0, listInset, 10),
        sliver: SliverList.builder(
          itemCount: tracks.length,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _trackTile(
              spotify,
              tracks[index],
              index + 1,
              narrow,
              queue: tracks,
            ),
          ),
        ),
      ),
    ];
    if (hasMore) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 36),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: PillButton(
                label: loadingMore
                    ? tr('Loading…', 'Lädt …')
                    : tr('Load more', 'Mehr laden'),
                icon: Icons.expand_more_rounded,
                dense: true,
                primary: false,
                onPressed: loadingMore ? null : onLoadMore,
              ),
            ),
          ),
        ),
      );
    } else {
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 36)));
    }
    _extraSlivers = slivers;
  }

  Widget _trackTile(
    SpotifyController spotify,
    SpotifyTrack track,
    int index,
    bool narrow, {
    List<SpotifyTrack>? queue,
  }) {
    final current = spotify.playback?.track;
    final active = current != null && current.uri == track.uri;
    final playing = active && (spotify.playback?.isPlaying ?? false);
    return _SpotifyTrackTile(
      key: ValueKey<String>('spotify-track-${track.uri}'),
      track: track,
      index: index,
      active: active,
      playing: playing,
      narrow: narrow,
      busy: spotify.commandBusy,
      onPlay: () => unawaited(spotify.playTrack(track, queue: queue)),
      onPause: () => unawaited(spotify.pausePlayback()),
      onSearch: () => _searchInMyCadence(track),
    );
  }
}

class _SetupCard extends StatelessWidget {
  const _SetupCard({
    required this.clientIdController,
    required this.clientIdFocus,
    required this.error,
    required this.onConnect,
    required this.onCopyRedirect,
  });

  final TextEditingController clientIdController;
  final FocusNode clientIdFocus;
  final String? error;
  final ValueChanged<String> onConnect;
  final VoidCallback onCopyRedirect;

  @override
  Widget build(BuildContext context) {
    return _SpotifyPanel(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _iconCircle(Icons.headphones_rounded),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('Connect Spotify', 'Spotify verbinden'),
                      style: AppText.title.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'One-time setup – takes about two minutes.',
                        'Einmalig einrichten – dauert etwa zwei Minuten.',
                      ),
                      style: AppText.small,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SetupStep(
            number: 1,
            child: Text(
              tr(
                'Open developer.spotify.com/dashboard, sign in with your Spotify account and create a new app.',
                'Öffne developer.spotify.com/dashboard, melde dich mit deinem Spotify-Konto an und lege eine neue App an.',
              ),
              style: AppText.body.copyWith(fontSize: 13.5),
            ),
          ),
          const SizedBox(height: 12),
          _SetupStep(
            number: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr(
                    'In the app, add this address under “Redirect URIs”:',
                    'Trage in der App unter „Redirect URIs“ diese Adresse ein:',
                  ),
                  style: AppText.body.copyWith(fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: SelectableText(
                          kSpotifyRedirectUri,
                          style: AppText.smallStrong.copyWith(
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      AppIconButton(
                        key: const Key('spotify-copy-redirect-button'),
                        icon: Icons.copy_rounded,
                        tooltip: tr(
                          'Copy redirect URI',
                          'Redirect-URI kopieren',
                        ),
                        size: 34,
                        iconSize: 17,
                        onPressed: onCopyRedirect,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SetupStep(
            number: 3,
            child: Text(
              tr(
                'Copy the Client ID from the app settings and paste it here. MyCadence does not need a client secret.',
                'Kopiere die Client-ID aus den App-Einstellungen und füge sie hier ein. Ein Client-Secret braucht MyCadence nicht.',
              ),
              style: AppText.body.copyWith(fontSize: 13.5),
            ),
          ),
          const SizedBox(height: 20),
          if (error != null) ...<Widget>[
            _NoticeBanner(text: error!, isError: true),
            const SizedBox(height: 12),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: TextField(
              key: const Key('spotify-client-id-field'),
              controller: clientIdController,
              focusNode: clientIdFocus,
              onSubmitted: onConnect,
              style: const TextStyle(
                fontFamily: AppText.family,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
              cursorColor: AppColors.accent,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                hintText: tr(
                  'Client ID (32 hex characters)',
                  'Client-ID (32 Hex-Zeichen)',
                ),
                hintStyle: AppText.small.copyWith(color: AppColors.faint),
                prefixIcon: const Icon(
                  Icons.key_rounded,
                  size: 18,
                  color: AppColors.muted,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 42,
                  minHeight: 42,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: AppColors.accent.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          PillButton(
            key: const Key('spotify-connect-button'),
            label: tr('Save and connect', 'Speichern und verbinden'),
            icon: Icons.login_rounded,
            onPressed: () => onConnect(clientIdController.text),
          ),
        ],
      ),
    );
  }
}

class _SetupFootnote extends StatelessWidget {
  const _SetupFootnote();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.info_outline_rounded,
            size: 15,
            color: AppColors.faint,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr(
              'MyCadence uses the official Spotify Web API with your own free developer access. Sign-in runs in your browser via accounts.spotify.com; MyCadence stores only the Client ID and sign-in token on this computer. The app stays in Development Mode – there you can allow the Spotify accounts under “User Management” that may use MyCadence.',
              'MyCadence nutzt die offizielle Spotify-Web-API mit deinem eigenen kostenlosen Entwickler-Zugang. Deine Anmeldung läuft im Browser über accounts.spotify.com; MyCadence speichert nur Client-ID und Anmelde-Token auf diesem Computer. Die App bleibt im Entwicklungsmodus – dort kannst du unter „User Management“ die Spotify-Konten freigeben, die MyCadence nutzen dürfen.',
            ),
            style: AppText.small.copyWith(fontSize: 11.5),
          ),
        ),
      ],
    );
  }
}

class _ConnectCard extends StatelessWidget {
  const _ConnectCard({
    required this.clientIdController,
    required this.clientIdFocus,
    required this.savedClientId,
    required this.error,
    required this.hasStoredSession,
    required this.onConnect,
    required this.onRetry,
    required this.onForget,
  });

  final TextEditingController clientIdController;
  final FocusNode clientIdFocus;
  final String savedClientId;
  final String? error;
  final bool hasStoredSession;
  final ValueChanged<String> onConnect;
  final VoidCallback onRetry;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final canRetry = hasStoredSession && error != null;
    return _SpotifyPanel(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _iconCircle(Icons.headphones_rounded),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('Connect with Spotify', 'Mit Spotify verbinden'),
                      style: AppText.title.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'MyCadence shows your playlists, favorites and search and controls playback in the Spotify app on your device.',
                        'MyCadence zeigt deine Playlists, Favoriten und die Suche und steuert die Wiedergabe in der Spotify-App auf deinem Gerät.',
                      ),
                      style: AppText.small,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (error != null) ...<Widget>[
            const SizedBox(height: 16),
            _NoticeBanner(text: error!, isError: true),
          ],
          const SizedBox(height: 18),
          Text(
            tr('Client ID of your Spotify app', 'Client-ID deiner Spotify-App'),
            style: AppText.label.copyWith(color: AppColors.textDim),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: TextField(
              key: const Key('spotify-client-id-field'),
              controller: clientIdController,
              focusNode: clientIdFocus,
              onSubmitted: onConnect,
              style: const TextStyle(
                fontFamily: AppText.family,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
              cursorColor: AppColors.accent,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                hintText: tr(
                  'Client ID (32 hex characters)',
                  'Client-ID (32 Hex-Zeichen)',
                ),
                hintStyle: AppText.small.copyWith(color: AppColors.faint),
                prefixIcon: const Icon(
                  Icons.key_rounded,
                  size: 18,
                  color: AppColors.muted,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 42,
                  minHeight: 42,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: AppColors.accent.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (canRetry)
                PillButton(
                  key: const Key('spotify-retry-button'),
                  label: tr('Try again', 'Erneut versuchen'),
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
              PillButton(
                key: const Key('spotify-connect-button'),
                label: tr('Connect with Spotify', 'Mit Spotify verbinden'),
                icon: Icons.login_rounded,
                primary: !canRetry,
                onPressed: () => onConnect(clientIdController.text),
              ),
              if (savedClientId.isNotEmpty)
                TextLink(
                  key: const Key('spotify-forget-button'),
                  label: tr('Remove Client ID', 'Client-ID entfernen'),
                  onTap: onForget,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: AppColors.faint,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(
                    'MyCadence does not play Spotify tracks itself. The controls below use the active Spotify app on your phone, computer or speaker and require Spotify Premium; playlists, favorites and search also work with Spotify Free.',
                    'MyCadence spielt Spotify-Titel nicht selbst ab. Die Steuerung unten nutzt die aktive Spotify-App auf Handy, Computer oder Lautsprecher und braucht Spotify Premium; Playlists, Favoriten und Suche funktionieren auch mit Spotify Free.',
                  ),
                  style: AppText.small.copyWith(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpotifyPanel extends StatelessWidget {
  const _SpotifyPanel({
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppColors.surface.withValues(alpha: 0.78),
            AppColors.panelBottom.withValues(alpha: 0.9),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: child,
    );
  }
}

Widget _iconCircle(IconData icon) {
  return Container(
    width: 46,
    height: 46,
    decoration: BoxDecoration(
      color: AppColors.accent.withValues(alpha: 0.11),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 24, color: AppColors.accent),
  );
}

class _SetupStep extends StatelessWidget {
  const _SetupStep({required this.number, required this.child});

  final int number;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.accent,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: child),
      ],
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.text,
    required this.isError,
    this.onDismiss,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final bool isError;
  final VoidCallback? onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tone = isError ? AppColors.danger : AppColors.accent;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Icon(
            isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: tone,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppText.smallStrong.copyWith(
                color: AppColors.text,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(width: 8),
            PillButton(
              label: actionLabel!,
              icon: Icons.refresh_rounded,
              dense: true,
              primary: false,
              onPressed: onAction,
            ),
          ],
          if (onDismiss != null) ...<Widget>[
            const SizedBox(width: 4),
            AppIconButton(
              icon: Icons.close_rounded,
              tooltip: tr('Dismiss notice', 'Hinweis schließen'),
              size: 30,
              iconSize: 16,
              onPressed: onDismiss,
            ),
          ],
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.profile,
    required this.planKnown,
    required this.freePlan,
    required this.busy,
    required this.refreshing,
    required this.onRefresh,
    required this.onDisconnect,
  });

  final SpotifyProfile profile;

  /// True when Spotify named the plan (premium or free).
  final bool planKnown;

  /// True when the account is known to be on Spotify Free.
  final bool freePlan;
  final bool busy;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return _SpotifyPanel(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 48,
            height: 48,
            child: CoverArt(
              seed: 'spotify-avatar:${profile.id}',
              imageUrl: profile.imageUrl,
              borderRadius: BorderRadius.circular(9999),
              adaptShape: false,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  trf(
                    'Connected as {name}',
                    'Verbunden als {name}',
                    <String, Object?>{'name': profile.displayName},
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    // Spotify leaves the plan out for Development Mode apps
                    // since February 2026: show no badge until it is known.
                    if (planKnown || freePlan)
                      MetaBadge(
                        label: freePlan ? 'Spotify Free' : 'Spotify Premium',
                        icon: freePlan
                            ? Icons.person_outline_rounded
                            : Icons.workspace_premium_rounded,
                        foreground: freePlan
                            ? AppColors.textDim
                            : AppColors.accent,
                        background: AppColors.surface,
                      ),
                    Text(
                      freePlan
                          ? tr(
                              'Playback control requires Premium',
                              'Wiedergabe-Steuerung braucht Premium',
                            )
                          : tr(
                              'Playback controllable on your devices',
                              'Wiedergabe auf deinen Geräten steuerbar',
                            ),
                      style: AppText.small.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppIconButton(
            key: const Key('spotify-refresh-button'),
            icon: refreshing ? Icons.sync_rounded : Icons.refresh_rounded,
            tooltip: tr('Refresh', 'Aktualisieren'),
            onPressed: refreshing || busy ? null : onRefresh,
          ),
          const SizedBox(width: 4),
          PillButton(
            key: const Key('spotify-disconnect-button'),
            label: tr('Sign out', 'Abmelden'),
            icon: Icons.logout_rounded,
            dense: true,
            primary: false,
            onPressed: busy ? null : onDisconnect,
          ),
        ],
      ),
    );
  }
}

class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({
    required this.spotify,
    required this.playback,
    required this.devices,
    required this.selectedDeviceId,
    required this.freePlan,
    required this.busy,
    required this.narrow,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    required this.onTransfer,
  });

  final SpotifyController spotify;
  final SpotifyPlayback? playback;
  final List<SpotifyDevice> devices;

  /// Device the next play starts on: the active device or the one picked in
  /// the device list while nothing is playing.
  final String? selectedDeviceId;

  /// True when the account is known to be on Spotify Free.
  final bool freePlan;
  final bool busy;
  final bool narrow;
  final VoidCallback onToggle;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<SpotifyDevice> onTransfer;

  @override
  Widget build(BuildContext context) {
    final current = playback;
    final track = current?.track;
    final device = current?.device;
    final Widget body;
    if (current == null || track == null) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _iconCircle(Icons.speaker_group_rounded),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr(
                    'Nothing is playing on Spotify',
                    'Nichts läuft auf Spotify',
                  ),
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: 4),
                Text(
                  devices.isEmpty
                      ? tr(
                          'No Spotify device found. Open the Spotify app on your phone or computer, then press play here.',
                          'Kein Spotify-Gerät gefunden. Öffne die Spotify-App auf deinem Handy oder Computer und drücke dann hier auf Abspielen.',
                        )
                      : tr(
                          'Press play to start Spotify on your device. MyCadence shows the track here and can control it.',
                          'Drücke Abspielen, um Spotify auf deinem Gerät zu starten. MyCadence zeigt den Titel dann hier an und kann ihn steuern.',
                        ),
                  style: AppText.small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          PlayCircleButton(
            key: const Key('spotify-toggle-button'),
            playing: false,
            size: 46,
            tooltip: tr('Play', 'Abspielen'),
            onPressed: busy ? null : onToggle,
          ),
        ],
      );
    } else {
      final playing = current.isPlaying;
      final coverSize = narrow ? 56.0 : 72.0;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              NowPlayingCoverButton(
                seed: track.coverSeed,
                imageUrl: track.coverUrl,
                size: coverSize,
                radius: BorderRadius.circular(12),
                adaptShape: false,
                source: PlaybackSource.spotify,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      playing
                          ? tr('PLAYING ON SPOTIFY', 'LÄUFT AUF SPOTIFY')
                          : tr('PAUSED ON SPOTIFY', 'PAUSIERT AUF SPOTIFY'),
                      style: AppText.label.copyWith(
                        color: playing ? AppColors.accent : AppColors.muted,
                        fontSize: 10.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(fontSize: 16),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artistLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.small.copyWith(
                        color: AppColors.textDim,
                        fontSize: 12.5,
                      ),
                    ),
                    if (track.album.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        track.album,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.small.copyWith(fontSize: 11.5),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AppIconButton(
                key: const Key('spotify-previous-button'),
                icon: Icons.skip_previous_rounded,
                tooltip: tr('Previous track', 'Vorheriger Titel'),
                onPressed: busy ? null : onPrevious,
              ),
              const SizedBox(width: 4),
              PlayCircleButton(
                key: const Key('spotify-toggle-button'),
                playing: playing,
                size: 46,
                tooltip: playing ? 'Pause' : tr('Play', 'Abspielen'),
                onPressed: busy ? null : onToggle,
              ),
              const SizedBox(width: 4),
              AppIconButton(
                key: const Key('spotify-next-button'),
                icon: Icons.skip_next_rounded,
                tooltip: tr('Next track', 'Nächster Titel'),
                onPressed: busy ? null : onNext,
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: current.progressRatio,
              minHeight: 4,
              color: AppColors.accent,
              backgroundColor: AppColors.surfaceHigh,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Text(formatClock(current.progress), style: AppText.time),
              const Spacer(),
              Text(
                formatClock(
                  current.duration > Duration.zero
                      ? current.duration
                      : track.duration,
                ),
                style: AppText.time,
              ),
            ],
          ),
          if (device != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              trf(
                'Device: {device} ({type})',
                'Gerät: {device} ({type})',
                <String, Object?>{
                  'device': device.name,
                  'type': device.typeLabel,
                },
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.small.copyWith(fontSize: 11.5),
            ),
          ],
          if (spotify.canSetVolume) ...<Widget>[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: SpotifyVolumeSlider(
                key: const ValueKey<String>('spotify-card-volume'),
                spotify: spotify,
                showValue: true,
              ),
            ),
          ] else if (device != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              tr(
                'The volume cannot be changed on this Spotify device.',
                'Die Lautstärke lässt sich auf diesem Spotify-Gerät nicht ändern.',
              ),
              style: AppText.small.copyWith(fontSize: 11.5),
            ),
          ],
        ],
      );
    }

    return _SpotifyPanel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          body,
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(
                devices.isEmpty
                    ? tr('Spotify devices', 'Spotify-Geräte')
                    : tr('Change device', 'Gerät wechseln'),
                style: AppText.label.copyWith(color: AppColors.textDim),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: devices.isEmpty
                    ? Text(
                        tr(
                          'No device found. Open the Spotify app on your phone or computer.',
                          'Kein Gerät gefunden. Öffne die Spotify-App auf Handy oder Computer.',
                        ),
                        style: AppText.small.copyWith(fontSize: 11.5),
                      )
                    : Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final item in devices)
                            Tooltip(
                              message: item.isActive
                                  ? trf(
                                      '{type}: {name} · active',
                                      '{type}: {name} · aktiv',
                                      <String, Object?>{
                                        'type': item.typeLabel,
                                        'name': item.name,
                                      },
                                    )
                                  : trf(
                                      'Switch playback to {name}',
                                      'Wiedergabe auf {name} umschalten',
                                      <String, Object?>{'name': item.name},
                                    ),
                              child: FilterPill(
                                label: item.isActive
                                    ? trf(
                                        '{name} · active',
                                        '{name} · aktiv',
                                        <String, Object?>{'name': item.name},
                                      )
                                    : item.name,
                                selected:
                                    item.isActive ||
                                    item.id == selectedDeviceId,
                                onTap: () {
                                  if (!busy) onTransfer(item);
                                },
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
          if (freePlan) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              tr(
                'With Spotify Free you can use playlists, favorites and search. To play and pause you need Spotify Premium.',
                'Mit Spotify Free kannst du Playlists, Favoriten und die Suche nutzen. Zum Abspielen und Pausieren brauchst du Spotify Premium.',
              ),
              style: AppText.small.copyWith(fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _SpotifyPlaylistCard extends StatelessWidget {
  const _SpotifyPlaylistCard({
    required this.playlist,
    required this.onOpen,
    required this.onPlay,
  });

  final SpotifyPlaylist playlist;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final radius = AppLook.circular(16);
    return Semantics(
      button: true,
      label: trf(
        'Open Spotify playlist {name}',
        'Spotify-Playlist {name} öffnen',
        <String, Object?>{'name': playlist.name},
      ),
      child: HoverBuilder(
        builder: (context, hovered) {
          return Material(
            color: Colors.transparent,
            borderRadius: radius,
            clipBehavior: Clip.none,
            child: InkWell(
              borderRadius: radius,
              onTap: onOpen,
              hoverColor: Colors.transparent,
              focusColor: Colors.white.withValues(alpha: 0.07),
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        AnimatedScale(
                          scale: hovered ? 1.018 : 1,
                          duration: AppMotion.duration(180),
                          curve: Curves.easeOut,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: radius,
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: hovered ? 0.42 : 0.26,
                                  ),
                                  blurRadius: hovered ? 26 : 18,
                                  offset: const Offset(0, 10),
                                  spreadRadius: -8,
                                ),
                              ],
                            ),
                            child: CoverArt(
                              seed: playlist.coverSeed,
                              imageUrl: playlist.imageUrl,
                              borderRadius: radius,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: IgnorePointer(
                            ignoring: !hovered,
                            child: AnimatedOpacity(
                              opacity: hovered ? 1 : 0,
                              duration: AppMotion.duration(150),
                              child: AnimatedSlide(
                                offset: hovered
                                    ? Offset.zero
                                    : const Offset(0, 0.16),
                                duration: AppMotion.duration(160),
                                curve: Curves.easeOut,
                                child: PlayCircleButton(
                                  playing: false,
                                  size: 42,
                                  tooltip: trf(
                                    'Play {name} on Spotify',
                                    '{name} auf Spotify abspielen',
                                    <String, Object?>{'name': playlist.name},
                                  ),
                                  onPressed: playlist.trackCount == 0
                                      ? null
                                      : onPlay,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.cardTitle,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    playlist.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SpotifyTrackTile extends StatelessWidget {
  const _SpotifyTrackTile({
    super.key,
    required this.track,
    required this.index,
    required this.active,
    required this.playing,
    required this.narrow,
    required this.busy,
    required this.onPlay,
    required this.onPause,
    required this.onSearch,
  });

  final SpotifyTrack track;
  final int index;
  final bool active;
  final bool playing;
  final bool narrow;
  final bool busy;
  final VoidCallback onPlay;
  final VoidCallback onPause;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final subtitle = narrow || track.album.isEmpty
        ? track.artistLine
        : '${track.artistLine} · ${track.album}';
    return HoverBuilder(
      builder: (context, hovered) {
        return AnimatedContainer(
          duration: AppMotion.duration(130),
          decoration: BoxDecoration(
            color: active
                ? AppColors.accent.withValues(alpha: 0.075)
                : hovered
                ? Colors.white.withValues(alpha: 0.05)
                : AppColors.surface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? AppColors.accent.withValues(alpha: 0.2)
                  : hovered
                  ? AppColors.line.withValues(alpha: 0.7)
                  : AppColors.lineSoft.withValues(alpha: 0.7),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: busy ? null : onPlay,
              hoverColor: Colors.transparent,
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 24,
                      child: Text(
                        '$index',
                        textAlign: TextAlign.center,
                        style: AppText.time.copyWith(
                          color: active ? AppColors.accent : AppColors.faint,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: CoverArt(
                        seed: track.coverSeed,
                        imageUrl: track.coverUrl,
                        borderRadius: BorderRadius.circular(10),
                        adaptShape: false,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              if (track.explicit) ...<Widget>[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceHigh,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'E',
                                    style: TextStyle(
                                      fontFamily: AppText.family,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Expanded(
                                child: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.bodyStrong.copyWith(
                                    fontSize: 14.5,
                                    color: active
                                        ? AppColors.accent
                                        : AppColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.small.copyWith(
                              color: AppColors.textDim,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(formatDuration(track.duration), style: AppText.time),
                    const SizedBox(width: 4),
                    AppIconButton(
                      icon: Icons.search_rounded,
                      tooltip: tr('Search in MyCadence', 'In MyCadence suchen'),
                      size: 36,
                      iconSize: 18,
                      onPressed: onSearch,
                    ),
                    const SizedBox(width: 2),
                    AppIconButton(
                      icon: active && playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      tooltip: active && playing
                          ? 'Pause'
                          : tr('Play on Spotify', 'Auf Spotify abspielen'),
                      size: 36,
                      iconSize: 20,
                      background: active ? AppColors.accent : AppColors.surface,
                      color: active ? AppColors.accentInk : AppColors.textDim,
                      onPressed: busy
                          ? null
                          : (active && playing ? onPause : onPlay),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.controller,
    required this.focusNode,
    required this.searching,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool searching;
  final VoidCallback onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(color: AppColors.lineSoft),
            ),
            child: TextField(
              key: const Key('spotify-search-field'),
              controller: controller,
              focusNode: focusNode,
              onSubmitted: (_) => onSubmitted(),
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                fontFamily: AppText.family,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
              cursorColor: AppColors.accent,
              cursorWidth: 1.6,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 13),
                hintText: tr(
                  'Search tracks, artists or albums on Spotify',
                  'Titel, Künstler oder Album auf Spotify suchen',
                ),
                hintStyle: AppText.small.copyWith(
                  color: AppColors.faint,
                  fontSize: 13.5,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: AppColors.muted,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                suffixIcon: controller.text.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: AppIconButton(
                          icon: Icons.close_rounded,
                          tooltip: tr('Clear search', 'Suche leeren'),
                          size: 30,
                          iconSize: 16,
                          onPressed: onClear,
                        ),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 0,
                  minHeight: 0,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        PillButton(
          label: searching
              ? tr('Searching…', 'Sucht …')
              : tr('Search', 'Suchen'),
          icon: Icons.search_rounded,
          onPressed: searching ? null : onSubmitted,
        ),
      ],
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.icon,
    required this.title,
    required this.message,
    this.spinner = false,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool spinner;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 64),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: spinner
                    ? Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: AppColors.accent,
                          ),
                        ),
                      )
                    : Icon(icon, size: 28, color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              Text(title, textAlign: TextAlign.center, style: AppText.title),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center, style: AppText.small),
              if (actionLabel != null && onAction != null) ...<Widget>[
                const SizedBox(height: 20),
                PillButton(
                  label: actionLabel!,
                  icon: actionIcon ?? Icons.refresh_rounded,
                  dense: true,
                  primary: false,
                  onPressed: onAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
