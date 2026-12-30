import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../../state/playlist_controller.dart';
import '../widgets/add_to_playlist_button.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import 'layout_utils.dart';

/// All playlists with actions to create one or import an M3U file.
class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  Future<void> _createPlaylist(BuildContext context) async {
    final controller = context.read<PlaylistController>();
    final navigation = context.read<NavigationController>();
    final name = await showPlaylistNameDialog(context);
    if (name == null || !context.mounted) return;
    final playlist = await controller.create(name);
    if (playlist == null || !context.mounted) return;
    navigation.openPlaylist(playlist.id);
  }

  Future<void> _importM3u(BuildContext context) async {
    final controller = context.read<PlaylistController>();
    final library = context.read<LibraryController>();
    final navigation = context.read<NavigationController>();
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: tr('Import M3U file', 'M3U-Datei importieren'),
        type: FileType.custom,
        allowedExtensions: <String>['m3u', 'm3u8'],
      );
      if (file == null) return;
      final path =
          file.path ??
          (file.uri.scheme == 'file' ? file.uri.toFilePath() : null);
      if (path == null || path.trim().isEmpty) {
        if (context.mounted) {
          showAppSnack(
            context,
            tr(
              'The M3U file could not be opened.',
              'Die M3U-Datei konnte nicht geöffnet werden.',
            ),
            error: true,
          );
        }
        return;
      }
      final result = await controller.importM3uFile(
        path,
        libraryTracks: library.tracks,
      );
      if (!context.mounted) return;
      final imported = result.playlist;
      if (imported == null) {
        showAppSnack(
          context,
          result.error ??
              tr(
                'The M3U file could not be imported.',
                'Die M3U-Datei konnte nicht importiert werden.',
              ),
          error: true,
        );
        return;
      }
      final skippedNote = result.skipped > 0
          ? ' ${trPlural(result.skipped, '{count} entry was not in your library.', '{count} entries were not in your library.', '{count} Eintrag war nicht in deiner Bibliothek.', '{count} Einträge waren nicht in deiner Bibliothek.', <String, Object?>{'count': result.skipped})}'
          : '';
      showAppSnack(
        context,
        trPlural(
          result.imported,
          'Imported “{name}” with {count} track.{skipped}',
          'Imported “{name}” with {count} tracks.{skipped}',
          '„{name}“ mit {count} Titel importiert.{skipped}',
          '„{name}“ mit {count} Titeln importiert.{skipped}',
          <String, Object?>{
            'name': imported.name,
            'count': result.imported,
            'skipped': skippedNote,
          },
        ),
      );
      navigation.openPlaylist(imported.id);
    } catch (_) {
      if (context.mounted) {
        showAppSnack(
          context,
          tr(
            'The M3U file could not be opened.',
            'Die M3U-Datei konnte nicht geöffnet werden.',
          ),
          error: true,
        );
      }
    }
  }

  void _play(BuildContext context, Playlist playlist, PlayerController player) {
    final controller = context.read<PlaylistController>();
    final library = context.read<LibraryController>();
    final tracks = controller.resolveTracks(playlist, library.trackByPath);
    if (tracks.isEmpty) {
      showAppSnack(
        context,
        tr(
          'This playlist has no playable tracks.',
          'In dieser Wiedergabeliste gibt es keine spielbaren Titel.',
        ),
      );
      return;
    }
    unawaited(player.playTracks(tracks));
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaylistController>();
    final library = context.watch<LibraryController>();
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();
    final playlists = controller.playlists;
    final totalTracks = playlists.fold<int>(
      0,
      (sum, playlist) => sum + playlist.tracks.length,
    );
    final subtitle = playlists.isEmpty
        ? tr('No playlists yet', 'Noch keine Wiedergabelisten')
        : trf(
            '{playlists} · {tracks}',
            '{playlists} · {tracks}',
            <String, Object?>{
              'playlists': trPlural(
                playlists.length,
                '{count} playlist',
                '{count} playlists',
                '{count} Wiedergabeliste',
                '{count} Wiedergabelisten',
                <String, Object?>{'count': playlists.length},
              ),
              'tracks': trPlural(
                totalTracks,
                '{count} track',
                '{count} tracks',
                '{count} Titel',
                '{count} Titel',
                <String, Object?>{'count': totalTracks},
              ),
            },
          );

    final actions = Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        PillButton(
          label: tr('New playlist', 'Neue Wiedergabeliste'),
          icon: Icons.add_rounded,
          dense: true,
          onPressed: () => unawaited(_createPlaylist(context)),
        ),
        PillButton(
          label: tr('Import M3U', 'M3U importieren'),
          icon: Icons.file_open_rounded,
          dense: true,
          primary: false,
          onPressed: () => unawaited(_importM3u(context)),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final columns = gridColumnsFor(contentWidth);
        final itemWidth = gridItemWidthFor(contentWidth, columns);
        final narrow = contentWidth < 760;

        return CustomScrollView(
          key: const PageStorageKey<String>('playlists-scroll'),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (narrow) ...<Widget>[
                      PageHeading(
                        title: tr('Playlists', 'Wiedergabelisten'),
                        subtitle: subtitle,
                      ),
                      const SizedBox(height: 16),
                      actions,
                    ] else
                      PageHeading(
                        title: tr('Playlists', 'Wiedergabelisten'),
                        subtitle: subtitle,
                        trailing: actions,
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            if (playlists.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 64),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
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
                            child: Icon(
                              Icons.queue_music_rounded,
                              size: 28,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            tr(
                              'No playlists yet',
                              'Noch keine Wiedergabelisten',
                            ),
                            style: AppText.title,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            tr(
                              'Create a new playlist or import an M3U file. Tracks get into your playlists through the “Add to playlist” icon.',
                              'Lege eine neue Liste an oder importiere eine M3U-Datei. Titel kommen über das Symbol „Zu Wiedergabeliste hinzufügen“ in deine Listen.',
                            ),
                            textAlign: TextAlign.center,
                            style: AppText.small,
                          ),
                          const SizedBox(height: 20),
                          PillButton(
                            label: tr(
                              'Create your first playlist',
                              'Erste Wiedergabeliste anlegen',
                            ),
                            icon: Icons.add_rounded,
                            dense: true,
                            onPressed: () =>
                                unawaited(_createPlaylist(context)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 36),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: itemWidth + 64,
                    crossAxisSpacing: kGridSpacing,
                    mainAxisSpacing: 24,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final playlist = playlists[index];
                    final tracks = controller.resolveTracks(
                      playlist,
                      library.trackByPath,
                    );
                    return _PlaylistCard(
                      playlist: playlist,
                      playable: tracks,
                      onOpen: () => navigation.openPlaylist(playlist.id),
                      onPlay: () => _play(context, playlist, player),
                    );
                  }, childCount: playlists.length),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.playable,
    required this.onOpen,
    required this.onPlay,
  });

  final Playlist playlist;
  final List<Track> playable;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final radius = AppLook.circular(16);
    final duration = playable.fold(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    final count = playlist.tracks.length;
    final meta = duration > Duration.zero
        ? trPlural(
            count,
            '{count} track · {duration}',
            '{count} tracks · {duration}',
            '{count} Titel · {duration}',
            '{count} Titel · {duration}',
            <String, Object?>{
              'count': count,
              'duration': formatTotalDuration(duration),
            },
          )
        : trPlural(
            count,
            '{count} track',
            '{count} tracks',
            '{count} Titel',
            '{count} Titel',
            <String, Object?>{'count': count},
          );

    return Semantics(
      button: true,
      label: trf(
        'Open playlist {name}',
        'Wiedergabeliste {name} öffnen',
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
                              seed: playlist.seed,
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
                                    'Play {name}',
                                    '{name} abspielen',
                                    <String, Object?>{'name': playlist.name},
                                  ),
                                  onPressed: playable.isEmpty ? null : onPlay,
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
                    meta,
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
