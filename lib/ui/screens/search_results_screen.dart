import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../../state/search_controller.dart';
import '../widgets/album_card.dart';
import '../widgets/artist_card.dart';
import '../widgets/controls.dart';
import '../widgets/track_row.dart';
import 'layout_utils.dart';

/// Live results for the search field in the top bar.
class SearchResultsScreen extends StatelessWidget {
  const SearchResultsScreen({super.key, required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();
    final search = context.read<LibrarySearchController>();
    final trimmed = query.trim();

    final allTracks = library.searchTracks(trimmed);
    final allAlbums = library.searchAlbums(trimmed);
    final allArtists = library.searchArtists(trimmed);
    final totalMatches =
        allTracks.length + allAlbums.length + allArtists.length;

    void clearSearchAndFocus() {
      FocusManager.instance.primaryFocus?.unfocus();
      search.clear();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final listInset = (horizontal - 10).clamp(8.0, 100.0);
        final columns = gridColumnsFor(contentWidth);
        final itemWidth = gridItemWidthFor(contentWidth, columns);
        final tracks = allTracks.take(8).toList();
        final albums = allAlbums.take(columns).toList();
        final artists = allArtists.take(columns).toList();

        final slivers = <Widget>[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
            sliver: SliverToBoxAdapter(
              child: PageHeading(
                title: tr('Search results', 'Suchergebnisse'),
                subtitle: trPlural(
                  totalMatches,
                  '{count} result for “{query}”',
                  '{count} results for “{query}”',
                  '{count} Treffer für „{query}“',
                  '{count} Treffer für „{query}“',
                  <String, Object?>{'count': totalMatches, 'query': trimmed},
                ),
              ),
            ),
          ),
        ];

        if (totalMatches == 0) {
          slivers.add(
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 64),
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
                          child: const Icon(
                            Icons.search_off_rounded,
                            size: 28,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          tr('Nothing found', 'Nichts gefunden'),
                          style: AppText.title,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          trf(
                            'There are no results for “{query}”. Check the spelling or try another word.',
                            'Für „{query}“ gibt es keine Treffer. Prüfe die Schreibweise oder versuche einen anderen Begriff.',
                            <String, Object?>{'query': trimmed},
                          ),
                          textAlign: TextAlign.center,
                          style: AppText.small,
                        ),
                        const SizedBox(height: 20),
                        PillButton(
                          label: tr('Clear search', 'Suche leeren'),
                          icon: Icons.close_rounded,
                          primary: false,
                          dense: true,
                          onPressed: () {
                            clearSearchAndFocus();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        } else {
          if (tracks.isNotEmpty) {
            slivers.add(
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 0),
                sliver: SliverToBoxAdapter(
                  child: SectionHeader(
                    title: tr('Tracks', 'Titel'),
                    subtitle: allTracks.length > tracks.length
                        ? trf(
                            'The first {shown} of {total} results',
                            'Die ersten {shown} von {total} Treffern',
                            <String, Object?>{
                              'shown': tracks.length,
                              'total': allTracks.length,
                            },
                          )
                        : null,
                  ),
                ),
              ),
            );
            slivers.add(
              SliverPadding(
                padding: EdgeInsets.fromLTRB(listInset, 8, listInset, 0),
                sliver: SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: TrackRow(
                        track: tracks[index],
                        queue: allTracks,
                        showArtist: true,
                        showAlbum: true,
                      ),
                    );
                  },
                ),
              ),
            );
          }
          if (albums.isNotEmpty) {
            slivers.add(
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 26, horizontal, 0),
                sliver: SliverToBoxAdapter(
                  child: SectionHeader(
                    title: tr('Albums', 'Alben'),
                    subtitle: allAlbums.length > albums.length
                        ? trPlural(
                            allAlbums.length,
                            '{count} result',
                            '{count} results',
                            '{count} Treffer',
                            '{count} Treffer',
                            <String, Object?>{'count': allAlbums.length},
                          )
                        : null,
                  ),
                ),
              ),
            );
            slivers.add(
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
                      onOpen: () {
                        clearSearchAndFocus();
                        navigation.openAlbum(album.id);
                      },
                      onPlay: () => unawaited(player.playTracks(album.tracks)),
                    );
                  }, childCount: albums.length),
                ),
              ),
            );
          }
          if (artists.isNotEmpty) {
            slivers.add(
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 26, horizontal, 0),
                sliver: SliverToBoxAdapter(
                  child: SectionHeader(
                    title: tr('Artists', 'Künstler'),
                    subtitle: allArtists.length > artists.length
                        ? trPlural(
                            allArtists.length,
                            '{count} result',
                            '{count} results',
                            '{count} Treffer',
                            '{count} Treffer',
                            <String, Object?>{'count': allArtists.length},
                          )
                        : null,
                  ),
                ),
              ),
            );
            slivers.add(
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: itemWidth + 56,
                    crossAxisSpacing: kGridSpacing,
                    mainAxisSpacing: 22,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final artist = artists[index];
                    return ArtistCard(
                      artist: artist,
                      onOpen: () {
                        clearSearchAndFocus();
                        navigation.openArtist(artist.name);
                      },
                      onPlay: () => unawaited(player.playTracks(artist.tracks)),
                    );
                  }, childCount: artists.length),
                ),
              ),
            );
          }
          slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 36)));
        }

        return CustomScrollView(
          key: const PageStorageKey<String>('search-scroll'),
          slivers: slivers,
        );
      },
    );
  }
}
