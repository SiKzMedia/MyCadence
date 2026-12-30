import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/album.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/album_card.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_row.dart';
import 'layout_utils.dart';

/// Greeting, quick picks, a row of albums and recent additions.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final columns = gridColumnsFor(contentWidth);
        final itemWidth = gridItemWidthFor(contentWidth, columns);
        final quickPicks = library.quickPickAlbums(
          limit: contentWidth >= 700 ? 6 : 4,
        );
        final albums = library.homeAlbums(limit: columns);
        final newest = library.newestTracks(limit: 5);
        final listInset = (horizontal - 10).clamp(8.0, 100.0);

        return CustomScrollView(
          key: const PageStorageKey<String>('home-scroll'),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      greetingForHour(DateTime.now().hour),
                      style: AppText.display,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      trPlural(
                        library.tracks.length,
                        '{count} track · {duration} · {size}',
                        '{count} tracks · {duration} · {size}',
                        '{count} Titel · {duration} · {size}',
                        '{count} Titel · {duration} · {size}',
                        <String, Object?>{
                          'count': formatCount(library.tracks.length),
                          'duration': formatTotalDuration(
                            library.totalDuration,
                          ),
                          'size': formatBytes(library.totalSizeBytes),
                        },
                      ),
                      style: AppText.body.copyWith(color: AppColors.muted),
                    ),
                    if (quickPicks.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 28),
                      SectionHeader(
                        title: tr('Quick access', 'Schnellzugriff'),
                      ),
                      const SizedBox(height: 12),
                      _QuickPickGrid(
                        picks: quickPicks,
                        singleColumn: contentWidth < 700,
                        onOpen: (album) => navigation.openAlbum(album.id),
                        onPlay: (album) =>
                            unawaited(player.playTracks(album.tracks)),
                      ),
                    ],
                    if (albums.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 28),
                      SectionHeader(
                        title: tr('Albums', 'Alben'),
                        actionLabel: tr('Show all', 'Alle anzeigen'),
                        onAction: () =>
                            navigation.openSection(AppSection.albums),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (albums.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: itemWidth + 62,
                    crossAxisSpacing: kGridSpacing,
                    mainAxisSpacing: 24,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final album = albums[index];
                    return AlbumCard(
                      album: album,
                      onOpen: () => navigation.openAlbum(album.id),
                      onPlay: () => unawaited(player.playTracks(album.tracks)),
                    );
                  }, childCount: albums.length),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 28, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: SectionHeader(
                  title: tr('Recently added', 'Zuletzt hinzugefügt'),
                  actionLabel: tr('All tracks', 'Alle Titel'),
                  onAction: () => navigation.openSection(AppSection.songs),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(listInset, 10, listInset, 36),
              sliver: SliverList.builder(
                itemCount: newest.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: TrackRow(
                      track: newest[index],
                      queue: newest,
                      index: index + 1,
                      showArtist: true,
                      showAlbum: true,
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QuickPickGrid extends StatelessWidget {
  const _QuickPickGrid({
    required this.picks,
    required this.singleColumn,
    required this.onOpen,
    required this.onPlay,
  });

  final List<Album> picks;
  final bool singleColumn;
  final ValueChanged<Album> onOpen;
  final ValueChanged<Album> onPlay;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: picks.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: singleColumn ? 1 : 2,
        mainAxisExtent: 68,
        crossAxisSpacing: 12,
        mainAxisSpacing: 10,
      ),
      itemBuilder: (context, index) {
        final album = picks[index];
        return _QuickPickTile(
          album: album,
          onOpen: () => onOpen(album),
          onPlay: () => onPlay(album),
        );
      },
    );
  }
}

class _QuickPickTile extends StatelessWidget {
  const _QuickPickTile({
    required this.album,
    required this.onOpen,
    required this.onPlay,
  });

  final Album album;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final tint = coverThemeFor(album.seed).palette.colors[0];
    return HoverBuilder(
      builder: (context, hovered) {
        var base = Color.lerp(AppColors.tileBase, tint, 0.22)!;
        final luminance = base.computeLuminance();
        if (luminance > 0.048) {
          base = Color.lerp(
            base,
            Colors.black,
            ((luminance - 0.048) / luminance).clamp(0.0, 0.55),
          )!;
        }
        final background = hovered
            ? Color.lerp(base, Colors.white, 0.07)!
            : base;
        return AnimatedContainer(
          duration: AppMotion.duration(140),
          height: 68,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: Colors.white.withValues(alpha: hovered ? 0.1 : 0.04),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onOpen,
              hoverColor: Colors.transparent,
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: Stack(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      SizedBox(
                        width: 68,
                        height: 68,
                        child: CoverArt(
                          seed: album.seed,
                          imagePath: album.coverPath,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(13),
                          ),
                          adaptShape: false,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 50),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                album.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.cardTitle,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${album.kindLabel} · ${album.artist}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.small.copyWith(
                                  color: AppColors.textDim.withValues(
                                    alpha: 0.78,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Positioned(
                    right: 12,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IgnorePointer(
                        ignoring: !hovered,
                        child: AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: AppMotion.duration(140),
                          child: PlayCircleButton(
                            playing: false,
                            size: 38,
                            tooltip: trf(
                              'Play {title}',
                              '{title} abspielen',
                              <String, Object?>{'title': album.title},
                            ),
                            onPressed: onPlay,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
