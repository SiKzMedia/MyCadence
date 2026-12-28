import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/controls.dart';
import '../widgets/track_row.dart';
import 'layout_utils.dart';

enum SongsMode { all, favorites }

enum SongSort { title, artist, album, duration, added }

extension SongSortLabel on SongSort {
  String get label {
    return switch (this) {
      SongSort.title => 'Titel',
      SongSort.artist => 'Künstler',
      SongSort.album => 'Album',
      SongSort.duration => 'Dauer',
      SongSort.added => 'Hinzugefügt',
    };
  }
}

/// Full song table, also used for the favourites section.
class SongsScreen extends StatefulWidget {
  const SongsScreen({super.key, this.mode = SongsMode.all});

  final SongsMode mode;

  @override
  State<SongsScreen> createState() => _SongsScreenState();
}

class _SongsScreenState extends State<SongsScreen> {
  bool _favoritesOnly = false;
  SongSort _sort = SongSort.title;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();

    final favoritesMode = widget.mode == SongsMode.favorites;
    final onlyFavorites = favoritesMode || _favoritesOnly;
    final base = onlyFavorites ? library.favoriteTracks : library.tracks;
    final tracks = _sorted(base);
    final title = onlyFavorites ? 'Favoriten' : 'Titel';
    final totalDuration = tracks.fold(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    final subtitle = tracks.isEmpty
        ? (onlyFavorites
              ? 'Noch keine Lieblingssongs gesammelt'
              : 'Keine Titel in deiner Bibliothek')
        : '${tracks.length} ${tracks.length == 1 ? 'Titel' : 'Titel'} · ${formatTotalDuration(totalDuration)}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final listInset = (horizontal - 10).clamp(8.0, 100.0);
        final rowWidth = constraints.maxWidth - horizontal * 2 + 20;
        final showCoverColumn = rowWidth >= 560;
        final showAlbumColumn = rowWidth >= 760;

        return CustomScrollView(
          key: PageStorageKey<String>('songs-scroll-${widget.mode.name}'),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    PageHeading(title: title, subtitle: subtitle),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            if (!favoritesMode) ...<Widget>[
                              FilterPill(
                                label: 'Alle',
                                selected: !_favoritesOnly,
                                onTap: () =>
                                    setState(() => _favoritesOnly = false),
                              ),
                              FilterPill(
                                label: 'Favoriten',
                                selected: _favoritesOnly,
                                onTap: () =>
                                    setState(() => _favoritesOnly = true),
                              ),
                            ],
                            PillButton(
                              label: 'Abspielen',
                              icon: Icons.play_arrow_rounded,
                              dense: true,
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => unawaited(player.playTracks(tracks)),
                            ),
                            AppIconButton(
                              icon: Icons.shuffle_rounded,
                              tooltip: 'Zufällig abspielen',
                              size: 38,
                              iconSize: 19,
                              color: AppColors.textDim,
                              background: AppColors.surface,
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => unawaited(
                                      player.playTracks(tracks, shuffle: true),
                                    ),
                            ),
                          ],
                        ),
                        _SortMenu(
                          value: _sort,
                          onChanged: (value) => setState(() => _sort = value),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                ),
              ),
            ),
            if (tracks.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptySongs(
                  favoritesMode: favoritesMode,
                  onShowAll: favoritesMode
                      ? () => navigation.openSection(AppSection.songs)
                      : () => setState(() => _favoritesOnly = false),
                ),
              )
            else ...<Widget>[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(listInset, 0, listInset, 0),
                sliver: SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const SizedBox(
                              width: 36,
                              child: Text('#', style: AppText.label),
                            ),
                            if (showCoverColumn) const SizedBox(width: 54),
                            const Expanded(
                              flex: 5,
                              child: Text('Titel', style: AppText.label),
                            ),
                            if (showAlbumColumn)
                              const Expanded(
                                flex: 3,
                                child: Padding(
                                  padding: EdgeInsets.only(left: 16),
                                  child: Text('Album', style: AppText.label),
                                ),
                              ),
                            const SizedBox(width: 106),
                            SizedBox(
                              width: 48,
                              child: Text(
                                'Dauer',
                                textAlign: TextAlign.right,
                                style: AppText.label,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Container(height: 1, color: AppColors.lineSoft),
                      ],
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(listInset, 8, listInset, 36),
                sliver: SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: TrackRow(
                        track: tracks[index],
                        queue: tracks,
                        index: index + 1,
                        showAlbum: true,
                        showArtist: true,
                        showCover: true,
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  List<Track> _sorted(List<Track> input) {
    final list = List<Track>.of(input);
    int byTitle(Track a, Track b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (_sort) {
      case SongSort.title:
        list.sort(byTitle);
      case SongSort.artist:
        list.sort((a, b) {
          final byArtist = a.artist.toLowerCase().compareTo(
            b.artist.toLowerCase(),
          );
          return byArtist != 0 ? byArtist : byTitle(a, b);
        });
      case SongSort.album:
        list.sort((a, b) {
          final byAlbum = a.albumTitle.toLowerCase().compareTo(
            b.albumTitle.toLowerCase(),
          );
          if (byAlbum != 0) return byAlbum;
          final numberA = a.trackNumber ?? 0;
          final numberB = b.trackNumber ?? 0;
          if (numberA != numberB) return numberA.compareTo(numberB);
          return byTitle(a, b);
        });
      case SongSort.duration:
        list.sort((a, b) => a.duration.compareTo(b.duration));
      case SongSort.added:
        list.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    }
    return list;
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.value, required this.onChanged});

  final SongSort value;
  final ValueChanged<SongSort> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<SongSort>(
      tooltip: 'Sortierung wählen',
      position: PopupMenuPosition.under,
      onSelected: onChanged,
      itemBuilder: (context) {
        return <PopupMenuEntry<SongSort>>[
          for (final option in SongSort.values)
            PopupMenuItem<SongSort>(
              value: option,
              height: 38,
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 20,
                    child: option == value
                        ? Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: AppColors.accent,
                          )
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    option.label,
                    style: AppText.bodyStrong.copyWith(
                      fontSize: 13.5,
                      color: option == value
                          ? AppColors.accent
                          : AppColors.text,
                    ),
                  ),
                ],
              ),
            ),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.swap_vert_rounded,
              size: 16,
              color: AppColors.muted,
            ),
            const SizedBox(width: 7),
            Text(
              'Sortieren: ${value.label}',
              style: AppText.smallStrong.copyWith(
                fontSize: 12.5,
                color: AppColors.textDim,
              ),
            ),
            const SizedBox(width: 3),
            const Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySongs extends StatelessWidget {
  const _EmptySongs({required this.favoritesMode, required this.onShowAll});

  final bool favoritesMode;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 64),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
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
                child: const Icon(
                  Icons.favorite_border_rounded,
                  size: 27,
                  color: AppColors.rose,
                ),
              ),
              const SizedBox(height: 18),
              const Text('Noch keine Favoriten', style: AppText.title),
              const SizedBox(height: 8),
              const Text(
                'Tippe auf das Herz bei einem Titel. Dann erscheint er hier.',
                textAlign: TextAlign.center,
                style: AppText.small,
              ),
              const SizedBox(height: 20),
              PillButton(
                label: favoritesMode
                    ? 'Zu allen Titeln'
                    : 'Alle Titel anzeigen',
                icon: Icons.library_music_rounded,
                primary: false,
                dense: true,
                onPressed: onShowAll,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
